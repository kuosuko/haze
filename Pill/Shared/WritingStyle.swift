import Foundation

/// A way of writing that the family makes up: a name for the keyboard's menu,
/// and what to do with the words, in their own words.
struct WritingStyle: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var request: String

    static let longestRequest = 500
    /// What the keyboard's top row has room for, in half-width letters.
    private static let widestName = 14

    static func new() -> WritingStyle { WritingStyle(id: UUID().uuidString, name: "", request: "") }

    var isComplete: Bool { !name.trimmed.isEmpty && !request.trimmed.isEmpty }

    /// Without loose ends, and short enough for the places it is shown.
    var tidied: WritingStyle {
        WritingStyle(id: id, name: Self.fitted(name.trimmed).trimmed, request: String(request.trimmed.prefix(Self.longestRequest)))
    }

    /// Chinese characters are twice as wide as Latin ones.
    static func fitted(_ name: String) -> String {
        var width = 0
        return String(name.prefix {
            width += $0.unicodeScalars.allSatisfy { $0.value < 0x1100 } ? 1 : 2
            return width <= widestName
        })
    }
}

extension WritingStyle {
    /// Ready to use, and to change: what is kept is a copy.
    static let ideas = [
        WritingStyle(id: "formal", name: String(localized: "正式"),
                     request: String(localized: "改成得體的語氣，像寫給客戶或主管的信。")),
        WritingStyle(id: "classical", name: String(localized: "文言文"),
                     request: String(localized: "改成文言文，用字精簡典雅，像古人寫信。")),
        WritingStyle(id: "chuuni", name: String(localized: "中二病"),
                     request: String(localized: "改成中二病的語氣：誇張、熱血，彷彿體內封印著黑暗的力量。")),
        WritingStyle(id: "casual", name: String(localized: "輕鬆"),
                     request: String(localized: "改成輕鬆的聊天語氣，短短的，像傳給好朋友。")),
        WritingStyle(id: "emoji", name: String(localized: "加表情"),
                     request: String(localized: "句子照原樣，在合適的地方加上幾個表情符號。")),
    ]

    /// Before anyone has changed anything.
    private static let first = ["formal", "classical", "chuuni"]

    // MARK: Kept where the app and the keyboard both reach

    private static let key = "writingStyles"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.groupID) }

    static var saved: [WritingStyle] {
        guard let data = defaults?.data(forKey: key), let styles = try? JSONDecoder().decode([WritingStyle].self, from: data)
        else { return ideas.filter { first.contains($0.id) } }
        return styles
    }

    static func save(_ styles: [WritingStyle]) {
        guard let data = try? JSONEncoder().encode(styles) else { return }
        defaults?.set(data, forKey: key)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
