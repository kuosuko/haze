import AVFAudio

/// How loud it is around the phone, for the clouds to follow. Nothing is kept:
/// the recording goes to /dev/null.
@MainActor
final class VoiceMeter {
    private var recorder: AVAudioRecorder?
    private var meter = LevelMeter()
    private var opening: Task<Void, Never>?
    /// Stopped and started again while iOS was still opening the microphone, it goes on.
    private var isWanted = false

    func start() {
        isWanted = true
        guard recorder == nil, opening == nil, AVAudioApplication.shared.recordPermission == .granted else { return }
        opening = Task {
            // Off the main thread: iOS takes long enough over it to stall the clouds.
            await Task.detached { Self.openSession() }.value
            opening = nil
            guard isWanted else { return close() }
            record()
        }
    }

    func stop() {
        isWanted = false
        guard let recorder else { return }
        recorder.stop()
        self.recorder = nil
        close()
    }

    /// 0…1 now; 0 when not listening.
    func level() -> Float {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        return meter.height(of: pow(10, recorder.averagePower(forChannel: 0) / 20))
    }

    private func record() {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1]
        // Only for show: without it the clouds stay where they are.
        guard let recorder = try? AVAudioRecorder(url: URL(filePath: "/dev/null"), settings: settings) else { return close() }
        recorder.isMeteringEnabled = true
        guard recorder.record() else { return close() }
        self.recorder = recorder
    }

    /// Music that was playing may go on.
    private func close() {
        Task.detached { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    private nonisolated static func openSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.record, mode: .measurement)
        try? session.setActive(true)
    }
}
