import Observation
import UIKit

/// One slot in the suggestion bar while 我的資訊 has it. It shows a short
/// word only (住家地址, English, 不含郵遞區號): the user wrote these cards
/// and knows what they hold.
struct MyInfoSlot: Equatable, Identifiable {
    let id: String
    let title: String
    /// What a tap types, in the language and postal-code steps.
    let text: String
    /// The form already typed, in the postal-code step.
    var isCurrent = false
}

/// 我的資訊 in the keyboard, one step at a time in the suggestion bar:
/// a field that wants an address shows the address card; a tap asks 中文 or
/// English; the choice is typed, and the bar then offers it with or without
/// the postal code, swapping the typed text in place.
@MainActor
@Observable
final class MyInfo {
    enum Step: Equatable {
        /// The cards that fit the field.
        case cards
        /// One card's forms (中文 / English, phone formats).
        case choosing(SharedSnippets.Card, [CardOption])
        /// Just typed `typed`; `options` adjust it in place (may be empty).
        case typed(String, [CardOption])
    }

    private(set) var cards: [SharedSnippets.Card] = []
    private(set) var field: FieldWants = .nothing
    private(set) var typed = ""
    private(set) var step: Step = .cards
    @ObservationIgnored weak var controller: UIInputViewController?
    /// Runs with each trait check, for the rest of the keyboard that reads traits.
    @ObservationIgnored var onWatchTick: (() -> Void)?
    @ObservationIgnored private var watch: Timer?

    /// What the bar shows now; empty gives the bar back to word suggestions.
    var slots: [MyInfoSlot] {
        switch step {
        case .cards:
            let offered = CardChoices.offered(cards, for: field, typed: typed)
            let isPart: Bool = switch field {
            case .address(let part): part != .full
            case .name(let part): part != .full
            default: false
            }
            // A postal code or a city is shorter than the card's name; show it.
            return offered.map { card in
                let first = CardChoices.options(for: card, in: field).first?.text ?? card.text
                return MyInfoSlot(id: card.id.uuidString, title: isPart ? first : card.title, text: first)
            }
        case .choosing(_, let options):
            return options.map { MyInfoSlot(id: $0.id, title: $0.label.isEmpty ? $0.text : $0.label, text: $0.text) }
        case .typed(let text, let options):
            return options.map { MyInfoSlot(id: $0.id, title: $0.label, text: $0.text, isCurrent: $0.text == text) }
        }
    }

    func reload() {
        let read = SharedSnippets.read().cards
        if read != cards { cards = read }
    }

    func reset() {
        step = .cards
    }

    /// Call when the field or the text before the cursor changes.
    func hostChanged() {
        guard let proxy = controller?.textDocumentProxy else { return }
        let wants = Self.fieldWants(proxy)
        let before = proxy.documentContextBeforeInput ?? ""
        let token = Self.token(before: before)
        let moved = wants != field || token != typed
        if wants != field { field = wants }
        if token != typed { typed = token }
        switch step {
        case .cards: break
        case .choosing: if moved { step = .cards }
        // Gone once the user types on or moves away from what was typed.
        case .typed(let text, _): if !before.hasSuffix(text) || wants != field { step = .cards }
        }
    }

    /// Moving between fields of one web page calls neither textDidChange nor
    /// selectionDidChange while both are empty, so the traits are read a few
    /// times a second while the keyboard is up. Reading them is cheap.
    /// (In the iOS 27.1 simulator Safari keeps the first field's traits until
    /// the keyboard closes, so this only helps where the host updates them.)
    func startWatching() {
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hostChanged()
                self?.onWatchTick?()
            }
        }
    }

    func stopWatching() {
        watch?.invalidate()
        watch = nil
    }

    func tap(_ slot: MyInfoSlot) {
        HapticFeedback.keyTapped()
        switch step {
        case .cards:
            let offered = CardChoices.offered(cards, for: field, typed: typed)
            guard let card = offered.first(where: { $0.id.uuidString == slot.id }) else { return }
            let options = CardChoices.options(for: card, in: field)
            if options.count > 1 {
                step = .choosing(card, options)
            } else if let only = options.first {
                type(only.text)
            }
        case .choosing:
            type(slot.text)
        case .typed(let current, let options):
            guard slot.text != current, let proxy = controller?.textDocumentProxy else { return }
            for _ in current { proxy.deleteBackward() }
            proxy.insertText(slot.text)
            step = .typed(slot.text, options)
        }
    }

    /// Types `text`, replacing the word being typed when `text` starts with
    /// it ("ming" → "ming@example.com"), then offers its adjustments.
    private func type(_ text: String) {
        guard let proxy = controller?.textDocumentProxy else { return }
        let token = Self.token(before: proxy.documentContextBeforeInput)
        if !token.isEmpty, text.lowercased().hasPrefix(token.lowercased()) {
            for _ in token { proxy.deleteBackward() }
        }
        proxy.insertText(text)
        step = .typed(text, field == .address(.full) ? CardChoices.refinements(of: text) : [])
    }

    static func token(before context: String?) -> String {
        guard let context else { return "" }
        return String(context.reversed().prefix { !$0.isWhitespace }.reversed())
    }

    /// The field's textContentType when it has one (Safari maps a form's
    /// `autocomplete` onto it), else an email keyboard.
    static func fieldWants(_ proxy: UITextDocumentProxy) -> FieldWants {
        if proxy.isSecureTextEntry == true { return .nothing }
        if let type = proxy.textContentType {
            switch type {
            case .emailAddress, .username: return .email
            case .telephoneNumber: return .phone
            case .name, .nickname: return .name(.full)
            case .givenName: return .name(.given)
            case .familyName: return .name(.family)
            case .fullStreetAddress, .streetAddressLine1, .streetAddressLine2: return .address(.full)
            case .addressCity, .addressCityAndState: return .address(.city)
            case .postalCode: return .address(.postalCode)
            default: break
            }
        }
        if proxy.keyboardType == .emailAddress { return .email }
        return .nothing
    }
}
