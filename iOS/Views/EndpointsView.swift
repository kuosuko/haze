import SwiftUI

/// The places speech goes, in the order they are tried. Drag to reorder.
struct EndpointsView: View {
    @Bindable var store: DictationStore
    /// A new endpoint being filled in, in a sheet.
    @State private var adding: SpeechEndpoint?
    @State private var signingIn = false

    var body: some View {
        List {
            Section {
                ForEach(Array(store.endpoints.enumerated()), id: \.element.id) { index, endpoint in
                    NavigationLink {
                        if endpoint.isChatGPT {
                            ChatGPTEndpointView(store: store, id: endpoint.id)
                        } else {
                            EndpointEditor(store: store, id: endpoint.id)
                        }
                    } label: {
                        EndpointRow(endpoint: endpoint, position: index + 1,
                                    isPinned: store.pinnedEndpointID == endpoint.id)
                    }
                }
                .onMove { store.endpoints.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    store.removeEndpoints(offsets.map { store.endpoints[$0] })
                }
                Button(String(localized: "新增端點"), systemImage: "plus", action: add)
                if !store.endpoints.contains(where: \.isChatGPT) {
                    Button(String(localized: "登入 ChatGPT"), systemImage: "person.crop.circle.badge.plus") { signingIn = true }
                }
            } footer: {
                Text(String(localized: "由上往下依序嘗試；連不上或出錯時換下一個。按住一列拖曳，調整順序。"))
            }

            Section {
                Picker(String(localized: "使用"), selection: $store.pinnedEndpointID) {
                    Text(String(localized: "自動，依上面的順序")).tag(UUID?.none)
                    ForEach(store.endpoints.filter(\.isUsable)) { endpoint in
                        Text(endpoint.displayName).tag(Optional(endpoint.id))
                    }
                }
            } footer: {
                Text(String(localized: "指定一個端點時只用它，失敗不換下一個。鍵盤的整理選單裡隨時可換。"))
            }
        }
        .navigationTitle(String(localized: "轉寫端點"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $signingIn) {
            ChatGPTLoginView { store.addChatGPTEndpoint() }
        }
        .sheet(item: $adding, onDismiss: dropUnfinished) { endpoint in
            NavigationStack {
                EndpointEditor(store: store, id: endpoint.id)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "完成"), systemImage: "checkmark") { adding = nil }
                        }
                    }
            }
        }
    }

    private func add() {
        let endpoint = SpeechEndpoint(name: "", baseURL: "", model: "")
        store.endpoints.append(endpoint)
        adding = endpoint
    }

    /// A new endpoint closed without an address goes.
    private func dropUnfinished() {
        guard let last = store.endpoints.last, last.baseURL.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.forgetKeyIfUnused(last)
        store.endpoints.removeLast()
    }
}

private struct EndpointRow: View {
    let endpoint: SpeechEndpoint
    let position: Int
    let isPinned: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text("\(position)")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(endpoint.displayName.isEmpty ? String(localized: "未命名") : endpoint.displayName)
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(String(localized: "目前指定"))
                    }
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .opacity(endpoint.isUsable ? 1 : 0.45)
    }

    private var detail: String {
        if endpoint.url == nil { return String(localized: "還沒有網址") }
        if !endpoint.isEnabled { return String(localized: "已停用") }
        if endpoint.isChatGPT { return String(localized: "以 Codex 登入") }
        return endpoint.model.isEmpty ? (endpoint.url?.host() ?? "") : endpoint.model
    }
}

/// One endpoint: where it is, its key and model, and a way to check it answers.
private struct EndpointEditor: View {
    @Bindable var store: DictationStore
    let id: SpeechEndpoint.ID
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var models: [String] = []
    @State private var check: Check = .idle

    enum Check: Equatable {
        case idle
        case running
        case passed(seconds: Double, models: Int)
        case failed(String)
    }

    private var index: Int? { store.endpoints.firstIndex { $0.id == id } }

    var body: some View {
        if let index {
            form(for: $store.endpoints[index])
        } else {
            ContentUnavailableView(String(localized: "這個端點已刪除"), systemImage: "trash")
        }
    }

    private func form(for endpoint: Binding<SpeechEndpoint>) -> some View {
        Form {
            Section {
                LabeledContent(String(localized: "名稱")) {
                    TextField(String(localized: "名稱"), text: endpoint.name,
                              prompt: Text(endpoint.wrappedValue.url?.host() ?? String(localized: "例如 家裡的 Mac")))
                        .multilineTextAlignment(.trailing)
                }
                TextField(String(localized: "網址"), text: endpoint.baseURL, prompt: Text(verbatim: "https://example.com/v1"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await test(endpoint.wrappedValue) } }
                SecureField("API key", text: $key, prompt: Text(String(localized: "不需要就留空")))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: key) { _, value in
                        Keychain.write(value.trimmingCharacters(in: .whitespacesAndNewlines),
                                       for: endpoint.wrappedValue.keychainAccount)
                    }
                Toggle(String(localized: "啟用"), isOn: endpoint.isEnabled)
            } footer: {
                Text(keyFooter(endpoint.wrappedValue))
            }

            Section {
                if models.isEmpty {
                    LabeledContent(String(localized: "模型")) {
                        TextField(String(localized: "模型"), text: endpoint.model, prompt: Text(String(localized: "模型名稱")))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } else {
                    Picker(String(localized: "模型"), selection: endpoint.model) {
                        ForEach(Self.choices(models, current: endpoint.wrappedValue.model), id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.navigationLink)
                }
            } footer: {
                Text(String(localized: "測試連線成功後，可從伺服器列出的模型裡選。"))
            }

            Section {
                Button {
                    Task { await test(endpoint.wrappedValue) }
                } label: {
                    HStack {
                        Text(String(localized: "測試連線"))
                        Spacer()
                        checkLabel
                    }
                }
                .disabled(endpoint.wrappedValue.url == nil || check == .running)
            }

            Section {
                Button(String(localized: "刪除端點"), role: .destructive) {
                    store.removeEndpoints([endpoint.wrappedValue])
                    dismiss()
                }
            }
        }
        .navigationTitle(endpoint.wrappedValue.displayName.isEmpty ? String(localized: "新端點") : endpoint.wrappedValue.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { key = endpoint.wrappedValue.apiKey }
        .task(id: endpoint.wrappedValue.url) {
            // Quietly list the models once the address parses.
            guard endpoint.wrappedValue.url != nil else { return }
            await test(endpoint.wrappedValue, quiet: true)
        }
    }

    @ViewBuilder
    private var checkLabel: some View {
        switch check {
        case .idle:
            EmptyView()
        case .running:
            ProgressView()
        case .passed(let seconds, let count):
            Label(String(localized: "\(String(format: "%.2f", seconds)) 秒・\(count) 個模型"), systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "xmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    /// Asks the server for its models: proves the address and key, and fills the picker.
    private func test(_ endpoint: SpeechEndpoint, quiet: Bool = false) async {
        guard let url = endpoint.url else { return }
        if !quiet { check = .running }
        let start = Date.now
        do {
            let listed = try await SpeechRoute.speechModels(at: url, apiKey: key.trimmingCharacters(in: .whitespacesAndNewlines))
            let seconds = Date.now.timeIntervalSince(start)
            models = listed
            if !quiet { check = .passed(seconds: seconds, models: listed.count) }
            // A new endpoint takes the first model on offer.
            if endpoint.model.isEmpty, let first = listed.first, let index { store.endpoints[index].model = first }
        } catch {
            if !quiet { check = .failed(error.localizedDescription) }
        }
    }

    private func keyFooter(_ endpoint: SpeechEndpoint) -> String {
        var sharing = store.endpoints
            .filter { $0.id != endpoint.id && $0.keychainAccount == endpoint.keychainAccount }
            .map { "「\($0.displayName)」" }
        if endpoint.keychainAccount == store.provider.keychainAccount { sharing.append(String(localized: "整理服務")) }
        if !sharing.isEmpty {
            return String(localized: "這把 key 與\(sharing.joined(separator: "、"))共用，改一處其他跟著改。網址結尾到 /v1。")
        }
        return String(localized: "相容 OpenAI 轉寫 API 的伺服器都能用，網址結尾到 /v1。Key 只存在這支手機的鑰匙圈。")
    }

    /// The server's list, plus the saved model when the list lacks it.
    private static func choices(_ models: [String], current: String) -> [String] {
        current.isEmpty || models.contains(current) ? models : [current] + models
    }
}
