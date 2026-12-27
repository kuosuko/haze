#if DEBUG
import SwiftUI

/// Stands in for OpenAI's page when the welcome is only being tried out: takes
/// a press of the button or the made-up code, and never leaves the phone.
struct RehearsalPage: View {
    let connect: ChatGPTConnect
    let asksForCode: Bool

    @State private var typed = ""
    @State private var isWrong = false
    @FocusState private var typing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(localized: "測試頁，不會連到 OpenAI"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.haze)
                Text(asksForCode ? String(localized: "輸入代碼") : String(localized: "以 ChatGPT 登入"))
                    .font(.system(size: 28, weight: .bold))
                    .padding(.top, 4)
                Text(asksForCode ? String(localized: "真的那一頁會先請你登入 ChatGPT，再問這組代碼。")
                    : String(localized: "真的那一頁會請你登入 ChatGPT，再按「繼續」。"))
                    .font(.system(size: 16))
                    .foregroundStyle(Color.haze)
                    .padding(.top, 6)
                if asksForCode { codeField }
                if isWrong {
                    Text(String(localized: "代碼不對，再看一次上面那組。"))
                        .font(.system(size: 14))
                        .foregroundStyle(.red)
                        .padding(.top, 8)
                }
                Button(String(localized: "繼續"), action: enter)
                    .buttonStyle(MainButton())
                    .disabled(asksForCode && typed.isEmpty || connect.succeeded)
                    .padding(.top, 16)
                Button(String(localized: "關閉")) { connect.showingPage = false }
                    .buttonStyle(QuietButton())
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(CloudSea.ink)
        .background(.white)
        .sensoryFeedback(.error, trigger: isWrong) { $1 }
    }

    private var codeField: some View {
        TextField(String(localized: "代碼"), text: $typed,
                  prompt: Text(String(localized: "上面那組代碼")).foregroundStyle(CloudSea.ink.opacity(0.4)))
            .tint(CloudSea.ink)
            .font(.system(size: 20, weight: .semibold, design: .monospaced))
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .submitLabel(.continue)
            .focused($typing)
            .onSubmit(enter)
            .onChange(of: typed) { isWrong = false }
            .padding(.horizontal, 18)
            .frame(height: 56)
            .background(CloudSea.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 24)
    }

    private func enter() {
        guard asksForCode else { return connect.enter() }
        isWrong = !connect.enter(typed)
        if !isWrong { typing = false }
    }
}
#endif
