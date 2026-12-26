import SwiftUI

extension Color {
    /// Second-level text on the sky and on the clouds alike.
    static let haze = CloudSea.ink.opacity(0.68)
}

/// The one thing to do on a page.
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .contentShape(Capsule())
            // Interactive glass answers the press by itself.
            .glassEffect(.regular.tint(CloudSea.ink.opacity(isEnabled ? 0.92 : 0.5)).interactive(isEnabled), in: Capsule())
    }
}

/// The other way on, when there is one.
struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.haze)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

extension View {
    /// A sheet of glass over the sky, the clouds showing through softly.
    func card(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .glassEffect(.regular.tint(.white.opacity(0.35)), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
