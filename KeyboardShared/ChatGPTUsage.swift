import Foundation

/// How much of the ChatGPT plan is used up, as Codex shows it. Shared with
/// everything else the account does in Codex.
struct ChatGPTUsage: Codable, Equatable, Sendable {
    struct Window: Codable, Equatable, Sendable {
        var usedPercent: Double
        var resets: Date
        /// Five hours or a week, in seconds.
        var length: TimeInterval

        /// 0…100. Full again once the reset has passed, even before the next look.
        func remaining(at now: Date = .now) -> Int {
            now >= resets ? 100 : Int(min(max(100 - usedPercent, 0), 100).rounded(.down))
        }
    }

    var plan: String?
    var windows: [Window]
    var limitReached: Bool
    var fetched: Date

    /// The window that runs out first, which is the one that matters.
    func tightest(at now: Date = .now) -> Window? {
        windows.min { ($0.remaining(at: now), $1.resets) < ($1.remaining(at: now), $0.resets) }
    }

    /// 0…100, nil when the plan names no limit.
    func remaining(at now: Date = .now) -> Int? {
        guard let window = tightest(at: now) else { return nil }
        return limitReached && now < window.resets ? 0 : window.remaining(at: now)
    }

    // MARK: Fetching

    private static let defaultsKey = "chatgpt.usage"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedInbox.groupID) }

    /// The last look, by the app or the keyboard, to show at once.
    static var saved: ChatGPTUsage? {
        defaults?.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(ChatGPTUsage.self, from: $0) }
    }

    static func forget() { defaults?.removeObject(forKey: defaultsKey) }

    static func fetch() async throws -> ChatGPTUsage {
        let (data, status) = try await ChatGPTAPI.get("wham/usage")
        guard status == 200 else { throw ChatGPTLogin.Failure.http(status) }
        guard let usage = ChatGPTUsage(data) else { throw ChatGPTLogin.Failure.unreadable }
        defaults?.set(try? JSONEncoder().encode(usage), forKey: defaultsKey)
        return usage
    }
}

extension ChatGPTUsage {
    init?(_ data: Data, now: Date = .now) {
        struct Answer: Decodable {
            struct Limit: Decodable {
                struct Window: Decodable {
                    let used_percent: Double
                    let limit_window_seconds: Double?
                    let reset_at: Double?
                }
                let limit_reached: Bool?
                let primary_window: Window?
                let secondary_window: Window?
            }
            let plan_type: String?
            let rate_limit: Limit?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let windows = [answer.rate_limit?.primary_window, answer.rate_limit?.secondary_window].compactMap { $0 }
        self.init(plan: answer.plan_type,
                  windows: windows.compactMap { window in
                      window.reset_at.map {
                          Window(usedPercent: window.used_percent, resets: Date(timeIntervalSince1970: $0),
                                 length: window.limit_window_seconds ?? 0)
                      }
                  },
                  limitReached: answer.rate_limit?.limit_reached ?? false, fetched: now)
    }
}
