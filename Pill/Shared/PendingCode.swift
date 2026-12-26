import Foundation

/// The sign-in code on its way from the app to the keyboard, which types it
/// on OpenAI's page. Worth nothing without the ChatGPT login it is typed into,
/// and gone as soon as the sign-in is over.
enum PendingCode {
    private struct Offer: Codable {
        let code: String
        let ends: Date
    }

    private static let key = "chatgpt.pendingCode"
    /// As long as OpenAI takes it.
    static let life: TimeInterval = 15 * 60
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.groupID) }

    static var current: String? {
        guard let data = defaults?.data(forKey: key), let offer = try? JSONDecoder().decode(Offer.self, from: data),
              offer.ends > .now else { return nil }
        return offer.code
    }

    static func offer(_ code: String) {
        defaults?.set(try? JSONEncoder().encode(Offer(code: code, ends: .now + life)), forKey: key)
    }

    static func clear() { defaults?.removeObject(forKey: key) }
}
