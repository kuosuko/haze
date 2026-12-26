import SwiftUI

/// A drawing by its width: the props share the cloud's white dots and navy ink.
struct Prop: View {
    let image: ImageResource
    let width: CGFloat

    var body: some View {
        Image(image)
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .accessibilityHidden(true)
    }
}

/// The sky behind every page: sun and far clouds, and the sea of cloud below.
struct Sky: View {
    /// Pages passed. Far things slide as the pages turn, near ones faster, so
    /// the welcome reads as one trip across the same sky.
    var step: CGFloat = 0
    /// Behind another page there is nothing to see.
    var isPaused = false
    /// How high the clouds stand, as a share of the screen.
    let level: () -> Float

    var body: some View {
        GeometryReader { safe in
            // Clear of a camera at the side, as on the folded iPhone Duo.
            let side = safe.safeAreaInsets.trailing
            GeometryReader { space in
                let width = space.size.width, height = space.size.height
                CloudSea.sky
                Prop(image: .sun, width: side > 0 ? 84 : 104)
                    .position(x: width - side - (side > 0 ? 28 : 36) - step * 8, y: step < 4 ? max(height * 0.1, 76) : -80)
                Prop(image: .farCloud, width: 92)
                    .position(x: 30 - step * 34, y: height * 0.15)
                // A short sky has no room for these.
                if height > 700 {
                    Prop(image: .farCloud, width: 64)
                        .position(x: step < 4 ? width + 80 - step * 118 : -60, y: height * 0.165)
                    Prop(image: .farCloud, width: 76)
                        .position(x: width + 330 - step * 82, y: height * 0.2)
                }
                CloudSea(motion: .drifting, dot: 4, isPaused: isPaused, level: level)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .accessibilityHidden(true)
    }
}
