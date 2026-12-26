import Observation
import SafariServices
import SwiftUI
import UniformTypeIdentifiers

/// Signing in to ChatGPT with a code typed on OpenAI's own page. The password
/// never passes through Haze.
@MainActor
@Observable
final class ChatGPTConnect {
    enum State: Equatable {
        case idle
        case starting
        case waiting(CodexDeviceLogin.Code)
        case failed(String)
    }

    private(set) var state = State.idle
    var showingPage = false
    /// Signed in, with the page still open: a moment to see that it worked.
    private(set) var succeeded = false
    @ObservationIgnored private var work: Task<Void, Never>?

    #if DEBUG
    /// Goes through the motions with a made-up code and never reaches OpenAI.
    var isRehearsal = false
    private var onRehearsed: (() async -> Void)?

    private func rehearse(onSignedIn: @escaping () async -> Void) {
        onRehearsed = onSignedIn
        work = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { wait(for: .madeUp()) }
        }
    }

    /// The made-up code, typed on the made-up page. As forgiving as people type.
    func enter(_ typed: String) -> Bool {
        func plain(_ text: String) -> String { text.uppercased().filter { $0.isLetter || $0.isNumber } }
        guard case .waiting(let code) = state, plain(typed) == plain(code.userCode), let onRehearsed else { return false }
        work?.cancel()
        work = Task { await succeed(onRehearsed) }
        return true
    }

    convenience init(state: State) {
        self.init()
        self.state = state
    }
    #endif

    /// Gets a code and waits, up to 15 minutes, until it has been typed.
    func start(onSignedIn: @escaping () async -> Void) {
        work?.cancel()
        PendingCode.clear()
        succeeded = false
        state = .starting
        #if DEBUG
        if isRehearsal { return rehearse(onSignedIn: onSignedIn) }
        #endif
        work = Task {
            do {
                let code = try await CodexDeviceLogin.requestCode()
                try Task.checkCancellation()
                wait(for: code)
                try await CodexDeviceLogin.finish(code)
                await succeed(onSignedIn)
            } catch {
                guard !Task.isCancelled else { return }
                PendingCode.clear()
                showingPage = false
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// From now on the keyboard has the code too.
    private func wait(for code: CodexDeviceLogin.Code) {
        PendingCode.offer(code.userCode)
        state = .waiting(code)
    }

    /// Copied as well, for pasting by hand.
    func openPage(for code: CodexDeviceLogin.Code) {
        copy(code)
        showingPage = true
    }

    private func succeed(_ onSignedIn: () async -> Void) async {
        PendingCode.clear()
        await onSignedIn()
        if showingPage {
            succeeded = true
            try? await Task.sleep(for: .seconds(1.6))
            showingPage = false
        }
        state = .idle
    }

    /// For this phone only, and gone when the code is.
    func copy(_ code: CodexDeviceLogin.Code) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code.userCode]],
                                      options: [.localOnly: true, .expirationDate: Date.now + PendingCode.life])
    }

    func cancel() {
        work?.cancel()
        PendingCode.clear()
        showingPage = false
        state = .idle
    }
}

/// OpenAI's page with the cloud along on top: what to do, the code at hand,
/// and word the moment it has worked.
struct SignInPage: View {
    let code: CodexDeviceLogin.Code
    let connect: ChatGPTConnect
    /// Haze is among the keyboards, so it can type the code.
    let hasKeyboard: Bool

    var body: some View {
        VStack(spacing: 0) {
            SignInGuide(code: code.userCode, hasKeyboard: hasKeyboard, succeeded: connect.succeeded) { connect.copy(code) }
            page.ignoresSafeArea(edges: [.horizontal, .bottom])
        }
        // Room for the handle.
        .padding(.top, 8)
        .background { CloudSea.sky.ignoresSafeArea() }
        .sensoryFeedback(.success, trigger: connect.succeeded) { $1 }
    }

    @ViewBuilder
    private var page: some View {
        #if DEBUG
        if connect.isRehearsal {
            RehearsalPage(connect: connect)
        } else {
            SafariPage(url: code.page) { connect.showingPage = false }
        }
        #else
        SafariPage(url: code.page) { connect.showingPage = false }
        #endif
    }
}

struct SignInGuide: View {
    let code: String
    let hasKeyboard: Bool
    let succeeded: Bool
    let copy: () -> Void

    @State private var copies = 0

    private var title: String {
        if succeeded { return String(localized: "成功，接上了") }
        return hasKeyboard ? String(localized: "登入後，切到 Haze 鍵盤貼代碼") : String(localized: "登入後，貼上代碼")
    }

    var body: some View {
        HStack(spacing: 14) {
            CloudBuddy(mood: succeeded ? .happy : .listening, width: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if succeeded {
                    Text(String(localized: "馬上帶你回去")).font(.system(size: 14)).foregroundStyle(Color.haze)
                } else {
                    Button {
                        copy()
                        copies += 1
                    } label: {
                        HStack(spacing: 6) {
                            Text(code).font(.system(size: 17, weight: .semibold, design: .monospaced))
                            Image(systemName: copies > 0 ? "checkmark" : "doc.on.doc").font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(.white, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "複製代碼"))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if succeeded {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(red: 0.13, green: 0.6, blue: 0.27))
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(CloudSea.ink)
        .padding(.horizontal, 20)
        .frame(height: 100)
        .animation(.spring(duration: 0.45, bounce: 0.3), value: succeeded)
        .sensoryFeedback(.selection, trigger: copies)
    }
}

/// OpenAI's page in Safari's own view: Haze can't read what is typed there,
/// and stays in front, so it notices at once when the sign-in is done.
struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    /// The page's own way out.
    let done: () -> Void

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        private let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { done() }
    }
}
