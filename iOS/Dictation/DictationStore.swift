import AVFAudio
import Foundation
import Observation
import UIKit
import os

struct Dictation: Identifiable, Codable, Equatable {
    var id = UUID()
    let date: Date
    let text: String?
    let error: String?
    let audioSeconds: Double
    /// End of recording → text on the clipboard.
    let latency: Double
    let missingPackets: Int
    let copied: Bool
    let wasInBackground: Bool
    /// What Whisper heard, when polishing changed it.
    var transcript: String?
    /// Where the time went, for finding out why one was slow. Seconds.
    var timing: Timing?

    struct Timing: Codable, Equatable {
        /// App launch → START from the stick; small means iOS launched the app for it.
        var sinceLaunch: Double?
        /// The stick stopped talking → the phone had all the audio.
        var transfer: Double?
        var transcribe: Double?
        var polish: Double?
        /// Per HTTP attempt: dns, connect, tls, upload, wait, download, and how.
        var network: String?
    }

    /// The recording is still on disk (the last twenty are).
    var hasAudio: Bool { RecordingFiles.exists(id) }
}

/// Recording in, text out: to the keyboard's shared inbox (works from the
/// background) and to the pasteboard (only lands when the app is in front).
@MainActor
@Observable
final class DictationStore {
    private(set) var history: [Dictation] = []
    private(set) var isTranscribing = false
    /// Length of the recording being transcribed, for the status line.
    private(set) var transcribingSeconds: Double?
    /// The keyboard has run with Full Access at least once.
    private(set) var keyboardReady = false
    /// The keyboard records under the app's microphone permission.
    private(set) var microphoneAllowed = AVAudioApplication.shared.recordPermission == .granted
    @ObservationIgnored private var lastWarmUp = Date.distantPast

    /// Where transcription and polish go. Switching loads that provider's
    /// own key, models and model list.
    var providerKind: SpeechProvider.Kind {
        didSet {
            UserDefaults.standard.set(providerKind.rawValue, forKey: "provider")
            loadProviderSettings()
        }
    }
    /// For `.custom`: the address up to and including `/v1`.
    var customBaseURL: String {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: "customBaseURL") }
    }
    var apiKey: String {
        didSet { if !loadingProvider { Keychain.write(apiKey, for: provider.keychainAccount) } }
    }
    var language: String {
        didSet { UserDefaults.standard.set(language, forKey: "language") }
    }
    /// Names and terms to keep spelled as written. Used only by polish; Whisper gets no prompt.
    var vocabulary: String {
        didSet { UserDefaults.standard.set(vocabulary, forKey: "vocabulary") }
    }
    var polishStyleID: String {
        didSet { UserDefaults.standard.set(polishStyleID, forKey: "polishStyle") }
    }
    /// How the user asked for their text to be rewritten, for the 自訂 style.
    var customStyle: String {
        didSet {
            UserDefaults.standard.set(customStyle, forKey: "customStyle")
            shareSetup()
        }
    }
    var polishStyle: PolishStyle {
        polishStyleID == PolishStyle.customID && !customStyle.isEmpty ? .custom(customStyle) : .withID(polishStyleID)
    }
    /// The user's picks. What actually runs is `effective…`, which swaps in a
    /// model the provider still offers when the pick has been retired.
    var transcriptionModel: String {
        didSet { if !loadingProvider { UserDefaults.standard.set(transcriptionModel, forKey: modelKey("transcriptionModel")) } }
    }
    var polishModel: String {
        didSet { if !loadingProvider { UserDefaults.standard.set(polishModel, forKey: modelKey("polishModel")) } }
    }
    private(set) var modelLists: ProviderModels.Lists?
    private(set) var isLoadingModels = false
    @ObservationIgnored private var loadingProvider = false

    var provider: SpeechProvider {
        switch providerKind {
        case .groq: .groq
        case .openAI: .openAI
        case .custom: .custom(baseURL: URL(string: customBaseURL) ?? URL(string: SpeechProvider.customPlaceholder)!)
        }
    }
    /// A key when the provider needs one, an address when it is your own server.
    var providerReady: Bool {
        switch providerKind {
        case .custom: URL(string: customBaseURL)?.host() != nil
        default: !apiKey.isEmpty
        }
    }
    var effectiveTranscriptionModel: String { ProviderModels.speech(transcriptionModel, in: modelLists, of: provider) }
    var effectivePolishModel: String { ProviderModels.chat(polishModel, in: modelLists, of: provider) }
    /// Where speech goes, tried in this order. Shared with the keyboard.
    var endpoints: [SpeechEndpoint] {
        didSet {
            let value = endpoints
            SharedInbox.update { $0.endpoints = value }
        }
    }
    /// One endpoint picked for now; nil tries them all in order. The keyboard
    /// can change it too.
    var pinnedEndpointID: UUID? {
        didSet {
            let value = pinnedEndpointID
            SharedInbox.update { $0.pinnedEndpointID = value }
        }
    }
    /// At least one endpoint can be tried.
    var transcriptionReady: Bool { endpoints.contains(where: \.isUsable) }
    var autoInsert: Bool {
        didSet {
            let value = autoInsert
            SharedInbox.update { $0.autoInsert = value }
        }
    }

    /// What Stick has learned about the speaker, for polish.
    let dreaming = Dreaming()

    @ObservationIgnored private let link: StickLink
    @ObservationIgnored private let logger = Logger(subsystem: "DuoDictate", category: "dictation")
    private static let historyKey = "history"

    init(link: StickLink) {
        self.link = link
        providerKind = UserDefaults.standard.string(forKey: "provider").flatMap(SpeechProvider.Kind.init) ?? .groq
        customBaseURL = UserDefaults.standard.string(forKey: "customBaseURL") ?? ""
        apiKey = ""
        transcriptionModel = ""
        polishModel = ""
        language = UserDefaults.standard.string(forKey: "language") ?? "zh"
        // The old default was a sentence written for Whisper's prompt, not a word list.
        let savedVocabulary = UserDefaults.standard.string(forKey: "vocabulary") ?? ""
        vocabulary = savedVocabulary == "以下是繁體中文的句子。" ? "" : savedVocabulary
        polishStyleID = UserDefaults.standard.string(forKey: "polishStyle") ?? PolishStyle.cleanID
        customStyle = UserDefaults.standard.string(forKey: "customStyle") ?? ""
        let shared = SharedInbox.read()
        autoInsert = shared.autoInsert
        endpoints = shared.endpoints ?? []
        pinnedEndpointID = shared.pinnedEndpointID
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([Dictation].self, from: data) {
            history = saved
        }
        loadProviderSettings()
        if shared.endpoints == nil { seedEndpoints() }
        importEndpoints()
        link.onRecording = { [weak self] recording in
            Task { await self?.handle(recording) }
        }
        link.onRecordingChanged = { [weak self] isRecording in
            SharedInbox.update { $0.phase = isRecording ? .recording : .idle }
            if isRecording { self?.warmUpConnection() }
        }
    }

    /// Groq keeps the keys it had before there were other providers.
    private func modelKey(_ name: String) -> String {
        providerKind == .groq ? name : "\(name).\(providerKind.rawValue)"
    }

    private func loadProviderSettings() {
        loadingProvider = true
        defer { loadingProvider = false }
        let provider = provider
        apiKey = Keychain.read(provider.keychainAccount) ?? ""
        transcriptionModel = UserDefaults.standard.string(forKey: modelKey("transcriptionModel")) ?? provider.defaultSpeech
        polishModel = UserDefaults.standard.string(forKey: modelKey("polishModel")) ?? provider.defaultChat
        modelLists = ProviderModels.cached(for: provider)
    }

    /// The keyboard can't ask for itself, so the app asks the first time it opens.
    func askForMicrophoneIfNeeded() async {
        guard AVAudioApplication.shared.recordPermission == .undetermined else { return }
        microphoneAllowed = await AVAudioApplication.requestRecordPermission()
    }

    /// Asks once; after a refusal only Settings can change it.
    func allowMicrophone() async {
        if AVAudioApplication.shared.recordPermission == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
            return
        }
        microphoneAllowed = await AVAudioApplication.requestRecordPermission()
    }

    /// Re-reads what the keyboard has reported; call when the app comes to the front.
    /// Before there was a list, speech went to the provider; it becomes the
    /// first endpoint, sharing its key.
    private func seedEndpoints() {
        let provider = provider
        let configured = providerKind != .custom || URL(string: customBaseURL)?.host() != nil
        let first = configured ? [SpeechEndpoint(
            name: provider.name, baseURL: provider.baseURL.absoluteString,
            model: effectiveTranscriptionModel, keychainAccount: provider.keychainAccount
        )] : []
        endpoints = first
        // Called from init, where didSet may not run.
        SharedInbox.update { $0.endpoints = first }
    }

    /// Endpoints set up from a Mac: `Documents/endpoints.json`, copied in with
    /// `devicectl device copy to --domain-type appDataContainer`. They go to the
    /// top of the list in the file's order, replacing any with the same name or
    /// address. Keys are not in the file; the file is removed.
    private func importEndpoints() {
        struct Imported: Decodable {
            let name: String
            let baseURL: String
            let model: String
            /// Endpoints naming the same group share one key.
            let keyGroup: String?
        }
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("endpoints.json"),
              let data = try? Data(contentsOf: url) else { return }
        try? FileManager.default.removeItem(at: url)
        guard let imported = try? JSONDecoder().decode([Imported].self, from: data) else {
            logger.error("endpoints.json did not decode")
            return
        }
        let added = imported.map {
            SpeechEndpoint(name: $0.name, baseURL: $0.baseURL, model: $0.model,
                           keychainAccount: $0.keyGroup.map { "endpoint.\($0)" })
        }
        // Same name or address: the imported one replaces it.
        let kept = endpoints.filter { old in !added.contains { $0.baseURL == old.baseURL || $0.name == old.name } }
        endpoints = added + kept
        // Called from init, where didSet may not run.
        let all = endpoints
        SharedInbox.update { $0.endpoints = all }
    }

    /// Removes an endpoint's own key once no other endpoint uses it. A
    /// provider's key stays: polish uses it too.
    func forgetKeyIfUnused(_ endpoint: SpeechEndpoint) {
        let account = endpoint.keychainAccount
        guard account.hasPrefix("endpoint."),
              !endpoints.contains(where: { $0.id != endpoint.id && $0.keychainAccount == account }) else { return }
        Keychain.write("", for: account)
    }

    /// Takes endpoints off the list, with their keys, or their sign-in.
    func removeEndpoints(_ removed: [SpeechEndpoint]) {
        removed.forEach(forgetKeyIfUnused)
        let ids = Set(removed.map(\.id))
        if let pinned = pinnedEndpointID, ids.contains(pinned) { pinnedEndpointID = nil }
        endpoints = endpoints.filter { !ids.contains($0.id) }
        if removed.contains(where: \.isChatGPT), !endpoints.contains(where: \.isChatGPT) {
            Task { await ChatGPTLogin.shared.signOut() }
        }
    }

    /// First in line: whoever signs in wants to use it. Drag it to move it.
    func addChatGPTEndpoint() {
        guard !endpoints.contains(where: \.isChatGPT) else { return }
        endpoints = [.chatGPT()] + endpoints
    }

    /// An endpoint answered with a model other than the saved one (the saved
    /// one was gone): keep the one that worked.
    private func adopt(_ answered: SpeechEndpoint) {
        guard let index = endpoints.firstIndex(where: { $0.id == answered.id }),
              endpoints[index].model != answered.model else { return }
        endpoints[index].model = answered.model
    }

    func refreshSetup() {
        let shared = SharedInbox.read()
        keyboardReady = shared.keyboardSeenAt != nil
        // The keyboard may have picked another endpoint.
        if shared.pinnedEndpointID != pinnedEndpointID { pinnedEndpointID = shared.pinnedEndpointID }
        if let saved = shared.endpoints, saved != endpoints { endpoints = saved }
        microphoneAllowed = AVAudioApplication.shared.recordPermission == .granted
        shareSetup()
        // Renewed here, days ahead, so the keyboard rarely has to.
        if endpoints.contains(where: \.isChatGPT) {
            Task { _ = try? await ChatGPTLogin.shared.tokens(ahead: ChatGPTLogin.early) }
        }
        // Without Private Cloud Compute, Dreaming uses the user's own service,
        // except Groq: its free tier runs out on a round.
        dreaming.chatService = providerKind != .groq && providerReady && !effectivePolishModel.isEmpty
            ? ChatRewriter(provider: provider, apiKey: apiKey, model: effectivePolishModel) : nil
        let history = history
        Task { await dreaming.dreamIfDue(history: history) }
        // Providers retire models without warning; a day-old list is old enough to recheck.
        if Date.now.timeIntervalSince(modelLists?.fetchedAt ?? .distantPast) > 12 * 3600 {
            Task { await refreshModels() }
        }
    }

    func refreshModels() async {
        guard providerReady, !isLoadingModels else { return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        let provider = provider
        do {
            let lists = try await ProviderModels.fetch(from: provider, apiKey: apiKey)
            // The user may have switched providers while the list was loading.
            if provider == self.provider { modelLists = lists }
        } catch {
            logger.error("model list failed: \(error.localizedDescription)")
        }
    }

    /// At most once a minute; an open connection is reused for a while anyway.
    private func warmUpConnection() {
        guard Date.now.timeIntervalSince(lastWarmUp) > 60 else { return }
        lastWarmUp = .now
        let route = SharedInbox.read().speechRoute
        Task { await SpeechRoute.warmUp(route) }
    }

    /// What the keyboard needs to rewrite text on its own (its 改寫 panel).
    func shareSetup() {
        let learned = dreaming.isEnabled ? dreaming.profile : nil
        let provider = provider
        let setup = SharedInbox.PolishSetup(
            providerName: provider.name, baseURL: provider.baseURL.absoluteString, needsKey: provider.needsKey,
            keychainAccount: provider.keychainAccount, chatModel: effectivePolishModel,
            traditionalChinese: language != "en", spellings: spellings + (learned?.terms ?? []),
            about: learned?.about, customStyle: customStyle.isEmpty ? nil : customStyle,
            speechModel: effectiveTranscriptionModel, language: language, styleID: polishStyleID
        )
        guard SharedInbox.read().polish != setup else { return }
        SharedInbox.update { $0.polish = setup }
    }

    private var spellings: [String] {
        vocabulary.components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
    }

    /// The English way to write an address for a 我的資訊 card: the user's
    /// polish service, else Apple Intelligence. nil when neither answers.
    func englishAddress(_ address: String) async -> String? {
        var rewriters: [any TextRewriter] = []
        if providerReady, !effectivePolishModel.isEmpty {
            rewriters.append(ChatRewriter(provider: provider, apiKey: apiKey, model: effectivePolishModel, timeout: 20))
        }
        if let onDevice = OnDeviceRewriter.ifAvailable() { rewriters.append(onDevice) }
        let system = """
        Write the address the user gives in English, the way it is written on international mail: \
        from the floor and number up to the city, then the postal code and the country. \
        For a Taiwan address use the official romanization (e.g. "5F., No. 122, Sec. 1, Chongqing S. Rd., \
        Zhongzheng Dist., Taipei City 100, Taiwan (R.O.C.)"). Keep numbers as they are; invent nothing. \
        Reply with the address on one line only.
        """
        for rewriter in rewriters {
            guard let raw = try? await rewriter.rewrite(system: system, user: address),
                  let answer = PolishGuard.stripReasoning(raw) else { continue }
            let line = PolishGuard.stripFences(answer)
                .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: ", ")
            if !line.isEmpty, !PolishGuard.hasChinese(line) { return line }
        }
        return nil
    }

    func clearHistory() {
        history = []
        persist()
        RecordingFiles.removeAll()
    }

    private func handle(_ recording: Recording) async {
        let ended = Date.now
        var timing = Dictation.Timing()
        if let started = recording.startedAt {
            timing.sinceLaunch = started.timeIntervalSince(AppLaunch.date)
            timing.transfer = max(ended.timeIntervalSince(started) - recording.duration, 0)
        }
        let wasInBackground = UIApplication.shared.applicationState != .active
        // A BLE wake gives us a few seconds; ask for enough to finish the upload.
        let task = BackgroundTask(name: "transcribe")
        defer { task.end() }
        // Launched in the background before the first unlock, the Keychain was closed.
        if apiKey.isEmpty, let stored = Keychain.read(provider.keychainAccount) { apiKey = stored }

        isTranscribing = true
        transcribingSeconds = recording.duration
        link.reply(.transcribing, session: recording.session)
        SharedInbox.update { $0.phase = .transcribing }

        let id = UUID()
        let trace = NetworkTrace()

        do {
            // Only the speech is sent; a press with none is not sent at all.
            let speech = SpeechTrim.trim(recording.samples, sampleRate: StickProtocol.sampleRate)
            guard speech.hasSpeech else { throw Transcriber.Failure.emptyResult }
            let wav = WAV.encode(speech.samples, sampleRate: StickProtocol.sampleRate)
            // Kept whether or not the provider answers: a failed one is worth hearing again.
            RecordingFiles.save(wav, for: id)
            let transcribeStart = Date.now
            // Smaller upload; the WAV is the fallback if encoding fails.
            let upload = (try? AAC.encode(speech.samples, sampleRate: StickProtocol.sampleRate))
                .map { ($0, "stick.m4a") } ?? (wav, "stick.wav")
            trace.note("\(upload.1) \(upload.0.count / 1024) KB")
            let answer = try await SpeechRoute.transcribe(
                upload.0, filename: upload.1, through: SharedInbox.read().speechRoute,
                language: language == "auto" ? nil : language, traditionalChinese: language != "en", trace: trace
            )
            adopt(answer.endpoint)
            let transcript = answer.text
            timing.transcribe = Date.now.timeIntervalSince(transcribeStart)
            timing.network = trace.summary
            let polishStart = Date.now
            let learned = dreaming.isEnabled ? dreaming.profile : nil
            // The keyboard's 改寫 panel is waiting: this recording says how to
            // change text already typed, rather than being new text.
            let refine = SharedInbox.read().refine.flatMap { Date.now.timeIntervalSince($0.date) < 600 ? $0 : nil }
            let polish = await Polish.run(
                refine?.text ?? transcript, style: refine == nil ? polishStyle : .spoken(transcript),
                spellings: spellings + (learned?.terms ?? []),
                traditionalChinese: language != "en", about: learned?.about,
                provider: provider, apiKey: apiKey, model: effectivePolishModel
            )
            if refine != nil, !polish.polished { throw RefineFailed() }
            timing.polish = Date.now.timeIntervalSince(polishStart)
            // The model may still slip into simplified characters.
            let text = language == "en" ? polish.text
                : polish.text.inTraditionalChinese
            SharedInbox.update {
                $0.phase = .idle
                $0.message = nil
                $0.recent.insert(SharedInbox.Item(text: text, date: .now, replaces: refine?.text), at: 0)
                $0.refine = nil
            }
            let copied = copyToClipboard(text)
            link.reply(.done, session: recording.session, text: text)
            record(Dictation(
                id: id, date: ended, text: text, error: nil,
                audioSeconds: recording.duration, latency: Date.now.timeIntervalSince(ended),
                missingPackets: recording.missingPackets, copied: copied, wasInBackground: wasInBackground,
                transcript: refine == nil && polish.polished && text != transcript ? transcript : nil, timing: timing
            ))
        } catch {
            let message = error.localizedDescription
            logger.error("transcription failed: \(message)")
            timing.network = trace.summary
            link.reply(.error, session: recording.session, text: message)
            SharedInbox.update {
                $0.phase = .failed
                $0.message = message
            }
            record(Dictation(
                id: id, date: ended, text: nil, error: message,
                audioSeconds: recording.duration, latency: Date.now.timeIntervalSince(ended),
                missingPackets: recording.missingPackets, copied: false, wasInBackground: wasInBackground,
                timing: timing
            ))
        }
        isTranscribing = false
        transcribingSeconds = nil
    }

    /// iOS drops pasteboard writes from a backgrounded app (confirmed on device);
    /// `changeCount` shows whether this one landed.
    private func copyToClipboard(_ text: String) -> Bool {
        let before = UIPasteboard.general.changeCount
        UIPasteboard.general.string = text
        return UIPasteboard.general.changeCount != before
    }

    private func record(_ dictation: Dictation) {
        history.insert(dictation, at: 0)
        if history.count > 50 { history.removeLast(history.count - 50) }
        persist()
        RecordingFiles.prune(keeping: history.map(\.id))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }
}

/// Background time for one job. Ends itself if iOS runs out of patience,
/// which otherwise kills the app outright.
@MainActor
private final class BackgroundTask {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// A spoken 改寫 request that couldn't be carried out.
struct RefineFailed: LocalizedError {
    var errorDescription: String? { String(localized: "沒辦法改寫：整理服務沒有回應") }
}
