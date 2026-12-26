import SwiftUI

/// Haze: dictation for the family. Sign in to ChatGPT, add the keyboard, talk.
@main
struct PillApp: App {
    @State private var setup = PillSetup()

    var body: some Scene {
        WindowGroup {
            PillRoot(setup: setup)
        }
    }
}

struct PillRoot: View {
    /// The real one, underneath a rehearsal.
    private let real: PillSetup
    @State private var rehearsal: PillSetup?
    private var setup: PillSetup { rehearsal ?? real }

    init(setup: PillSetup) { real = setup }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tide = Tide()

    var body: some View {
        ZStack {
            if setup.page == .home {
                PillHome(setup: real, rehearse: rehearse).transition(.opacity)
            } else {
                Onboarding(setup: setup, tide: tide).id(setup.isRehearsal).transition(.opacity)
            }
            FinaleView(tide: tide, landing: PillHome.level(for: real.usage))
        }
        .onChange(of: reduceMotion, initial: true) { tide.isOff = reduceMotion }
        .animation(.easeInOut(duration: 0.4), value: setup.page == .home)
        .onChange(of: setup.page) { if setup.isRehearsal, $1 == .home { rehearsal = nil } }
        // A daytime sky, whatever the phone is set to.
        .preferredColorScheme(.light)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await setup.refresh() } }
        }
    }

    /// Test builds can go through the welcome again.
    private var rehearse: (() -> Void)? {
        #if DEBUG
        { rehearsal = .rehearsal() }
        #else
        nil
        #endif
    }
}
