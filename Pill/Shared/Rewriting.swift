import Foundation

/// Tidying, translating and changing the tone, wherever it is asked for: the
/// ChatGPT sign-in first, then Apple Intelligence on the phone.
enum Rewriting {
    /// Without ChatGPT it takes Apple Intelligence, which not every phone has.
    static func isPossible(signedIn: Bool) -> Bool { !rewriters(signedIn: signedIn).isEmpty }

    /// In the order to try.
    static func rewriters(signedIn: Bool, timeout: TimeInterval = 8) -> [any TextRewriter] {
        (signedIn ? [CodexRewriter(timeout: timeout)] : []) + [OnDeviceRewriter.ifAvailable()].compactMap { $0 }
    }

    /// `text` itself when neither can.
    static func run(_ text: String, as style: PolishStyle, signedIn: Bool) async -> (text: String, polished: Bool) {
        await Polish.run(text, style: style, spellings: [], traditionalChinese: Spoken.current.writesTraditional, through: rewriters(signedIn: signedIn))
    }
}
