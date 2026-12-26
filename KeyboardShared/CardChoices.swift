import Foundation

// What a 我的資訊 card offers in a given text field: the field's traits say
// what it wants (an email, a postal code, a given name), the card says what
// it holds, and a card with more than one way to write it (中文 or English,
// with or without the postal code, local or international phone) offers each.
// Pure Foundation, so the app and the keyboard share it.

extension SharedSnippets.Card {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case email, phone, address, name, other
        var id: String { rawValue }

        /// SF Symbol for the kind, in the app's list and on the keyboard's chips.
        var symbol: String {
            switch self {
            case .email: "envelope"
            case .phone: "phone"
            case .address: "house"
            case .name: "person"
            case .other: "text.quote"
            }
        }
    }

    /// The kind the user picked, or a guess from the text: cards typed before
    /// kinds existed and cards Dreaming learned have none.
    var resolvedKind: Kind { kind ?? Self.guessKind(title: title, text: text) }

    static func guessKind(title: String, text: String) -> Kind {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerTitle = title.lowercased()
        if value.matches(#"^[^\s@]+@[^\s@]+\.[^\s@]+$"#) { return .email }
        let digits = value.filter(\.isASCIIDigit).count
        if value.matches(#"^\+?[\d\s\-().]+$"#), digits >= 8 { return .phone }
        if lowerTitle.contains("地址") || lowerTitle.contains("address") { return .address }
        if lowerTitle.contains("姓名") || lowerTitle.contains("名字") || lowerTitle.contains("name") { return .name }
        if digits > 0, value.matches(#"[路街巷弄號樓]"#) || value.matches(#"(?i)\b(rd|road|st|street|ave|avenue|lane|no)\b\.?"#) {
            return .address
        }
        return .other
    }
}

/// What the focused text field asks for, from its traits.
enum FieldWants: Equatable {
    case email
    case phone
    case name(NamePart)
    case address(AddressPart)
    /// No traits that say: a note, a chat, a web form without autocomplete.
    case nothing

    enum NamePart: Equatable { case full, given, family }
    enum AddressPart: Equatable { case full, city, postalCode }

    var kind: SharedSnippets.Card.Kind? {
        switch self {
        case .email: .email
        case .phone: .phone
        case .name: .name
        case .address: .address
        case .nothing: nil
        }
    }
}

/// One way to type a card: what the keyboard inserts, and a short word for
/// how it differs from the others ("English", "國際格式").
struct CardOption: Equatable, Identifiable {
    let label: String
    let text: String
    var id: String { label + "\u{1F}" + text }
}

enum CardChoices {
    /// Cards worth offering in this field, in the user's order.
    static func cards(_ cards: [SharedSnippets.Card], for field: FieldWants) -> [SharedSnippets.Card] {
        guard let kind = field.kind else { return [] }
        return cards.filter { $0.resolvedKind == kind && !options(for: $0, in: field).isEmpty }
    }

    /// Email cards that start with what the user is typing, for fields that
    /// don't say they want an email. Four letters or an @ before it counts.
    static func completions(_ cards: [SharedSnippets.Card], typed: String) -> [SharedSnippets.Card] {
        let typed = typed.lowercased()
        guard typed.count >= 4 || (typed.count >= 2 && typed.contains("@")) else { return [] }
        return cards.filter {
            let text = $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return $0.resolvedKind == .email && text.hasPrefix(typed) && text != typed
        }
    }

    /// Step one in the bar: the cards that fit the field, or the emails that
    /// start with the word being typed.
    static func offered(_ cards: [SharedSnippets.Card], for field: FieldWants, typed: String) -> [SharedSnippets.Card] {
        let forField = self.cards(cards, for: field)
        return forField.isEmpty ? completions(cards, typed: typed) : forField
    }

    /// After a card is typed, the ways to adjust it in place: with or without
    /// the postal code. Empty when there is nothing to adjust.
    static func refinements(of text: String) -> [CardOption] {
        guard let without = withoutPostalCode(text), without != text else { return [] }
        return [CardOption(label: "含郵遞區號", text: text), CardOption(label: "不含郵遞區號", text: without)]
    }

    /// The address without its postal code: the leading one of a Chinese
    /// address, or the one before the country in an English one.
    static func withoutPostalCode(_ address: String) -> String? {
        if address.firstMatch(#"^\s*\d{3,6}(?=\D)"#) != nil {
            return address.replacingOccurrences(of: #"^\s*\d{3,6}\s*"#, with: "", options: .regularExpression)
        }
        let english = #"\s*\b\d{3,6}\b(?=\s*,?\s*(Taiwan|R\.?O\.?C\.?|台灣|臺灣)?[^0-9]*$)"#
        guard address.firstMatch(english) != nil else { return nil }
        return address.replacingOccurrences(of: english, with: "", options: .regularExpression)
    }

    /// The ways to type `card` here.
    static func options(for card: SharedSnippets.Card, in field: FieldWants) -> [CardOption] {
        let text = card.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let english = card.english?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        switch card.resolvedKind {
        case .phone:
            return phoneOptions(text)
        case .name:
            return nameOptions(text, english: english, part: { if case .name(let part) = field { part } else { .full } }())
        case .address:
            return addressOptions(text, english: english, part: { if case .address(let part) = field { part } else { .full } }())
        case .email, .other:
            var list = [CardOption(label: "", text: text)]
            if let english { list.append(CardOption(label: "English", text: english)) }
            return list
        }
    }

    // MARK: Phone

    /// Taiwan numbers in the three ways forms ask for them; anything else as typed.
    static func phoneOptions(_ text: String) -> [CardOption] {
        var digits = text.filter(\.isASCIIDigit)
        if text.hasPrefix("+886") || (digits.hasPrefix("886") && digits.count >= 11) {
            digits = "0" + digits.dropFirst(3)
        }
        guard digits.hasPrefix("0"), (9...10).contains(digits.count) else {
            return [CardOption(label: "", text: text)]
        }
        let national = String(digits.dropFirst())
        let local: String
        let international: String
        if digits.hasPrefix("09"), digits.count == 10 {
            // Mobile: 0912 345 678
            local = group(digits, [4, 3, 3])
            international = "+886 " + group(national, [3, 3, 3])
        } else {
            // Landline: area code, then the rest (02 2345 6789, 04 2345 678)
            let area = national.hasPrefix("2") || national.hasPrefix("4") || national.hasPrefix("7") ? 1 : 2
            let rest = national.count - area
            let parts = [area, rest - 4, 4].filter { $0 > 0 }
            local = "0" + group(national, parts)
            international = "+886 " + group(national, parts)
        }
        return [
            CardOption(label: "國內", text: local),
            CardOption(label: "國際", text: international),
            CardOption(label: "只有數字", text: digits),
        ]
    }

    private static func group(_ digits: String, _ sizes: [Int]) -> String {
        var rest = Substring(digits)
        var parts: [Substring] = []
        for size in sizes where !rest.isEmpty {
            parts.append(rest.prefix(size))
            rest = rest.dropFirst(size)
        }
        if !rest.isEmpty { parts.append(rest) }
        return parts.joined(separator: " ")
    }

    // MARK: Name

    static func nameOptions(_ text: String, english: String?, part: FieldWants.NamePart) -> [CardOption] {
        var list: [CardOption] = []
        if let value = namePart(text, part) { list.append(CardOption(label: "中文", text: value)) }
        if let english, let value = namePart(english, part) { list.append(CardOption(label: "English", text: value)) }
        // One script only: no need to say which.
        if list.count == 1 { list = [CardOption(label: "", text: list[0].text)] }
        return list
    }

    /// Chinese names put the one-character family name first; Latin names,
    /// "Given Family" (a comma means "Family, Given").
    static func namePart(_ name: String, _ part: FieldWants.NamePart) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard part != .full, !name.isEmpty else { return name.nonEmpty }
        if name.hasHan, !name.contains(" ") {
            guard name.count >= 2 else { return name }
            return part == .family ? String(name.prefix(1)) : String(name.dropFirst())
        }
        if name.contains(",") {
            let pieces = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return part == .family ? pieces.first?.nonEmpty : pieces.last?.nonEmpty
        }
        let words = name.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return name }
        return part == .family ? words.last : words.dropLast().joined(separator: " ")
    }

    // MARK: Address

    static func addressOptions(_ text: String, english: String?, part: FieldWants.AddressPart) -> [CardOption] {
        switch part {
        case .postalCode:
            if let code = postalCode(in: text) ?? english.flatMap(postalCode(in:)) {
                return [CardOption(label: "", text: code)]
            }
        case .city:
            var list: [CardOption] = []
            if let city = text.firstMatch(#"\p{Han}{2}[市縣]"#) { list.append(CardOption(label: "中文", text: city)) }
            if let english, let city = englishCity(english) { list.append(CardOption(label: "English", text: city)) }
            if list.count == 1 { return [CardOption(label: "", text: list[0].text)] }
            if !list.isEmpty { return list }
        case .full:
            break
        }
        // The postal code is asked after the address is typed (`refinements`).
        var list = [CardOption(label: "中文", text: text)]
        if let english { list.append(CardOption(label: "English", text: english)) }
        if !text.hasHan, english == nil { return [CardOption(label: "", text: text)] }
        return list
    }

    /// The Taiwan postal code at the start of a Chinese address, or before the
    /// country at the end of an English one.
    static func postalCode(in address: String) -> String? {
        if let code = address.firstMatch(#"^\s*\d{3,6}(?=\D)"#) { return code.trimmingCharacters(in: .whitespaces) }
        return address.firstMatch(#"\b\d{3,6}(?=\s*,?\s*(Taiwan|R\.?O\.?C\.?|台灣|臺灣)?\s*\.?\s*$)"#)
    }

    /// "… Zhongzheng Dist., Taipei City 100, Taiwan" → "Taipei City".
    static func englishCity(_ address: String) -> String? {
        address.firstMatch(#"[A-Z][A-Za-z]+(?: [A-Z][a-z]+)? (City|County)"#)
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
    var hasHan: Bool { range(of: #"\p{Han}"#, options: .regularExpression) != nil }

    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }

    func firstMatch(_ pattern: String) -> String? {
        range(of: pattern, options: .regularExpression).map { String(self[$0]) }
    }
}
