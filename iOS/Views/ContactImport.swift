import Contacts
import ContactsUI
import UIKit

/// Picks one contact (usually the user's own card) to turn into 我的資訊
/// cards. The system picker runs out of process and needs no Contacts
/// permission. Presented from UIKit: inside a SwiftUI sheet it closes at once.
@MainActor
final class ContactImport: NSObject, CNContactPickerDelegate {
    static let shared = ContactImport()
    private var onPick: (([SharedSnippets.Card]) -> Void)?

    func present(onPick: @escaping ([SharedSnippets.Card]) -> Void) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let picker = CNContactPickerViewController()
        picker.delegate = self
        self.onPick = onPick
        top.present(picker, animated: true)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let cards = Self.cards(from: contact)
        MainActor.assumeIsolated {
            onPick?(cards)
            onPick = nil
        }
    }

    nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        MainActor.assumeIsolated { onPick = nil }
    }

    /// One card per name, email, phone number and address on the contact.
    nonisolated static func cards(from contact: CNContact) -> [SharedSnippets.Card] {
        var cards: [SharedSnippets.Card] = []
        if let name = CNContactFormatter.string(from: contact, style: .fullName), !name.isEmpty {
            // A Chinese name with a Latin nickname or phonetic name: offer both.
            let latin = [contact.nickname, "\(contact.phoneticGivenName) \(contact.phoneticFamilyName)"]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty && $0.range(of: #"^[A-Za-z .,'-]+$"#, options: .regularExpression) != nil }
            let hasHan = name.range(of: #"\p{Han}"#, options: .regularExpression) != nil
            cards.append(SharedSnippets.Card(title: String(localized: "姓名"), text: name, kind: .name,
                                             english: hasHan ? latin : nil))
        }
        for email in contact.emailAddresses {
            cards.append(SharedSnippets.Card(title: title("Email", email.label), text: email.value as String, kind: .email))
        }
        for phone in contact.phoneNumbers {
            cards.append(SharedSnippets.Card(title: title(String(localized: "電話"), phone.label),
                                             text: phone.value.stringValue, kind: .phone))
        }
        for address in contact.postalAddresses {
            let lines = CNPostalAddressFormatter.string(from: address.value, style: .mailingAddress)
                .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let text = lines.joined(separator: lines.joined().range(of: #"\p{Han}"#, options: .regularExpression) != nil ? "" : ", ")
            guard !text.isEmpty else { continue }
            cards.append(SharedSnippets.Card(title: title(String(localized: "地址"), address.label), text: text, kind: .address))
        }
        return cards
    }

    nonisolated private static func title(_ base: String, _ label: String?) -> String {
        guard let label, !label.isEmpty else { return base }
        return "\(base)（\(CNLabeledValue<NSString>.localizedString(forLabel: label))）"
    }
}
