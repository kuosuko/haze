import Foundation

extension ChatGPTUsage {
    /// Below this the number turns orange and says when it comes back.
    static let lowMark = 20

    func isLow(at now: Date = .now) -> Bool { (remaining(at: now) ?? 100) <= Self.lowMark }

    /// 額度快用完，3 天後恢復
    func warning(at now: Date = .now) -> String? {
        guard isLow(at: now), let window = tightest(at: now) else { return nil }
        let when = Self.wait(until: window.resets, now: now)
        return remaining(at: now) == 0 ? String(localized: "額度已用完，\(when)恢復") : String(localized: "額度快用完，\(when)恢復")
    }

    /// 25 分鐘後, 3 小時後, 3 天後, in the words iOS has for it. Hours and
    /// minutes are rounded up.
    static func wait(until date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .shown) -> String {
        let seconds = date.timeIntervalSince(now)
        let wait = switch seconds {
        case ..<60: DateComponents(minute: 1)
        case ..<3600: DateComponents(minute: Int((seconds / 60).rounded(.up)))
        case ..<86400: DateComponents(hour: Int((seconds / 3600).rounded(.up)))
        // As people count: by the days on the calendar.
        default: calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        return formatter.localizedString(from: wait)
    }
}
