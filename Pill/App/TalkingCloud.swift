import SwiftUI

/// The cloud on the home page is the way to the settings. It says so itself:
/// a line, a pause, the next line.
struct TalkingCloud: View {
    let mood: CloudBuddy.Mood
    let width: CGFloat
    /// While the user is the one talking.
    let isQuiet: Bool
    let action: () -> Void

    private static let lines = [
        String(localized: "要設定什麼，點我就好。"),
        String(localized: "想用文言文傳訊息？點我。"),
        String(localized: "語氣和翻譯，可以一起用。"),
        String(localized: "點我，教我一種新語氣。"),
    ]
    private static let talks = Duration.seconds(2.2)
    private static let rests = Duration.seconds(6)

    @State private var line = 0
    @State private var isTalking = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                if !isQuiet { bubble.transition(.opacity.combined(with: .scale(0.9, anchor: .bottom))) }
                CloudBuddy(mood: isTalking && !isQuiet ? .talking : mood, width: width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PillPress())
        .allowsHitTesting(!isQuiet)
        .accessibilityLabel(String(localized: "設定"))
        .accessibilityHidden(isQuiet)
        .task(id: isQuiet) { await talk() }
    }

    private var bubble: some View {
        Text(Self.lines[line])
            .font(.system(size: 17, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .id(line)
            .transition(.opacity)
            .padding(.horizontal, 20)
            .frame(height: 46)
            .background(.white.opacity(0.85), in: SpeechBubble())
    }

    private func talk() async {
        guard !isQuiet else { return isTalking = false }
        do {
            while true {
                isTalking = true
                try await Task.sleep(for: Self.talks)
                isTalking = false
                try await Task.sleep(for: Self.rests)
                withAnimation(.snappy) { line = (line + 1) % Self.lines.count }
            }
        } catch {
            // The page was left, or the user began to talk.
        }
    }
}

/// Its tail points at the mouth, right of the middle.
private struct SpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 22, style: .continuous)
        let tip = CGPoint(x: rect.midX + 24, y: rect.maxY + 11)
        var tail = Path()
        tail.move(to: CGPoint(x: rect.midX + 6, y: rect.maxY - 2))
        tail.addQuadCurve(to: tip, control: CGPoint(x: rect.midX + 12, y: rect.maxY + 6))
        tail.addQuadCurve(to: CGPoint(x: rect.midX + 26, y: rect.maxY - 2), control: CGPoint(x: rect.midX + 24, y: rect.maxY + 4))
        tail.closeSubpath()
        path = path.union(tail)
        return path
    }
}
