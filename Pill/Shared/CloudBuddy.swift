import SwiftUI

/// The cloud from the app icon, alive: it floats, blinks, talks and listens.
struct CloudBuddy: View {
    enum Mood { case calm, talking, listening, happy }

    let mood: Mood
    var width: CGFloat = 240
    /// Fewer frames where it is small and always there.
    var frameRate: Double = 30

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The cloud's own drawing board, in the icon's pixels.
    private static let board = CGSize(width: 720, height: 616)
    private static let eyes = [Eye(x: 456, y: 262, width: 51, height: 75, tilt: 16),
                               Eye(x: 607.5, y: 252, width: 45, height: 71, tilt: 13)]
    private static let mouth = CGPoint(x: 549, y: 346)

    private var scale: CGFloat { width / Self.board.width }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0.5 : timeline.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                Image(.cloudBody).resizable()
                ForEach(Self.eyes, id: \.x) { eye in
                    EyeShape(isHappy: mood == .happy)
                        .fill(CloudSea.ink)
                        .frame(width: eye.width, height: eye.height)
                        .scaleEffect(y: blink(at: time))
                        .rotationEffect(.degrees(mood == .happy ? 0 : eye.tilt))
                        .position(x: eye.x, y: eye.y)
                }
                mouth(at: time)
                    .position(Self.mouth)
                VoiceLines()
                    .fill(.white)
                    .opacity(mood == .talking ? lines(at: time) : 0)
            }
            .frame(width: Self.board.width, height: Self.board.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: Self.board.height * scale, alignment: .topLeading)
            .offset(y: reduceMotion ? 0 : sin(time * 1.5) * min(4, width * 0.03))
        }
        .animation(.snappy, value: mood)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func mouth(at time: TimeInterval) -> some View {
        switch mood {
        case .talking:
            TalkingMouth().fill(CloudSea.ink)
                .frame(width: 54, height: 54)
                .scaleEffect(x: 1, y: reduceMotion ? 1 : openness(at: time))
        case .calm, .listening:
            Smile().stroke(CloudSea.ink, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .frame(width: 44, height: 16)
        case .happy:
            Grin().fill(CloudSea.ink)
                .frame(width: 84, height: 48)
        }
    }

    /// Shut for a moment every few seconds.
    private func blink(at time: TimeInterval) -> CGFloat {
        guard mood != .happy, !reduceMotion else { return 1 }
        let beat = time.truncatingRemainder(dividingBy: 3.7)
        return beat < 0.14 ? 0.1 : 1
    }

    /// Syllables: two waves that never line up the same way twice.
    private func openness(at time: TimeInterval) -> CGFloat {
        0.72 + 0.34 * sin(time * 13) * sin(time * 4.3 + 1)
    }

    private func lines(at time: TimeInterval) -> CGFloat {
        sin(time * 4.3 + 1) > -0.55 ? 1 : 0
    }

    private struct Eye {
        let x, y, width, height: CGFloat
        let tilt: Double
    }
}

/// An oval, or an upturned arc when happy.
private struct EyeShape: Shape {
    let isHappy: Bool

    func path(in rect: CGRect) -> Path {
        guard isHappy else { return Path(ellipseIn: rect) }
        var arc = Path()
        arc.move(to: CGPoint(x: rect.minX, y: rect.midY + 10))
        arc.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY + 10), control: CGPoint(x: rect.midX, y: rect.minY - 12))
        return arc.strokedPath(StrokeStyle(lineWidth: 14, lineCap: .round))
    }
}

/// The icon's drop-shaped mouth.
private struct TalkingMouth: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 34))
        path.addCurve(to: CGPoint(x: 45, y: 0), control1: CGPoint(x: 0, y: 14), control2: CGPoint(x: 25, y: 0))
        path.addCurve(to: CGPoint(x: 52.5, y: 10), control1: CGPoint(x: 51, y: 0), control2: CGPoint(x: 54, y: 4))
        path.addCurve(to: CGPoint(x: 18, y: 54), control1: CGPoint(x: 48, y: 31), control2: CGPoint(x: 36, y: 54))
        path.addCurve(to: CGPoint(x: 0, y: 34), control1: CGPoint(x: 7, y: 54), control2: CGPoint(x: 0, y: 45))
        return path
    }
}

private struct Smile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY * 2))
        return path
    }
}

private struct Grin: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY), control1: CGPoint(x: rect.maxX - 4, y: rect.maxY * 1.3),
                      control2: CGPoint(x: rect.minX + 4, y: rect.maxY * 1.3))
        return path
    }
}

/// The three lines beside the icon's mouth, thicker at the far end.
private struct VoiceLines: Shape {
    private static let lines: [(CGPoint, CGFloat, CGPoint, CGFloat)] = [
        (CGPoint(x: 738, y: 252), 12, CGPoint(x: 796, y: 208), 15.5),
        (CGPoint(x: 756, y: 304), 12, CGPoint(x: 826, y: 293), 15.5),
        (CGPoint(x: 750, y: 357), 12, CGPoint(x: 797, y: 379), 14.5),
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (thin, r0, thick, r1) in Self.lines {
            let dx = thick.x - thin.x, dy = thick.y - thin.y
            let angle = atan2(dy, dx), lean = acos((r0 - r1) / hypot(dx, dy))
            path.move(to: CGPoint(x: thick.x + r1 * cos(angle - lean), y: thick.y + r1 * sin(angle - lean)))
            path.addArc(center: thick, radius: r1, startAngle: .radians(angle - lean), endAngle: .radians(angle + lean), clockwise: false)
            path.addArc(center: thin, radius: r0, startAngle: .radians(angle + lean), endAngle: .radians(angle - lean + 2 * .pi), clockwise: false)
            path.closeSubpath()
        }
        return path
    }
}
