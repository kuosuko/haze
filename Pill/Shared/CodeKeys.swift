import SwiftUI

/// The sign-in code on a row of little keys, the same in the app and on the
/// keyboard that types it.
struct CodeKeys: View {
    let code: String
    var height: CGFloat = 54

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(code.enumerated()), id: \.offset) { index, character in
                if character == "-" {
                    Capsule().fill(CloudSea.ink.opacity(0.35)).frame(width: 9, height: 3)
                } else {
                    CodeKey(character: character, order: index, height: height)
                }
            }
        }
    }
}

/// One character of the code: a white key, dithered at its foot like the
/// clouds. They drop in one after another.
private struct CodeKey: View {
    let character: Character
    let order: Int
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDown = false

    var body: some View {
        Text(String(character))
            .font(.system(size: height * 0.48, weight: .bold, design: .rounded).monospacedDigit())
            .minimumScaleFactor(0.7)
            .padding(.bottom, 6)
            .frame(maxWidth: 38)
            .frame(height: height)
            .background {
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                    // Rows of dots, closer together towards the foot.
                    let dot: CGFloat = 2.5
                    for row in 0..<5 {
                        for column in 0..<Int(size.width / dot + 1) where row < 3 ? (column + row) % 2 == 0 : (column + row * 2) % 4 == 0 {
                            context.fill(Path(CGRect(x: CGFloat(column) * dot, y: size.height - CGFloat(row + 1) * dot, width: dot, height: dot)),
                                         with: .color(CloudSea.sky))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .overlay(alignment: .bottom) {
                UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10, style: .continuous)
                    .fill(CloudSea.ink)
                    .frame(height: 10)
                    .mask(alignment: .bottom) { Rectangle().frame(height: 2) }
            }
            .offset(y: isDown || reduceMotion ? 0 : -18)
            .opacity(isDown || reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.4, bounce: 0.35).delay(0.1 + Double(order) * 0.045)) { isDown = true }
            }
    }
}
