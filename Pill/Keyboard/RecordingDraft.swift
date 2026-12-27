import Foundation

/// The recording in progress, written to disk as it comes in (16 kHz Int16,
/// raw), so a keyboard closed or ended mid-recording loses nothing. One file
/// in the keyboard's own Application Support, kept out of backups; about 2 MB
/// a minute.
@MainActor
final class RecordingDraft {
    private let url: URL? = {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("recording-draft.pcm")
    }()
    private var handle: FileHandle?

    /// Starts an empty draft, replacing any earlier one.
    func begin() {
        close()
        guard let url else { return }
        FileManager.default.createFile(atPath: url.path, contents: nil,
                                       attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        var file = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
        handle = try? FileHandle(forWritingTo: url)
    }

    func append(_ data: Data) {
        try? handle?.write(contentsOf: data)
    }

    /// Stops writing; the file stays.
    func close() {
        try? handle?.close()
        handle = nil
    }

    func discard() {
        close()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    var seconds: Int {
        guard handle == nil, let url,
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
        else { return 0 }
        return size / 2 / MicCapture.sampleRate
    }

    func samples() -> [Int16] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }
}

