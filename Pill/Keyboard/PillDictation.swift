import Observation
import UIKit

/// Tap the pill, talk, tap again: the words are typed. The user's own endpoint
/// writes them when there is one, else ChatGPT once signed in to in the app;
/// until then Apple does, on the phone.
@MainActor
@Observable
final class PillDictation {
    enum Phase: Equatable {
        case idle
        case recording(since: Date)
        case working
        /// A recording that was cut off or failed, still here to try again.
        case pending(String)
    }

    private(set) var phase = Phase.idle
    /// Loudness now, 0…1. Not observed: the clouds ask for it on every frame.
    @ObservationIgnored private(set) var level: Float = 0
    /// Sound is really coming in: only now is it time to talk.
    private(set) var isHearing = false
    private(set) var usage = ChatGPTUsage.saved
    /// One line under the pill: what went wrong, or what to do first.
    private(set) var notice: String?
    /// What was typed last, while it still sits right before the cursor.
    private(set) var last: Last?

    /// Who turns speech into text.
    enum Writer: Equatable {
        case endpoint(SpeechEndpoint), chatGPT, apple
    }

    private(set) var writer = Writer.chatGPT
    /// Whether there is ChatGPT to tidy and translate, whoever the writer is.
    private(set) var isSignedIn = true
    /// Tidying and translating without ChatGPT take Apple Intelligence, which
    /// not every phone has.
    private(set) var canRewrite = true
    /// The language chosen, as far as there is something to translate with.
    var target: Translation? { canRewrite ? language : nil }
    /// The same for a way of writing.
    var tone: WritingStyle? { canRewrite ? styles.first { $0.id == toneID } : nil }
    /// The ways of writing set up in the app.
    private(set) var styles = WritingStyle.saved

    /// The app is waiting for this sign-in code; until it has it, there is
    /// nothing to dictate with.
    private(set) var code: String?
    private(set) var hasTypedCode = false

    struct Last: Equatable {
        /// As it stands in the text field.
        let typed: String
        /// The words as spoken, once they have been tidied or translated.
        let spoken: String?
    }

    /// Another way of writing, another language, or both at once; nil leaves it
    /// as spoken. Only tidied, `tidyID`, is a way of writing too: filler words
    /// out, punctuation in.
    var toneID: WritingStyle.ID? {
        didSet { UserDefaults.standard.set(toneID, forKey: Self.toneKey) }
    }
    var language: Translation? {
        didSet { UserDefaults.standard.set(language?.rawValue, forKey: Self.languageKey) }
    }

    @ObservationIgnored weak var controller: UIInputViewController?
    @ObservationIgnored let mic = MicCapture(origin: URL(string: "https://haze.invalid/")!)
    @ObservationIgnored private let draft = RecordingDraft()
    /// The words while they are being said, to look at only.
    let live = LiveDraft()
    @ObservationIgnored private var meter = LevelMeter()
    @ObservationIgnored private let writing = Spoken.current
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var typing: Task<Void, Never>?
    @ObservationIgnored private var clearNotice: Task<Void, Never>?
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .medium)

    static let tidyID = PolishStyle.cleanID
    /// It was a switch of its own until build 3.
    private static let tidiesKey = "pillTidies"
    private static let toneKey = "pillStyle"
    private static let languageKey = "pillTranslation"
    /// iOS gives a keyboard little memory, and a recording takes several times its size.
    private static let longest: TimeInterval = 5 * 60
    /// The usage shown is looked up again when older than this.
    private static let usageAge: TimeInterval = 60

    init() {
        let defaults = UserDefaults.standard
        toneID = defaults.string(forKey: Self.toneKey) ?? (defaults.bool(forKey: Self.tidiesKey) ? Self.tidyID : nil)
        language = defaults.string(forKey: Self.languageKey).flatMap(Translation.init)
        defaults.removeObject(forKey: Self.tidiesKey)
        defaults.set(toneID, forKey: Self.toneKey)
        mic.onLevel = { [weak self] in self?.push($0) }
        mic.onLost = { [weak self] in self?.loseMicrophone() }
        mic.onChunk = { [draft, live] in
            draft.append($0)
            live.append($0)
        }
    }

    // MARK: The pill

    func tap() {
        switch phase {
        case .idle: start()
        case .recording: finish()
        case .pending: retry()
        case .working: break
        }
    }

    func typeCode() {
        haptics.impactOccurred()
        code = PendingCode.current
        guard let code else { return show(String(localized: "代碼過期了，請回 Haze 拿新的")) }
        guard let proxy = controller?.textDocumentProxy else { return }
        hasTypedCode = true
        typing?.cancel()
        typing = Task {
            // Key by key, as a person would: a page may give each its own box.
            for character in code {
                guard !Task.isCancelled else { return }
                proxy.insertText(String(character))
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// ✕: drop the recording, type nothing.
    func cancel() {
        guard phase != .idle else { return }
        haptics.impactOccurred()
        work?.cancel()
        mic.cancel()
        live.clear()
        draft.discard()
        show(nil)
        phase = .idle
    }

    private func start() {
        haptics.impactOccurred()
        guard isReady() else { return }
        show(nil)
        last = nil
        level = 0
        meter = LevelMeter()
        isHearing = false
        phase = .recording(since: .now)
        draft.begin()
        live.start(isFinal: writer == .apple)
        work = Task {
            do {
                try await mic.start()
                // ✕ came before the microphone did, and has cleaned up.
                guard !Task.isCancelled else { return }
                // The clock and the tap both say: now.
                phase = .recording(since: .now)
                isHearing = true
                haptics.impactOccurred()
                // The connection opens while the user talks, not after.
                if case .endpoint(let endpoint) = writer { Task { await SpeechRoute.warmUp([endpoint]) } }
                await refreshUsage(force: true)
            } catch {
                // So is ✕ while it was still starting, not a failure.
                guard !Task.isCancelled else { return }
                mic.cancel()
                live.clear()
                draft.discard()
                phase = .idle
                if case MicCapture.Failure.noPermission = error {
                    show(String(localized: "請打開「Haze」App，允許使用麥克風"))
                } else {
                    show(error.localizedDescription)
                }
            }
        }
    }

    /// The page tried again and nothing comes in. What was heard is kept.
    private func loseMicrophone() {
        guard case .recording = phase, isHearing else { return }
        level = 0
        show(String(localized: "收不到聲音，請按「完成」再錄一次"), stays: true)
    }

    private func finish() {
        // Nothing has been heard yet: the tap takes it back.
        guard isHearing else { return cancel() }
        show(nil)
        haptics.impactOccurred()
        phase = .working
        work?.cancel()
        work = Task {
            let samples = await mic.stop()
            draft.close()
            guard writer != .apple else {
                let heard = await live.finished()
                guard !Task.isCancelled else { return }
                return await type(samples, heard: heard)
            }
            let isWordless = await live.endedWithoutWords()
            guard !Task.isCancelled else { return }
            if isWordless { dropWordless(samples) } else { await type(samples) }
        }
    }

    /// Apple heard no words, so nothing is sent: given noise, ChatGPT and
    /// Whisper make some up. A longer sound stays, in case Apple was the one who missed it.
    private func dropWordless(_ samples: [Int16]) {
        live.clear()
        let sound = SpeechTrim.trim(Loudness.normalized(samples), sampleRate: MicCapture.sampleRate)
        if sound.hasSpeech, sound.samples.count > Self.worthKeeping {
            phase = .pending(String(localized: "沒聽到說話，沒有送出"))
        } else {
            draft.discard()
            phase = .idle
            show(String(localized: "沒聽到說話，沒有送出"))
        }
    }

    /// Two seconds.
    private static let worthKeeping = 2 * MicCapture.sampleRate

    private func retry() {
        haptics.impactOccurred()
        guard isReady() else { return }
        show(nil)
        phase = .working
        work = Task { await type(draft.samples()) }
    }

    /// Without Full Access there is no network, no keychain and no microphone.
    private func isReady() -> Bool {
        guard controller?.hasFullAccess ?? true else {
            show(String(localized: "請到「設定」開啟「允許完整取用」"), stays: true)
            return false
        }
        lookAround()
        return true
    }

    /// Who is there to write and rewrite. Both are set up in the app.
    private func lookAround() {
        isSignedIn = ChatGPTLogin.saved != nil
        writer = if let endpoint = SpeechEndpoint.inUse { .endpoint(endpoint) } else { isSignedIn ? .chatGPT : .apple }
        canRewrite = Rewriting.isPossible(signedIn: isSignedIn)
    }

    /// Transcribes, polishes and types `samples`. The draft goes once the text
    /// is in, and stays to be tried again when anything fails. `heard`: what
    /// Apple made of it already, when Apple is the one writing.
    private func type(_ samples: [Int16], heard: String? = nil) async {
        do {
            let (text, spoken) = try await words(in: samples, heard: heard)
            guard !Task.isCancelled else { return }
            insert(text, spoken: text == spoken ? nil : spoken)
            live.clear()
            draft.discard()
            phase = .idle
            await refreshUsage(force: true)
        } catch {
            guard !Task.isCancelled else { return }
            live.clear()
            if case Transcriber.Failure.emptyResult = error {
                draft.discard()
                phase = .idle
                show(String(localized: "沒聽到說話，沒有送出"))
                return
            }
            if writer == .chatGPT, case Transcriber.Failure.http(_, 429, _) = error {
                await refreshUsage(force: true)
                phase = .pending(String(localized: "ChatGPT 額度已用完"))
            } else {
                phase = .pending(error.localizedDescription)
            }
        }
    }

    private func words(in samples: [Int16], heard: String?) async throws -> (text: String, spoken: String) {
        let spoken = writer == .apple ? try await heardByApple(samples, heard: heard) : try await transcribed(samples)
        let result = await rewrite(spoken, as: style)
        try Task.checkCancellation()
        if let target {
            // The words spoken, typed where others were asked for, need a word of why.
            if !result.polished { show(String(localized: "翻譯失敗，已輸入原文")) }
            guard target.isChinese || !result.polished else { return (result.text, spoken) }
        } else if tone != nil, !result.polished {
            show(String(localized: "改寫失敗，已輸入原文"))
        }
        // An endpoint's own words are left as it wrote them.
        if case .endpoint = writer, !result.polished { return (result.text, spoken) }
        return (writing.written(result.text), spoken)
    }

    private func heardByApple(_ samples: [Int16], heard: String?) async throws -> String {
        let text = if let heard { heard } else { try await LiveDraft.transcribe(samples) }
        guard !text.isEmpty else { throw Transcriber.Failure.emptyResult }
        // Apple leaves a space before some Chinese punctuation.
        return writing.written(text.replacing(/\s+(?=[，。！？、；：])/, with: ""))
    }

    private func transcribed(_ samples: [Int16]) async throws -> String {
        let speech = SpeechTrim.trim(Loudness.normalized(samples), sampleRate: MicCapture.sampleRate)
        guard speech.hasSpeech else { throw Transcriber.Failure.emptyResult }
        let wav = WAV.encode(speech.samples, sampleRate: MicCapture.sampleRate)
        if case .endpoint(let endpoint) = writer {
            return try await SpeechRoute.transcribe(wav, filename: "speech.wav", with: endpoint, apiKey: endpoint.apiKey)
        }
        return try await ChatGPTSpeech.transcribe(wav, filename: "speech.wav", traditionalChinese: writing.writesTraditional,
                                                  timeout: 20, retriesOnce: true, trace: nil)
    }

    private func rewrite(_ text: String, as style: PolishStyle) async -> (text: String, polished: Bool) {
        await Rewriting.run(text, as: style, signedIn: isSignedIn)
    }

    // MARK: Second thoughts

    /// Tidies what was just typed, in its place.
    func tidyLast() {
        guard canRewrite, phase == .idle, let last, last.spoken == nil else { return }
        haptics.impactOccurred()
        guard isReady(), isStillTyped(last.typed) else { return self.last = nil }
        show(nil)
        phase = .working
        work = Task {
            let original = last.typed.trimmingCharacters(in: .whitespaces)
            let result = await rewrite(original, as: .withID(PolishStyle.cleanID))
            guard !Task.isCancelled else { return }
            phase = .idle
            guard result.polished else { return show(String(localized: "整理沒有成功，文字沒有變")) }
            let text = writing.written(result.text)
            guard text != original else {
                self.last = nil
                return show(String(localized: "這段不用整理"))
            }
            replace(last, with: text, spoken: original)
            await refreshUsage(force: true)
        }
    }

    /// Back to the words as spoken.
    func undoLast() {
        guard phase == .idle, let last, let spoken = last.spoken else { return }
        haptics.impactOccurred()
        replace(last, with: spoken, spoken: nil)
    }

    /// The host's text changed: the offer goes with the words it was about.
    func hostTextChanged() {
        guard phase == .idle, let last, !isStillTyped(last.typed) else { return }
        self.last = nil
    }

    private func insert(_ text: String, spoken: String?) {
        guard let typed = controller?.textDocumentProxy.insertDictation(text) else { return }
        // A word or two has nothing to tidy.
        last = spoken != nil || text.count >= Polish.minimumLength ? Last(typed: typed, spoken: spoken) : nil
    }

    private func replace(_ last: Last, with text: String, spoken: String?) {
        guard isStillTyped(last.typed), let proxy = controller?.textDocumentProxy else {
            self.last = nil
            return show(String(localized: "文字已經改過，沒有替換"))
        }
        for _ in 0..<last.typed.count { proxy.deleteBackward() }
        insert(text, spoken: spoken)
    }

    /// `typed` sits right before the cursor with nothing selected. Hosts hand
    /// over only part of a long text, so a tail that matches counts.
    private func isStillTyped(_ typed: String) -> Bool {
        guard let proxy = controller?.textDocumentProxy, (proxy.selectedText ?? "").isEmpty else { return false }
        let before = proxy.documentContextBeforeInput ?? ""
        return before.hasSuffix(typed) || (before.count >= 8 && typed.hasSuffix(before))
    }

    private var style: PolishStyle {
        if let tone { return .tone(tone.request, in: target?.target) }
        let tidies = canRewrite && toneID == Self.tidyID
        if let target { return .translation(to: target.target, tidies: tidies) }
        return .withID(tidies ? PolishStyle.cleanID : PolishStyle.asSpokenID)
    }

    // MARK: Coming and going

    /// The keyboard appeared: offer a recording that was cut off last time.
    func appear() {
        usage = ChatGPTUsage.saved
        code = PendingCode.current
        hasTypedCode = false
        loadStyles()
        // Not signed in is no news while signing in, and a recording can wait.
        guard code == nil else { return show(nil) }
        // Under a second is a tap on the pill, not something to save.
        let seconds = draft.seconds
        if phase == .idle, seconds >= 1 {
            phase = .pending(String(localized: "上次中斷的錄音 \(String(format: "%d:%02d", seconds / 60, seconds % 60))"))
        }
        if isReady() {
            show(nil)
            Task { await refreshUsage() }
        }
    }

    /// They change in the app, and one that is in use may be gone.
    private func loadStyles() {
        styles = WritingStyle.saved
        if toneID != Self.tidyID, !styles.contains(where: { $0.id == toneID }) { toneID = nil }
    }

    /// The keyboard went away: let go of the microphone. What was recorded
    /// stays in the draft for next time.
    func stop() {
        work?.cancel()
        mic.cancel()
        live.clear()
        draft.close()
        last = nil
        phase = .idle
    }

    #if DEBUG
    /// For drawing the keyboard without a microphone or a host.
    func pose(_ phase: Phase, isHearing: Bool = true, last: Last? = nil, level: Float = 0, usage: ChatGPTUsage? = nil) {
        self.phase = phase
        self.isHearing = isHearing
        self.last = last
        self.level = level
        self.usage = usage
    }

    func pose(isSignedIn: Bool, canRewrite: Bool) {
        self.isSignedIn = isSignedIn
        writer = isSignedIn ? .chatGPT : .apple
        self.canRewrite = canRewrite
    }

    func pose(code: String, typed: Bool) {
        self.code = code
        hasTypedCode = typed
    }
    #endif

    private func refreshUsage(force: Bool = false) async {
        guard isSignedIn else { return }
        if !force, let usage, Date.now.timeIntervalSince(usage.fetched) < Self.usageAge { return }
        // Only for show: without it the last known number stays.
        if let latest = try? await ChatGPTUsage.fetch() { usage = latest }
    }

    private func show(_ message: String?, stays: Bool = false) {
        clearNotice?.cancel()
        notice = message
        guard message != nil, !stays else { return }
        clearNotice = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func push(_ level: Float) {
        guard case .recording(let since) = phase else { return }
        self.level = meter.height(of: level)
        guard isHearing, Date.now.timeIntervalSince(since) > Self.longest else { return }
        finish()
        show(String(localized: "已錄滿 5 分鐘，先轉成文字"))
    }
}
