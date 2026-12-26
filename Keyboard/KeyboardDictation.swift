import Foundation
import Observation
import UIKit

/// Talk into the iPhone, the keyboard types it: record with `MicCapture`,
/// transcribe with the app's service, polish in the chosen style, insert.
@MainActor
@Observable
final class KeyboardDictation {
    enum Phase: Equatable {
        case idle
        case recording
        case working
        /// `opensApp`: the fix is in the Stick app, so tapping the message opens it.
        case failed(String, opensApp: Bool = false)
    }

    private(set) var phase = Phase.idle
    /// Loudness of the most recent chunks, oldest first, 0…1.
    private(set) var levels: [Float] = Array(repeating: 0, count: KeyboardDictation.levelCount)
    private(set) var style: PolishStyle
    /// Length of a recording that was cut off (keyboard closed, the process
    /// ended, or transcription failed), offered back in the bar; nil if none.
    private(set) var draftSeconds: Int?
    /// The endpoints the user can pick from, and the one picked; nil tries all
    /// in order. Re-read each time the keyboard appears.
    private(set) var endpoints: [SpeechEndpoint] = []
    private(set) var pinnedEndpoint: SpeechEndpoint?
    /// Where ↻ sends the last recording; nil hides ↻.
    private(set) var retryEndpoint: SpeechEndpoint?

    @ObservationIgnored weak var controller: UIInputViewController?
    @ObservationIgnored let mic = MicCapture()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var clearFailure: Task<Void, Never>?
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .light)

    static let levelCount = 56
    private static let styleKey = "dictationStyle"

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.styleKey)
        let fromApp = SharedInbox.read().polish?.styleID
        style = PolishStyle.withID(saved ?? fromApp ?? PolishStyle.cleanID)
        mic.onLevel = { [weak self] level in self?.push(level) }
        mic.onChunk = { [draft] data in draft.append(data) }
    }

    /// The app's styles, plus the user's own when they wrote one.
    var styles: [PolishStyle] {
        guard let custom = SharedInbox.read().polish?.customStyle else { return PolishStyle.all }
        return PolishStyle.all + [.custom(custom)]
    }

    func select(_ style: PolishStyle) {
        self.style = style
        UserDefaults.standard.set(style.id, forKey: Self.styleKey)
    }

    // MARK: Recording

    func start() {
        guard phase != .recording, phase != .working else { return }
        feel()
        guard controller?.hasFullAccess ?? true else {
            fail(String(localized: "到設定打開 Stick 鍵盤的「允許完整取用」"))
            return
        }
        clearFailure?.cancel()
        levels = Array(repeating: 0, count: Self.levelCount)
        meter = LevelMeter()
        phase = .recording
        // A new recording replaces a draft left from before.
        draftSeconds = nil
        draft.begin()
        work = Task {
            do {
                try await mic.start()
            } catch {
                draft.discard()
                // ✕ while the microphone was still starting is not a failure.
                guard phase == .recording else { return }
                if case MicCapture.Failure.noPermission = error {
                    fail(String(localized: "點這裡打開 Stick App，允許使用麥克風"), opensApp: true)
                } else {
                    fail(error.localizedDescription)
                }
            }
        }
    }

    /// ✕: drop the recording, type nothing.
    func cancel() {
        guard phase == .recording || phase == .working else { return }
        feel()
        work?.cancel()
        mic.cancel()
        draft.discard()
        phase = .idle
    }

    /// ✓: stop, transcribe, type.
    func finish() {
        guard phase == .recording else { return }
        feel()
        phase = .working
        work = Task {
            let samples = await mic.stop()
            draft.close()
            guard !Task.isCancelled else { return }
            await type(samples)
        }
    }

    /// Transcribes and types `samples`; the draft goes once the text is in,
    /// and stays to be offered again if transcription fails.
    private func type(_ samples: [Int16]) async {
        do {
            let (text, endpoint) = try await transcribe(samples, through: SharedInbox.read().speechRoute)
            guard !Task.isCancelled else { return }
            remember(samples, typed: insert(text), by: endpoint)
            draft.discard()
            draftSeconds = nil
            phase = .idle
        } catch {
            guard !Task.isCancelled else { return }
            if case Transcriber.Failure.emptyResult = error { draft.discard() }
            fail(error.localizedDescription)
            checkDraft()
        }
    }

    /// The keyboard went away: let go of the microphone. What was recorded
    /// stays in the draft for next time.
    func stop() {
        work?.cancel()
        mic.cancel()
        draft.close()
        forgetTake()
        if phase == .recording || phase == .working { phase = .idle }
    }

    // MARK: Cut-off recordings

    @ObservationIgnored private let draft = RecordingDraft()

    /// When the keyboard appears: offer a recording that was cut off.
    func checkDraft() {
        guard phase != .recording, phase != .working else { return }
        let seconds = draft.seconds
        // Under a second is a tap on the microphone, not something to save.
        if seconds < 1 { draft.discard(); draftSeconds = nil } else { draftSeconds = seconds }
    }

    /// 轉成文字: transcribe the cut-off recording and type it here.
    func recoverDraft() {
        guard phase == .idle, draftSeconds != nil else { return }
        feel()
        let samples = draft.samples()
        draftSeconds = nil
        phase = .working
        work = Task { await type(samples) }
    }

    /// 刪除: drop the cut-off recording.
    func discardDraft() {
        feel()
        draft.discard()
        draftSeconds = nil
    }

    // MARK: Pipeline

    private struct NotSetUp: LocalizedError {
        var errorDescription: String? { String(localized: "先打開 Stick App，設定轉寫服務") }
    }

    /// Speech to text through `endpoints`, then polish. Returns the text and
    /// the endpoint that heard it.
    private func transcribe(_ samples: [Int16], through endpoints: [SpeechEndpoint]) async throws -> (String, SpeechEndpoint) {
        guard let setup = SharedInbox.read().polish, let baseURL = URL(string: setup.baseURL) else {
            throw NotSetUp()
        }
        let speech = SpeechTrim.trim(Loudness.normalized(samples), sampleRate: MicCapture.sampleRate)
        guard speech.hasSpeech else { throw Transcriber.Failure.emptyResult }
        let wav = WAV.encode(speech.samples, sampleRate: MicCapture.sampleRate)

        let provider = SpeechProvider(
            kind: setup.needsKey ? .groq : .custom, baseURL: baseURL, name: setup.providerName, keyPrompt: "",
            defaultSpeech: "", defaultChat: setup.chatModel, preferredSpeech: [], preferredChat: []
        )
        let key = Keychain.read(setup.keychainAccount) ?? ""
        let language = setup.language ?? "auto"
        let chinese = language != "en"
        let answer = try await SpeechRoute.transcribe(wav, filename: "keyboard.wav", through: endpoints,
                                                      language: language == "auto" ? nil : language,
                                                      traditionalChinese: chinese)
        let transcript = answer.text

        let polished = await Polish.run(transcript, style: style, spellings: setup.spellings,
                                        traditionalChinese: chinese, about: setup.about,
                                        provider: provider, apiKey: key, model: setup.chatModel).text
        // The model may still slip into simplified characters.
        let text = chinese ? polished.inTraditionalChinese : polished
        return (text, answer.endpoint)
    }

    /// Returns what went in, a leading space included.
    @discardableResult
    private func insert(_ text: String) -> String {
        controller?.textDocumentProxy.insertDictation(text) ?? text
    }

    // MARK: Endpoints

    /// When the keyboard appears: the app may have changed the list.
    func refreshEndpoints() {
        let state = SharedInbox.read()
        endpoints = state.usableEndpoints
        pinnedEndpoint = state.pinnedEndpoint
        if let take = lastTake { retryEndpoint = state.endpoint(after: take.endpointID) }
    }

    /// Picks one endpoint for every recording from now on; nil tries them all
    /// in order. The app's settings show the same choice.
    func pin(_ endpoint: SpeechEndpoint?) {
        SharedInbox.update { $0.pinnedEndpointID = endpoint?.id }
        pinnedEndpoint = endpoint
    }

    // MARK: Retry

    /// The last recording typed here and what it became, for ↻.
    private struct Take {
        let samples: [Int16]
        let typed: String
        let endpointID: SpeechEndpoint.ID
    }
    @ObservationIgnored private var lastTake: Take?

    private func remember(_ samples: [Int16], typed: String, by endpoint: SpeechEndpoint) {
        lastTake = Take(samples: samples, typed: typed, endpointID: endpoint.id)
        retryEndpoint = SharedInbox.read().endpoint(after: endpoint.id)
    }

    private func forgetTake() {
        lastTake = nil
        retryEndpoint = nil
    }

    /// ↻: the same recording through the next endpoint, replacing what was typed.
    func retry() {
        guard phase == .idle, let take = lastTake, let target = retryEndpoint else { return }
        feel()
        guard isStillTyped(take.typed) else {
            forgetTake()
            fail(String(localized: "文字已經改過，沒有替換"))
            return
        }
        phase = .working
        work = Task {
            do {
                let (text, endpoint) = try await transcribe(take.samples, through: [target])
                guard !Task.isCancelled else { return }
                guard isStillTyped(take.typed), let proxy = controller?.textDocumentProxy else {
                    forgetTake()
                    fail(String(localized: "文字已經改過，沒有替換"))
                    return
                }
                for _ in 0..<take.typed.count { proxy.deleteBackward() }
                remember(take.samples, typed: insert(text), by: endpoint)
                phase = .idle
            } catch {
                guard !Task.isCancelled else { return }
                // The next ↻ moves on to the endpoint after the one that failed.
                lastTake = Take(samples: take.samples, typed: take.typed, endpointID: target.id)
                retryEndpoint = SharedInbox.read().endpoint(after: target.id)
                fail(String(localized: "\(target.displayName)：\(error.localizedDescription)"))
            }
        }
    }

    /// The host's text changed: ↻ goes once the typed text is no longer right
    /// before the cursor.
    func hostTextChanged() {
        guard phase == .idle, let take = lastTake, !isStillTyped(take.typed) else { return }
        forgetTake()
    }

    /// `typed` sits right before the cursor with nothing selected. Hosts hand
    /// over only part of a long text, so a tail that matches counts.
    private func isStillTyped(_ typed: String) -> Bool {
        guard let proxy = controller?.textDocumentProxy, (proxy.selectedText ?? "").isEmpty else { return false }
        let before = proxy.documentContextBeforeInput ?? ""
        return before.hasSuffix(typed) || (before.count >= 8 && typed.hasSuffix(before))
    }

    /// Opens the Stick app, where the microphone is allowed.
    @ObservationIgnored var openApp: () -> Void = {}

    private func fail(_ message: String, opensApp: Bool = false) {
        mic.cancel()
        phase = .failed(message, opensApp: opensApp)
        clearFailure?.cancel()
        clearFailure = Task {
            try? await Task.sleep(for: .seconds(opensApp ? 8 : 4))
            guard !Task.isCancelled, case .failed = phase else { return }
            phase = .idle
        }
    }

    @ObservationIgnored private var meter = LevelMeter()

    private func push(_ level: Float) {
        guard phase == .recording else { return }
        levels = Array((levels + [meter.height(of: level)]).suffix(Self.levelCount))
    }

    private func feel() {
        haptics.impactOccurred()
        haptics.prepare()
    }
}
