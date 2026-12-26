import SwiftUI

/// What the cloud says, typed as it is said: the whole app in one line.
struct SpokenBubble: View {
    private static let lines = [String(localized: "晚上七點，老地方見。"), String(localized: "媽，我到家了。"),
                                String(localized: "幫我買一盒雞蛋。")]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var typed = ""

    var body: some View {
        HStack(spacing: 3) {
            Text(typed)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(red: 0.24, green: 0.47, blue: 0.82))
                .frame(width: 3, height: 24)
        }
        .font(.system(size: 20, weight: .medium))
        .frame(height: 28)
        .card(padding: 16)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .task { await type() }
    }

    private func type() async {
        guard !reduceMotion else { return typed = Self.lines[0] }
        do {
            while true {
                for line in Self.lines {
                    for character in line {
                        typed.append(character)
                        try await Task.sleep(for: .milliseconds(120))
                    }
                    try await Task.sleep(for: .seconds(1.8))
                    typed = ""
                    try await Task.sleep(for: .milliseconds(350))
                }
            }
        } catch {
            // The page was left.
        }
    }
}

/// The cloud and ChatGPT. Signed in, they move together and get talking:
/// sound goes over, words come back.
struct AccountPair: View {
    let mood: CloudBuddy.Mood
    let isJoined: Bool

    var body: some View {
        HStack(spacing: isJoined ? 2 : 36) {
            CloudBuddy(mood: mood, width: 138)
            Prop(image: .friend, width: 142)
        }
        .padding(.top, isJoined ? 62 : 0)
        .overlay(alignment: .top) {
            Prop(image: .chatBubbles, width: 118)
                .scaleEffect(isJoined ? 1 : 0.3, anchor: .bottom)
                .opacity(isJoined ? 1 : 0)
        }
        .animation(.spring(duration: 0.6, bounce: 0.3), value: isJoined)
    }
}

/// The key that switches keyboards, for the cloud to sit above.
struct Keycap: View {
    var width: CGFloat = 124

    var body: some View {
        Prop(image: .keycap, width: width)
            .overlay(alignment: .top) {
                Image(systemName: "globe")
                    .font(.system(size: width * 0.226, weight: .medium))
                    .padding(.top, width * 0.137)
            }
            .accessibilityHidden(true)
    }
}

/// The sign-in code on a row of little keys. A tap copies it.
struct CodeCard: View {
    let code: String
    let copy: () -> Void
    let renew: () -> Void
    @State private var copies = 0
    @State private var showsCopied = false
    @State private var showingHelp = false

    var body: some View {
        VStack(spacing: 16) {
            Button {
                copy()
                copies += 1
            } label: {
                VStack(spacing: 14) {
                    CodeKeys(code: code)
                    Label(showsCopied ? String(localized: "已複製") : String(localized: "按一下複製"),
                          systemImage: showsCopied ? "checkmark" : "square.on.square")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(showsCopied ? CloudSea.ink : Color.haze)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PillPress())
            .accessibilityLabel(String(localized: "代碼 \(code.map(String.init).joined(separator: " "))"))
            .accessibilityHint(String(localized: "按一下複製"))
            .sensoryFeedback(.success, trigger: copies)
            .task(id: copies) {
                guard copies > 0 else { return }
                withAnimation(.snappy) { showsCopied = true }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { withAnimation(.snappy) { showsCopied = false } }
            }
            if showingHelp {
                VStack(spacing: 4) {
                    Text(String(localized: "先到 ChatGPT 設定的「安全性」，開啟裝置代碼登入，再取得新代碼。代碼 15 分鐘內有效。"))
                        .font(.system(size: 15))
                        .foregroundStyle(Color.haze)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(String(localized: "取得新代碼"), action: renew).buttonStyle(QuietButton())
                }
            } else {
                Button(String(localized: "登入頁不接受代碼？")) { withAnimation(.snappy) { showingHelp = true } }
                    .buttonStyle(QuietButton())
            }
        }
    }
}

/// The two switches to turn on in Settings, turning themselves on.
struct SwitchesDemo: View {
    let isDone: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = 0
    private let names = SettingsNames.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                row("Haze", isOn: isDone || on > 0)
                Divider().padding(.leading, 18)
                row(names.fullAccess, isOn: isDone || on > 1)
            }
            .accessibilityHidden(true)
            Text(String(localized: "iOS 詢問時選「\(names.allow)」。\n只有你錄下的話會傳出去。"))
                .font(.system(size: 14))
                .foregroundStyle(Color.haze)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
        }
        .card(padding: 0)
        .task(id: isDone) { await play() }
    }

    private func row(_ name: String, isOn: Bool) -> some View {
        HStack {
            Text(name).font(.system(size: 17))
            Spacer()
            Capsule()
                .fill(isOn ? Color(red: 0.2, green: 0.78, blue: 0.35) : CloudSea.ink.opacity(0.14))
                .frame(width: 54, height: 30)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(.white).frame(width: 32, height: 24).padding(3)
                }
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
    }

    private func play() async {
        guard !isDone, !reduceMotion else { return on = 2 }
        do {
            while true {
                withAnimation(.snappy) { on = 0 }
                for step in 1...2 {
                    try await Task.sleep(for: .seconds(0.9))
                    withAnimation(.snappy) { on = step }
                }
                try await Task.sleep(for: .seconds(2.6))
            }
        } catch {
            // The page was left.
        }
    }
}

/// How to get to the keyboard and speak.
struct TrialHints: View {
    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow { Text(verbatim: "1").foregroundStyle(Color.haze); Text("按住 \(Image(systemName: "globe")) 選「Haze」") }
            GridRow { Text(verbatim: "2").foregroundStyle(Color.haze); Text("按一下雲，說話，再按「完成」") }
        }
        .font(.system(size: 17))
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// Drops in from the top on the way back from Settings: did it work?
struct OutcomeBanner: View {
    let outcome: PillSetup.Outcome

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: outcome == .added ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(outcome == .added ? Color(red: 0.13, green: 0.6, blue: 0.27) : Color(red: 0.75, green: 0.42, blue: 0.05))
            Text(outcome == .added ? String(localized: "成功，Haze 已加入") : String(localized: "還沒看到 Haze 打開"))
        }
        .font(.system(size: 16, weight: .semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
