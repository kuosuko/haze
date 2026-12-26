import SwiftUI

/// What is left of the plan, as a bank of cloud: solid at the start, coming
/// apart into the sky's dots where it ends.
struct CloudBar: View, Animatable {
    /// 0…1.
    var fraction: Double
    var isLow = false

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    private static let dot: CGFloat = 3
    /// How far the end takes to thin out, in dots.
    private static let fray: Double = 14

    var body: some View {
        Canvas { context, size in
            let columns = Int(size.width / Self.dot), rows = Int((size.height / Self.dot).rounded(.up))
            // Nothing left is empty, and all of it is full to the last dot.
            let end = fraction * (Double(columns) + Self.fray)
            var cloud = Path()
            for column in 0..<columns {
                let light = min(max((end - Double(column)) / Self.fray, 0), 1)
                guard light > 0 else { break }
                for row in 0..<rows where Float(light) > CloudPainter.thresholds[(row & 7) * 8 + (column & 7)] {
                    cloud.addRect(CGRect(x: CGFloat(column) * Self.dot, y: CGFloat(row) * Self.dot, width: Self.dot, height: Self.dot))
                }
            }
            context.fill(cloud, with: .color(isLow ? .orange : .white), style: FillStyle(antialiased: false))
        }
        .frame(height: 24)
        .background(CloudSea.ink.opacity(0.13))
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}
