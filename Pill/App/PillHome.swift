import SwiftUI

/// After the welcome: how much of the plan is left, and somewhere to talk.
struct PillHome: View {
    let setup: PillSetup
    /// Goes through the welcome again; test builds only.
    var rehearse: (() -> Void)?

    @State private var confirmingSignOut = false
    @State private var trial = ""
    @FocusState private var trying: Bool
    /// What the bar shows: it fills up on arrival.
    @State private var filled = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// As much cloud as there is plan left.
    static func level(for usage: ChatGPTUsage?) -> Float { 0.1 + 0.16 * Float(usage?.remaining() ?? 50) / 100 }

    private var left: Int? { setup.usage?.remaining() }

    var body: some View {
        GeometryReader { space in
            // Everything fits on one page. Only larger text, or the keyboard, makes it scroll.
            ScrollView {
                VStack(spacing: 0) {
                    if !trying { Spacer(minLength: 20) }
                    CloudBuddy(mood: trying ? .listening : setup.usage?.isLow() == true ? .calm : .happy, width: trying ? 84 : 132)
                        .padding(.top, trying ? 16 : 0)
                    if !trying {
                        remaining
                            .padding(.top, 12)
                            .transition(.opacity)
                        Spacer(minLength: 24)
                    }
                    // While trying it out, the field has the room to itself.
                    TextField(String(localized: "在這裡試說一句"), text: $trial, axis: .vertical)
                        .font(.system(size: 17))
                        .lineLimit(trying ? 3...6 : 1...3)
                        .focused($trying)
                        .tint(CloudSea.ink)
                        .card()
                        .padding(.top, trying ? 20 : 0)
                    if !trying { account.padding(.top, 8) }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: trying ? nil : space.size.height)
                .contentShape(Rectangle())
                .onTapGesture { trying = false }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.snappy, value: trying)
        // The camera of a folded iPhone Duo sits beside the cloud, not the cards.
        .ignoresSafeArea(.container, edges: .horizontal)
        .foregroundStyle(CloudSea.ink)
        .background {
            Sky { Self.level(for: setup.usage) }
        }
    }

    @ViewBuilder
    private var remaining: some View {
        if setup.login == nil {
            VStack(spacing: 10) {
                Text(String(localized: "Apple 聽寫"))
                    .font(.system(size: 32, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(String(localized: "在手機上轉成文字，不需要帳號。\n登入 ChatGPT，中英夾雜也聽得準。"))
                    .font(.system(size: 17))
                    .lineSpacing(4)
                    .foregroundStyle(Color.haze)
            }
            .multilineTextAlignment(.center)
        } else if let left, let usage = setup.usage, let window = usage.tightest() {
            VStack(spacing: 0) {
                Text(verbatim: "\(left)%")
                    .font(.system(size: 80, weight: .heavy, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .accessibilityLabel(String(localized: "ChatGPT 額度剩 \(left)%"))
                CloudBar(fraction: Double(filled) / 100, isLow: usage.isLow())
                    .frame(maxWidth: 300)
                    .padding(.top, 4)
                    .onAppear { withAnimation(reduceMotion ? nil : .smooth(duration: 0.9)) { filled = left } }
                    .onChange(of: left) { withAnimation(.smooth) { filled = left } }
                // The number already says how much; this says of what, and until when.
                Text(usage.warning() ?? caption(window, isFull: left == 100))
                    .font(.system(size: 17))
                    .foregroundStyle(Color.haze)
                    .padding(.top, 14)
                ForEach(usage.windows.filter { $0 != window }, id: \.length) { other in
                    Text("\(other.name)額度還有 \(other.remaining())%")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.haze)
                        .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)
        } else {
            VStack(spacing: 2) {
                if let failure = setup.usageFailure {
                    Text(failure)
                        .foregroundStyle(Color.haze)
                        .multilineTextAlignment(.center)
                    Button(String(localized: "重試")) { Task { await setup.refreshUsage() } }.buttonStyle(QuietButton())
                } else if setup.usage != nil {
                    Text(String(localized: "這個帳號沒有列出額度上限。")).foregroundStyle(Color.haze)
                } else {
                    ProgressView().tint(CloudSea.ink)
                }
            }
        }
    }

    /// Full has nothing to wait for.
    private func caption(_ window: ChatGPTUsage.Window, isFull: Bool) -> String {
        isFull ? String(localized: "\(window.name)的 ChatGPT 額度")
            : String(localized: "\(window.name)額度・\(ChatGPTUsage.wait(until: window.resets))恢復")
    }

    @ViewBuilder
    private var account: some View {
        if setup.login == nil { signIn } else { signedIn }
    }

    private var signIn: some View {
        VStack(spacing: 0) {
            Button(action: setup.connect) {
                HStack(spacing: 10) {
                    Image(.chatGPTMark).resizable().frame(width: 22, height: 22)
                    Text(String(localized: "以 ChatGPT 登入"))
                }
            }
            .buttonStyle(MainButton())
            .padding(.top, 8)
            if let rehearse { Button(String(localized: "重看介紹（測試）"), action: rehearse).buttonStyle(QuietButton()) }
        }
    }

    private var signedIn: some View {
        HStack(spacing: 10) {
            Image(.chatGPTMark).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
            Text(setup.login?.email ?? String(localized: "已登入 ChatGPT")).font(.system(size: 15)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Menu {
                if let rehearse {
                    Button(String(localized: "重看介紹（測試）"), systemImage: "arrow.counterclockwise", action: rehearse)
                }
                Button(String(localized: "登出"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmingSignOut = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "帳號選項"))
            .confirmationDialog(String(localized: "登出後，改用 Apple 聽寫。"), isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button(String(localized: "登出"), role: .destructive) { Task { await setup.signOut() } }
            }
        }
        .foregroundStyle(Color.haze)
        .padding(.leading, 18)
        .padding(.trailing, 6)
    }
}

private extension ChatGPTUsage.Window {
    var name: String {
        let hours = Int((length / 3600).rounded())
        return switch hours {
        case ..<1: String(localized: "目前")
        case ..<24: String(localized: "每 \(hours) 小時")
        case 168: String(localized: "每週")
        default: String(localized: "每 \(hours / 24) 天")
        }
    }
}
