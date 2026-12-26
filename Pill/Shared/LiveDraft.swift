import AVFAudio
import Observation
import Speech

/// The words as Apple's own transcriber hears them, on the phone and while
/// they are being said. Only a draft to look at: ChatGPT's version is typed.
@MainActor
@Observable
final class LiveDraft {
    /// What has been heard so far.
    private(set) var text = ""

    private static var language: Locale { Locale(identifier: Spoken.current.language) }

    @ObservationIgnored private var input: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Everything recorded has been listened to, with no failure on the way.
    @ObservationIgnored private var heardAll = false

    /// 16 kHz, one channel: what the microphone page sends.
    private static let source = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    /// Gets the language onto the phone, once; iOS shares it between apps.
    static func install() async {
        guard let module = await module(),
              let request = try? await AssetInventory.assetInstallationRequest(supporting: [module.any]) else { return }
        try? await request.downloadAndInstall()
    }

    func start() {
        cancel()
        text = ""
        heardAll = false
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.input = input
        work = Task { [weak self] in
            // No draft is no trouble: the recording goes on without one.
            do { try await self?.listen(to: stream) } catch {
                // Called off, and the next one may have begun.
                guard !Task.isCancelled else { return }
                self?.input = nil
                self?.work = nil
            }
        }
    }

    /// A stretch of 16-bit samples, as recorded.
    func append(_ pcm: Data) {
        let frames = pcm.count / 2
        guard let input, frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: Self.source, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.int16ChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        pcm.withUnsafeBytes { bytes in
            UnsafeMutableRawPointer(channel).copyMemory(from: bytes.baseAddress!, byteCount: frames * 2)
        }
        input.yield(AnalyzerInput(buffer: buffer))
    }

    /// The recording is over. True when all of it was listened to and there
    /// was not a word in it; without a draft to go by, never.
    func endedWithoutWords() async -> Bool {
        let isListening = input != nil
        input?.finish()
        input = nil
        guard isListening, text.isEmpty else { return false }
        let deadline = ContinuousClock.now + .seconds(1.5)
        while !heardAll, text.isEmpty, work != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return heardAll && text.isEmpty
    }

    #if DEBUG
    func pose(_ text: String) { self.text = text }
    #endif

    func clear() {
        cancel()
        text = ""
    }

    private func cancel() {
        input?.finish()
        input = nil
        work?.cancel()
        work = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    private func listen(to stream: AsyncStream<AnalyzerInput>) async throws {
        guard let module = await Self.module(), await AssetInventory.status(forModules: [module.any]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module.any], considering: Self.source),
              format == Self.source else {
            try Task.checkCancellation()
            input = nil
            // For next time.
            return await Self.install()
        }
        try Task.checkCancellation()
        let analyzer = SpeechAnalyzer(modules: [module.any])
        self.analyzer = analyzer
        try await analyzer.start(inputSequence: stream)
        async let end: Void = analyzer.finalizeAndFinishThroughEndOfInput()
        try await read(module)
        try await end
        if !Task.isCancelled { heardAll = true }
    }

    private func read(_ module: Module) async throws {
        var settled = ""
        func take(_ words: AttributedString, isFinal: Bool) {
            guard !Task.isCancelled else { return }
            let words = String(words.characters)
            if isFinal { settled += words }
            text = (isFinal ? settled : settled + words).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        switch module {
        case .speech(let transcriber):
            for try await result in transcriber.results { take(result.text, isFinal: result.isFinal) }
        case .dictation(let transcriber):
            for try await result in transcriber.results { take(result.text, isFinal: result.isFinal) }
        }
    }

    private enum Module {
        case speech(SpeechTranscriber), dictation(DictationTranscriber)

        var any: any SpeechModule {
            switch self {
            case .speech(let module): module
            case .dictation(let module): module
            }
        }
    }

    /// The newer transcriber where the phone has it, else the one behind iOS's dictation.
    private static func module() async -> Module? {
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language) {
            return .speech(SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
                                             attributeOptions: []))
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language) else { return nil }
        return .dictation(DictationTranscriber(locale: locale, preset: .progressiveLongDictation))
    }
}
