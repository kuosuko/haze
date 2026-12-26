import SwiftUI

/// The ChatGPT endpoint: which account, on or off, sign in again or out.
struct ChatGPTEndpointView: View {
    @Bindable var store: DictationStore
    let id: SpeechEndpoint.ID
    @Environment(\.dismiss) private var dismiss
    @State private var login = ChatGPTLogin.saved
    @State private var signingIn = false

    var body: some View {
        if let index = store.endpoints.firstIndex(where: { $0.id == id }) {
            Form {
                Section {
                    LabeledContent(String(localized: "帳號"), value: login.map { $0.email ?? String(localized: "已登入") } ?? String(localized: "未登入"))
                    Toggle(String(localized: "啟用"), isOn: $store.endpoints[index].isEnabled)
                    Button(login == nil ? String(localized: "登入") : String(localized: "重新登入")) { signingIn = true }
                } footer: {
                    Text(String(localized: "登入資料只存在這支手機的鑰匙圈，會自動更新。"))
                }
                Section {
                    Button(String(localized: "登出並刪除端點"), role: .destructive) {
                        store.removeEndpoints([store.endpoints[index]])
                        dismiss()
                    }
                }
            }
            .navigationTitle(store.endpoints[index].displayName)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $signingIn) {
                ChatGPTLoginView { login = ChatGPTLogin.saved }
            }
        } else {
            ContentUnavailableView(String(localized: "這個端點已刪除"), systemImage: "trash")
        }
    }
}
