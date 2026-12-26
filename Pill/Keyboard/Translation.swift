import Foundation

/// The languages Haze can type in, whatever is spoken.
enum Translation: String, CaseIterable, Identifiable {
    case english, japanese, korean, chinese, cantonese, vietnamese, indonesian, thai, filipino
    case spanish, french, german, italian, portuguese

    var id: String { rawValue }

    /// In the language Haze is shown in.
    var name: String {
        let locale = Locale.shown
        let name = locale.localizedString(forLanguageCode: code) ?? rawValue
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    private var code: String {
        switch self {
        case .english: "en"
        case .japanese: "ja"
        case .korean: "ko"
        case .chinese: "zh"
        case .cantonese: "yue"
        case .vietnamese: "vi"
        case .indonesian: "id"
        case .thai: "th"
        case .filipino: "fil"
        case .spanish: "es"
        case .french: "fr"
        case .german: "de"
        case .italian: "it"
        case .portuguese: "pt"
        }
    }

    /// As the model is told.
    var target: String {
        switch self {
        case .chinese: Spoken.current.writesTraditional ? "Traditional Chinese as written in Taiwan" : "Simplified Chinese"
        case .cantonese: "written Cantonese (Hong Kong, Traditional characters)"
        default: rawValue.capitalized
        }
    }

    /// Characters that iOS may turn into Traditional ones. Never Japanese: its
    /// 国 is not a Simplified 國.
    var isChinese: Bool { self == .chinese || self == .cantonese }
}
