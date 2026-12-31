import SwiftUI

/// Setting up a server of one's own: where it is, its key, its model, and a
/// way to find out whether it answers before relying on it.
struct EndpointEditor: View {
    let saved: SpeechEndpoint?
    /// nil takes it away.
    let save: (SpeechEndpoint?) -> Void

    private enum Check: Equatable {
        case none, running, passed
        case failed(String)
    }

    private enum Field { case address, key, model }

    @State private var address: String
    @State private var key: String
    @State private var model: String
    @State private var check = Check.none
    @State private var checking: Task<Void, Never>?
    @State private var problem: String?
    /// Once dropped, typing the same key again is the user's own choice.
    @State private var keyWasDropped = false
    @State private var confirmingRemoval = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    init(saved: SpeechEndpoint?, save: @escaping (SpeechEndpoint?) -> Void) {
        self.saved = saved
        self.save = save
        _address = State(initialValue: saved?.baseURL ?? "")
        _key = State(initialValue: saved?.apiKey ?? "")
        _model = State(initialValue: saved?.model ?? "")
    }

    var body: some View {
        List {
            Section {
                row(String(localized: "網址")) {
                    TextField(text: $address, prompt: Text(verbatim: "https://api.example.com/v1")) { Text(String(localized: "網址")) }
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .focused($focus, equals: .address)
                        .submitLabel(.next)
                        .onSubmit { focus = .key }
                }
                row(String(localized: "API key")) {
                    SecureField(text: $key, prompt: Text(String(localized: "不需要就留空"))) { Text(String(localized: "API key")) }
                        .focused($focus, equals: .key)
                        .submitLabel(.next)
                        .onSubmit { focus = .model }
                }
                row(String(localized: "模型")) {
                    TextField(text: $model, prompt: Text(verbatim: SpeechEndpoint.usualModel)) { Text(String(localized: "模型")) }
                        .focused($focus, equals: .model)
                        .submitLabel(.done)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let problem {
                        Text(problem).foregroundStyle(.red)
                    } else if keyWasDropped, key.isEmpty {
                        Text(String(localized: "網址換了，API key 已清空，需要的話請重新填寫")).foregroundStyle(.red)
                    }
                    Text(String(localized: "錄音直接從手機傳到這個網址，文字照它傳回的內容輸入，不轉成繁體。"))
                        .foregroundStyle(Color.haze)
                }
                .font(.system(size: 14))
            }
            Section {
                Button(action: test) {
                    HStack {
                        Text(String(localized: "測試連線")).fontWeight(.semibold)
                        Spacer(minLength: 12)
                        switch check {
                        case .running: ProgressView()
                        case .passed:
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).accessibilityHidden(true)
                                Text(String(localized: "可以使用"))
                            }
                            .foregroundStyle(Color.haze)
                        case .none, .failed: EmptyView()
                        }
                    }
                    .contentShape(Rectangle())
                }
                .disabled(isBlank || check == .running)
                .listRowBackground(Color.white.opacity(0.62))
            } footer: {
                if case .failed(let message) = check {
                    Text(message).font(.system(size: 14)).foregroundStyle(.red)
                }
            }
            if saved != nil {
                Section {
                    Button(String(localized: "移除這個端點"), role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog(String(localized: "網址和 API key 會從手機刪除。"), isPresented: $confirmingRemoval,
                                            titleVisibility: .visible) {
                            Button(String(localized: "移除這個端點"), role: .destructive) {
                                save(nil)
                                dismiss()
                            }
                        }
                        .listRowBackground(Color.white.opacity(0.62))
                }
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background { SettingsSky() }
        .foregroundStyle(CloudSea.ink)
        .tint(CloudSea.ink)
        .animation(.snappy, value: check)
        .navigationTitle(String(localized: "自訂端點"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "儲存"), action: keep).disabled(isBlank)
            }
        }
        .onAppear { if saved == nil { focus = .address } }
        .onDisappear { checking?.cancel() }
        .onChange(of: [address, key, model]) { forgetCheck() }
        .sensoryFeedback(.success, trigger: check) { $1 == .passed }
        .sensoryFeedback(.error, trigger: check) { if case .failed = $1 { true } else { false } }
    }

    private var isBlank: Bool { address.trimmed.isEmpty }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.haze)
                .accessibilityHidden(true)
            content().font(.system(size: 17))
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.white.opacity(0.62))
    }

    /// What it found was about other settings than these.
    private func forgetCheck() {
        checking?.cancel()
        check = .none
        problem = nil
    }

    /// A key kept for one server never goes to another.
    private func dropsKeyOfOldServer(for endpoint: SpeechEndpoint) -> Bool {
        guard let saved, !saved.apiKey.isEmpty, key.trimmed == saved.apiKey, !keyWasDropped,
              !EndpointAddress.isSameServer(saved.baseURL, endpoint.baseURL) else { return false }
        key = ""
        keyWasDropped = true
        focus = .key
        return true
    }

    private func draft() throws -> SpeechEndpoint {
        let url = try EndpointAddress.parse(address)
        var endpoint = saved ?? .custom()
        endpoint.baseURL = url.absoluteString
        endpoint.model = model.trimmed
        return endpoint
    }

    private func test() {
        focus = nil
        problem = nil
        do {
            let endpoint = try draft().namingItsModel
            guard !dropsKeyOfOldServer(for: endpoint) else { return }
            let key = key.trimmed
            check = .running
            checking = Task {
                let result: Check
                do {
                    try await SpeechRoute.check(endpoint, apiKey: key)
                    result = .passed
                } catch {
                    result = .failed(error.localizedDescription)
                }
                if !Task.isCancelled { check = result }
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func keep() {
        do {
            var endpoint = try draft()
            guard !dropsKeyOfOldServer(for: endpoint) else { return }
            // Setting it up is asking for it; its switch is on the page before.
            if saved == nil { endpoint.isEnabled = true }
            guard Keychain.write(key.trimmed, for: endpoint.keychainAccount) else {
                problem = String(localized: "API key 無法存進鑰匙圈，請再試一次")
                return
            }
            save(endpoint)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
