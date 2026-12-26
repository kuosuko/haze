import UIKit
import os
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit

/// Goes along to Settings in the Dynamic Island and ticks off what it can see.
/// Turning on Full Access may end the app; the steps stay up without it, and
/// the next launch clears them.
@MainActor
final class SettingsEscort {
    static let shared = SettingsEscort()

    private static let log = Logger(subsystem: "Haze", category: "guide")
    /// Settings has to be in front, or the island stays small.
    private static let settle: Duration = .seconds(1.2)
    private static let glance: Duration = .milliseconds(500)
    /// An update can't ask for silence, only for a sound: this one is empty.
    private nonisolated static var quiet: AlertConfiguration.AlertSound { .named("Silence.caf") }

    private var walk: Task<Void, Never>?
    private var background = UIBackgroundTaskIdentifier.invalid

    /// Called just before Settings opens: only an app in front may start one.
    /// `stage` says how far things have come, asked again and again.
    func start(_ guide: SettingsGuide, stage: @escaping @MainActor () -> Int) {
        stopWatching()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let id: String
        do {
            id = try Activity.request(attributes: guide, content: Self.content(0)).id
        } catch {
            return Self.log.error("No guide: \(error.localizedDescription)")
        }
        // About half a minute of watching once Settings is in front.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.stopWatching()
        }
        walk = Task {
            await Self.endAll(except: id)
            try? await Task.sleep(for: Self.settle)
            var shown = 0
            guard !Task.isCancelled else { return }
            await Self.open(id, guide, at: shown)
            while !Task.isCancelled, shown < guide.stages.count - 1 {
                try? await Task.sleep(for: Self.glance)
                let now = stage()
                guard !Task.isCancelled, now != shown else { continue }
                shown = now
                await Self.open(id, guide, at: shown)
            }
        }
    }

    /// Back in Haze, whichever way.
    func finish() {
        stopWatching()
        Task { await Self.endAll(except: nil) }
    }

    private nonisolated static func endAll(except id: String?) async {
        for activity in Activity<SettingsGuide>.activities where activity.id != id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func stopWatching() {
        walk?.cancel()
        walk = nil
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// An update with an alert opens the island for a few seconds, except in
    /// a Focus such as Sleep: then it stays small, and the picture has to do.
    private nonisolated static func open(_ id: String, _ guide: SettingsGuide, at stage: Int) async {
        guard let activity = Activity<SettingsGuide>.activities.first(where: { $0.id == id }) else { return }
        let next = guide.stage(.init(stage: stage))
        await activity.update(content(stage), alertConfiguration: AlertConfiguration(
            title: "\(next.title)", body: "\(next.detail)", sound: quiet))
    }

    private nonisolated static func content(_ stage: Int) -> ActivityContent<SettingsGuide.ContentState> {
        ActivityContent(state: .init(stage: stage), staleDate: nil)
    }
}
#else
/// Mac builds have no Dynamic Island.
@MainActor
final class SettingsEscort {
    static let shared = SettingsEscort()
    func start(_ guide: SettingsGuide, stage: @escaping @MainActor () -> Int) {}
    func finish() {}
}
#endif
