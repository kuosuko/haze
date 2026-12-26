import SwiftUI

/// Turns the pages: the clouds rise behind the cloud character, the page
/// changes while its words are away, and the clouds sink to where the next
/// page wants them. One sea all along, so nothing jumps.
@MainActor
@Observable
final class Tide {
    enum Kind {
        case page
        /// Over the whole screen: the end of the welcome.
        case finale
    }

    enum Phase: Equatable { case resting, rising(Kind), sinking(Kind) }

    private(set) var phase = Phase.resting
    /// Where the clouds stood last, for the finale to rise from.
    @ObservationIgnored var level: Float = 0
    /// Set for people who asked iOS for less motion: pages just change.
    @ObservationIgnored var isOff = false
    @ObservationIgnored private var turning: Task<Void, Never>?

    var isRising: Bool { if case .rising = phase { true } else { false } }

    /// A second tap while the clouds still rise was meant for the page that is
    /// leaving; one while they sink is for the new page, and counts.
    func turn(_ kind: Kind = .page, _ change: @escaping () -> Void) {
        guard !isRising else { return }
        guard !isOff else { return change() }
        turning?.cancel()
        phase = .rising(kind)
        turning = Task {
            try? await Task.sleep(for: .seconds(kind == .page ? 0.5 : 1.1))
            change()
            // The new words take their place unseen.
            try? await Task.sleep(for: .seconds(kind == .page ? 0.3 : 1))
            phase = .sinking(kind)
            try? await Task.sleep(for: .seconds(kind == .page ? 0.9 : 1.1))
            if !Task.isCancelled { phase = .resting }
        }
    }
}

/// The end of the welcome: the clouds fill the screen and turn out to be the
/// cloud itself, then sink to show the app.
struct FinaleView: View {
    let tide: Tide
    /// How high the clouds stand on the page underneath.
    let landing: Float
    @State private var showsFace = false

    private var isOn: Bool { tide.phase == .rising(.finale) || tide.phase == .sinking(.finale) }

    var body: some View {
        ZStack {
            if isOn {
                CloudSea(motion: .drifting, dot: 4, from: tide.level) { [tide, landing] in
                    tide.phase == .rising(.finale) ? 1.35 : landing
                }
                .ignoresSafeArea()
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
                CloudBuddy(mood: .happy, width: 330)
                    .opacity(showsFace ? 1 : 0)
                    .task {
                        try? await Task.sleep(for: .seconds(0.7))
                        withAnimation(.easeOut(duration: 0.35)) { showsFace = true }
                        try? await Task.sleep(for: .seconds(1.05))
                        withAnimation(.easeIn(duration: 0.3)) { showsFace = false }
                    }
            }
        }
        .animation(.easeOut(duration: 0.3), value: isOn)
        .allowsHitTesting(isOn)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Dissolves into haze and comes back out of it.
    func hazy(_ isHidden: Bool) -> some View {
        opacity(isHidden ? 0 : 1)
            .blur(radius: isHidden ? 8 : 0)
            .animation(isHidden ? .easeIn(duration: 0.25) : .easeOut(duration: 0.5), value: isHidden)
    }
}

/// Words that fade into other words when what they say changes on one page.
struct HazyText: View {
    let text: String
    @State private var shown: String
    @State private var isHidden = false

    init(_ text: String) {
        self.text = text
        _shown = State(initialValue: text)
    }

    var body: some View {
        Text(shown)
            .hazy(isHidden)
            .accessibilityLabel(text)
            .task(id: text) {
                guard shown != text else { return isHidden = false }
                isHidden = true
                try? await Task.sleep(for: .seconds(0.22))
                guard !Task.isCancelled else { return }
                shown = text
                isHidden = false
            }
    }
}
