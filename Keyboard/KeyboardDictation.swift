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

    @ObservationIgnored weak var controller: UIInputViewController?
    @ObservationIgnored let mic = MicCapture()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var clearFailure: Task<Void, Never>?
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .light)

    static let levelCount = 56
    private static let styleKey = "dictationStyle"
    /// Quiet input is raised up to this many times, never past full scale.
    private static let maxGain: Float = 8
    private static let targetPeak: Float = 0.9

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.styleKey)
        let fromApp = SharedInbox.read().polish?.styleID
        style = PolishStyle.withID(saved ?? fromApp ?? PolishStyle.cleanID)
        mic.onLevel = { [weak self] level in self?.push(level) }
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
        peakDB = -40
        phase = .recording
        work = Task {
            do {
                try await mic.start()
            } catch {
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
        phase = .idle
    }

    /// ✓: stop, transcribe, type.
    func finish() {
        guard phase == .recording else { return }
        feel()
        phase = .working
        work = Task {
            let samples = await mic.stop()
            guard !Task.isCancelled else { return }
            do {
                let text = try await transcribe(samples)
                guard !Task.isCancelled else { return }
                insert(text)
                phase = .idle
            } catch {
                guard !Task.isCancelled else { return }
                fail(error.localizedDescription)
            }
        }
    }

    /// The keyboard went away: let go of the microphone.
    func stop() {
        work?.cancel()
        mic.cancel()
        if phase == .recording || phase == .working { phase = .idle }
    }

    // MARK: Pipeline

    private struct NotSetUp: LocalizedError {
        var errorDescription: String? { String(localized: "先打開 Stick App，設定轉寫服務") }
    }

    private func transcribe(_ samples: [Int16]) async throws -> String {
        guard let setup = SharedInbox.read().polish, let baseURL = URL(string: setup.baseURL) else {
            throw NotSetUp()
        }
        let speech = SpeechTrim.trim(Self.normalized(samples), sampleRate: MicCapture.sampleRate)
        guard speech.hasSpeech else { throw Transcriber.Failure.emptyResult }
        let wav = WAV.encode(speech.samples, sampleRate: MicCapture.sampleRate)

        let provider = SpeechProvider(
            kind: setup.needsKey ? .groq : .custom, baseURL: baseURL, name: setup.providerName, keyPrompt: "",
            defaultSpeech: "", defaultChat: setup.chatModel, preferredSpeech: [], preferredChat: []
        )
        let key = Keychain.read(setup.keychainAccount) ?? ""
        let language = setup.language ?? "auto"
        let chinese = language != "en"
        var transcriber = Transcriber(provider: provider, apiKey: key, language: language == "auto" ? nil : language,
                                      model: setup.speechModel ?? "whisper-large-v3-turbo")
        transcriber.traditionalChinese = chinese
        let transcript = try await transcriber.transcribe(audio: wav, filename: "keyboard.wav")

        let polished = await Polish.run(transcript, style: style, spellings: setup.spellings,
                                        traditionalChinese: chinese, about: setup.about,
                                        provider: provider, apiKey: key, model: setup.chatModel).text
        // The model may still slip into simplified characters.
        return chinese ? polished.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? polished : polished
    }

    /// WebKit's capture runs quiet; raise it so the speech check and the
    /// provider hear it well.
    private static func normalized(_ samples: [Int16]) -> [Int16] {
        let peak = samples.reduce(0) { max($0, Int($1.magnitude)) }
        guard peak > 0 else { return samples }
        let gain = min(targetPeak * 32767 / Float(peak), maxGain)
        guard gain > 1.05 else { return samples }
        return samples.map { Int16(clamping: Int((Float($0) * gain).rounded())) }
    }

    /// A space before Latin text that would otherwise touch the previous word.
    private func insert(_ text: String) {
        guard let proxy = controller?.textDocumentProxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        let needsSpace = before.last.map { !$0.isWhitespace && !Self.isIdeograph($0) } ?? false
            && text.first.map { $0.isLetter && !Self.isIdeograph($0) } ?? false
        proxy.insertText((needsSpace ? " " : "") + text)
    }

    private static func isIdeograph(_ c: Character) -> Bool {
        c.unicodeScalars.first?.properties.isIdeographic ?? false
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

    /// The loudest recent level in dB. The bars are drawn against it, so a
    /// quiet voice fills them as much as a loud one; it falls back slowly.
    @ObservationIgnored private var peakDB: Float = -40
    /// Bars cover this many dB below the peak; quieter is silence.
    private static let rangeDB: Float = 30
    /// The peak never drops below this, so room noise doesn't fill the bars.
    private static let minimumPeakDB: Float = -50

    private func push(_ level: Float) {
        guard phase == .recording else { return }
        let db = 20 * log10(max(level, 1e-6))
        peakDB = max(db, max(peakDB - 0.15, Self.minimumPeakDB))
        let height = min(max((db - (peakDB - Self.rangeDB)) / Self.rangeDB, 0), 1)
        levels = Array((levels + [height]).suffix(Self.levelCount))
    }

    private func feel() {
        haptics.impactOccurred()
        haptics.prepare()
    }
}
