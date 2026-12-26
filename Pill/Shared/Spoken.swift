import Foundation

/// What people speak and how their Chinese is written, told by the phone's
/// own settings: nothing to choose in Haze.
struct Spoken: Equatable {
    /// For Apple's transcriber, which has to know beforehand. ChatGPT finds out by itself.
    let language: String
    /// Always, except on a phone that is itself in Simplified Chinese.
    let writesTraditional: Bool

    /// `keyboards` as iOS lists them, such as "zh_Hant-Zhuyin@sw=Zhuyin".
    init(languages: [String], keyboards: [String], region: String?) {
        let first = languages.first ?? "en"
        writesTraditional = !Self.isSimplified(first)
        // English is often the phone's language and not its owner's: Chinese anywhere else counts.
        let others = languages + keyboards.map { $0.replacingOccurrences(of: "_", with: "-") }
        if first.hasPrefix("en"), let chinese = others.first(where: Self.isChinese) {
            language = Self.isSimplified(chinese) ? "zh_CN" : "zh_TW"
        } else if first.hasPrefix("en"), region == "TW" {
            language = "zh_TW"
        } else if Self.isChinese(first) {
            language = Self.isSimplified(first) ? "zh_CN" : first.hasSuffix("HK") || first.hasPrefix("yue") ? "zh_HK" : "zh_TW"
        } else {
            language = first
        }
    }

    static var current: Spoken {
        Spoken(languages: Locale.preferredLanguages, keyboards: UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? [],
               region: Locale.current.region?.identifier)
    }

    func written(_ text: String) -> String { writesTraditional ? text.inTraditionalChinese : text }

    private static func isChinese(_ language: String) -> Bool { language.hasPrefix("zh") || language.hasPrefix("yue") }
    private static func isSimplified(_ language: String) -> Bool {
        language.hasPrefix("zh-Hans") || language.hasPrefix("zh-CN") || language.hasPrefix("yue-Hans")
    }
}

extension Locale {
    /// The language Haze itself is showing, for words iOS supplies.
    static var shown: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }
}
