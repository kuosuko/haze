import SwiftUI

/// The cloud, small and still: Live Activities can't run its animation.
struct GuideCloud: View {
    var width: CGFloat = 44
    private static let ink = Color(red: 0.07, green: 0.14, blue: 0.25)

    var body: some View {
        Image("GuideCloud").resizable().scaledToFit().frame(width: width)
            .overlay {
                ForEach([(0.633, 0.425), (0.844, 0.409)], id: \.0) { x, y in
                    Ellipse().fill(Self.ink)
                        .frame(width: width * 0.075, height: width * 0.11)
                        .position(x: width * x, y: width * 0.856 * y)
                }
            }
            .accessibilityHidden(true)
    }
}

struct GuideText: View {
    let stage: SettingsGuide.Stage

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(stage.title).font(.headline)
            HStack(spacing: 4) {
                if stage.isProgress { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                Text(stage.detail).opacity(0.7)
            }
            .font(.subheadline)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}

/// The next thing to touch, as a picture.
struct GuideSymbol: View {
    let stage: SettingsGuide.Stage

    var body: some View {
        Image(systemName: stage.symbol)
            .foregroundStyle(stage.symbol == "checkmark" ? .green : .white)
            .accessibilityLabel(stage.title)
    }
}
