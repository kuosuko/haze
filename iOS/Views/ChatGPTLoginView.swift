import SafariServices
import SwiftUI

/// Signs in to ChatGPT with a code typed on OpenAI's own page. The password
/// never passes through Stick.
struct ChatGPTLoginView: View {
    let onSignedIn: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .starting
    /// Raised to ask for a new code.
    @State private var attempt = 0
    @State private var showingPage = false

    private enum Step: Equatable {
        case starting
        case waiting(CodexDeviceLogin.Code)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    content
                } footer: {
                    Text(String(localized: "登入頁若顯示未開啟裝置代碼登入，先到 ChatGPT 設定的「安全性」開啟，再回來取得新代碼。"))
                }
                Section {
                } footer: {
                    Text(String(localized: "使用 Codex 的登入方式，並非 OpenAI 提供給其他 App 的正式服務，隨時可能失效。錄音會傳到 OpenAI。"))
                }
            }
            .navigationTitle(String(localized: "登入 ChatGPT"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task(id: attempt) { await signIn() }
        .sensoryFeedback(.error, trigger: step) { if case .failed = $1 { true } else { false } }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .starting:
            HStack(spacing: 12) {
                ProgressView()
                Text(String(localized: "取得代碼中…")).foregroundStyle(.secondary)
            }
        case .waiting(let code):
            VStack(spacing: 6) {
                Text(code.userCode)
                    .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .textSelection(.enabled)
                Text(String(localized: "在登入頁輸入這組代碼，15 分鐘內有效"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            Button(String(localized: "複製代碼並開啟登入頁"), systemImage: "safari") {
                UIPasteboard.general.string = code.userCode
                showingPage = true
            }
            .fullScreenCover(isPresented: $showingPage) {
                SafariPage(url: code.page).ignoresSafeArea()
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.red)
            Button(String(localized: "取得新代碼"), systemImage: "arrow.clockwise") { attempt += 1 }
        }
    }

    private func signIn() async {
        step = .starting
        do {
            let code = try await CodexDeviceLogin.requestCode()
            step = .waiting(code)
            try await CodexDeviceLogin.finish(code)
            showingPage = false
            onSignedIn()
            dismiss()
        } catch {
            guard !Task.isCancelled else { return }
            showingPage = false
            step = .failed(error.localizedDescription)
        }
    }
}

/// OpenAI's page in Safari's own view: Stick can't read what is typed there,
/// and stays in front, so it notices at once when the sign-in is done.
private struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
