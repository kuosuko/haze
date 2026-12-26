import UIKit

// What both keyboards, Stick's and the pill one, do with a recording.

/// Turns loudness into bar heights. Drawn against the loudest recent level, so
/// a quiet voice fills the bars as much as a loud one; it falls back slowly.
struct LevelMeter {
    /// Bars cover this many dB below the peak; quieter is silence.
    private static let rangeDB: Float = 30
    /// The peak never drops below this, so room noise doesn't fill the bars.
    private static let minimumPeakDB: Float = -50
    private var peakDB: Float = -40

    /// 0…1 for an RMS level.
    mutating func height(of level: Float) -> Float {
        let db = 20 * log10(max(level, 1e-6))
        peakDB = max(db, max(peakDB - 0.15, Self.minimumPeakDB))
        return min(max((db - (peakDB - Self.rangeDB)) / Self.rangeDB, 0), 1)
    }
}

enum Loudness {
    /// Quiet input is raised up to this many times, never past full scale.
    private static let maxGain: Float = 8
    private static let targetPeak: Float = 0.9

    /// WebKit's capture runs quiet; raise it so the speech check and the
    /// provider hear it well.
    static func normalized(_ samples: [Int16]) -> [Int16] {
        let peak = samples.reduce(0) { max($0, Int($1.magnitude)) }
        guard peak > 0 else { return samples }
        let gain = min(targetPeak * 32767 / Float(peak), maxGain)
        guard gain > 1.05 else { return samples }
        return samples.map { Int16(clamping: Int((Float($0) * gain).rounded())) }
    }
}

extension UITextDocumentProxy {
    /// Types dictated text, with a space before Latin text that would
    /// otherwise touch the previous word. Returns what went in, space included.
    @discardableResult
    func insertDictation(_ text: String) -> String {
        func isIdeograph(_ c: Character) -> Bool { c.unicodeScalars.first?.properties.isIdeographic ?? false }
        let before = documentContextBeforeInput ?? ""
        let needsSpace = before.last.map { !$0.isWhitespace && !isIdeograph($0) } ?? false
            && text.first.map { $0.isLetter && !isIdeograph($0) } ?? false
        let typed = (needsSpace ? " " : "") + text
        insertText(typed)
        return typed
    }
}
