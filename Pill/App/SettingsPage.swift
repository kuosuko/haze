import SwiftUI

/// The ways of writing the keyboard offers, the model that does it, who turns
/// speech into text, and the ChatGPT account.
struct SettingsPage: View {
    let setup: PillSetup
    /// Goes through the welcome again; test builds only.
    var rehearse: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var styles = WritingStyle.saved
    @State private var path = NavigationPath()
    @State private var confirmingSignOut = false
    @State private var models = CodexModels.offered
    @State private var model = CodexModels.chosen

    private var ideas: [WritingStyle] {
        WritingStyle.ideas.filter { idea in !styles.contains { $0.id == idea.id } }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                stylesSection
                if !ideas.isEmpty { ideasSection }
                if setup.login != nil, !models.isEmpty { modelSection }
                endpointSection
                accountSection
            }
            .scrollContentBackground(.hidden)
            .background { SettingsSky() }
            .navigationTitle(String(localized: "設定"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "完成")) { dismiss() }
                }
            }
            .navigationDestination(for: WritingStyle.self) { style in
                // Nobody is waiting to type here, so Luna gets more time.
                StyleEditor(studio: StyleStudio(style: style, rewriters: Rewriting.rewriters(signedIn: setup.login != nil, timeout: 20)),
                            isNew: !styles.contains { $0.id == style.id }, save: save, delete: delete)
            }
            .navigationDestination(for: EndpointPage.self) { _ in
                EndpointEditor(saved: setup.endpoint) { setup.endpoint = $0 }
            }
        }
        .foregroundStyle(CloudSea.ink)
        .tint(CloudSea.ink)
        .onChange(of: styles) { WritingStyle.save($1) }
        .onChange(of: model) { CodexModels.chosen = $1 }
        .task {
            guard setup.login != nil else { return }
            await CodexModels.refresh(ifOlderThan: 3600)
            models = CodexModels.offered
            model = CodexModels.chosen
        }
    }

    private var stylesSection: some View {
        Section {
            ForEach(styles) { style in
                NavigationLink(value: style) { StyleRow(style: style) }
            }
            .onMove { styles.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { styles.remove(atOffsets: $0) }
            Button { path.append(WritingStyle.new()) } label: {
                Label(String(localized: "跟 Haze 說一個新的"), systemImage: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
        } header: {
            SettingsHeader(String(localized: "語氣"))
        } footer: {
            Text(String(localized: "在鍵盤上按「語氣」選一個，說的話就會照著改。\n按住可以拖曳排序，向左滑可以刪除。"))
                .font(.system(size: 14))
                .foregroundStyle(Color.haze)
        }
        .listRowBackground(Color.white.opacity(0.62))
    }

    private var ideasSection: some View {
        Section {
            ForEach(ideas) { idea in
                Button { withAnimation(.snappy) { styles.append(idea) } } label: {
                    HStack(spacing: 12) {
                        StyleRow(style: idea)
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill").font(.system(size: 22))
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityHint(String(localized: "加進鍵盤"))
            }
        } header: {
            SettingsHeader(String(localized: "也可以加這些"))
        }
        .listRowBackground(Color.white.opacity(0.45))
        .sensoryFeedback(.selection, trigger: styles.count)
    }

    private var modelSection: some View {
        Section {
            Picker(String(localized: "模型"), selection: $model) {
                Text(String(localized: "自動")).tag(String?.none)
                Divider()
                ForEach(models) { Text($0.name).tag(String?.some($0.slug)) }
            }
            .fontWeight(.semibold)
        } footer: {
            Text(String(localized: "整理、翻譯和換語氣用的模型。「自動」會挑最省額度的\(CodexModels.smallest(of: models)?.name ?? "")，OpenAI 換掉它時，自己改用新的。"))
                .font(.system(size: 14))
                .foregroundStyle(Color.haze)
        }
        .listRowBackground(Color.white.opacity(0.62))
    }

    private struct EndpointPage: Hashable {}

    private var endpointSection: some View {
        Section {
            NavigationLink(value: EndpointPage()) {
                if let endpoint = setup.endpoint {
                    Text(endpoint.displayName).lineLimit(1).truncationMode(.middle)
                } else {
                    Text(String(localized: "加入自訂端點"))
                }
            }
            .fontWeight(.semibold)
            if setup.endpoint != nil {
                Toggle(String(localized: "用它轉成文字"), isOn: usesEndpoint).tint(CloudSea.ink)
            }
        } header: {
            SettingsHeader(String(localized: "語音轉文字"))
        } footer: {
            Text(String(localized: "可以改用自己的伺服器，或任何與 OpenAI 相容的語音轉文字服務。"))
                .font(.system(size: 14))
                .foregroundStyle(Color.haze)
        }
        .listRowBackground(Color.white.opacity(0.62))
    }

    private var usesEndpoint: Binding<Bool> {
        Binding { setup.endpoint?.isEnabled == true } set: { setup.endpoint?.isEnabled = $0 }
    }

    private var accountSection: some View {
        Section {
            if let login = setup.login {
                HStack(spacing: 12) {
                    mark
                    Text(login.email ?? String(localized: "已登入 ChatGPT")).lineLimit(1).truncationMode(.middle)
                }
                Button(String(localized: "登出"), role: .destructive) { confirmingSignOut = true }
                    .confirmationDialog(signOutNote, isPresented: $confirmingSignOut, titleVisibility: .visible) {
                        Button(String(localized: "登出"), role: .destructive) { Task { await setup.signOut() } }
                    }
            } else {
                Button {
                    dismiss()
                    setup.connect()
                } label: {
                    HStack(spacing: 12) {
                        mark
                        Text(String(localized: "以 ChatGPT 登入"))
                    }
                }
            }
            if let rehearse {
                Button(String(localized: "重看介紹（測試）")) {
                    dismiss()
                    rehearse()
                }
            }
        } header: {
            SettingsHeader(String(localized: "帳號"))
        }
        .listRowBackground(Color.white.opacity(0.62))
    }

    private var signOutNote: String {
        setup.usesEndpoint ? String(localized: "登出後，語音仍由自訂端點轉成文字。") : String(localized: "登出後，改用 Apple 聽寫。")
    }

    private var mark: some View {
        Image(.chatGPTMark).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
    }

    private func save(_ style: WritingStyle) {
        if let index = styles.firstIndex(where: { $0.id == style.id }) { styles[index] = style } else { styles.append(style) }
    }

    private func delete(_ style: WritingStyle) { styles.removeAll { $0.id == style.id } }
}

private struct StyleRow: View {
    let style: WritingStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(style.name).font(.system(size: 17, weight: .semibold))
            Text(style.request)
                .font(.system(size: 14))
                .foregroundStyle(Color.haze)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 3)
    }
}

struct SettingsHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(CloudSea.ink)
            .textCase(nil)
    }
}

/// The same sky, with the clouds kept low: this is a page to read.
struct SettingsSky: View {
    var body: some View {
        GeometryReader { _ in
            CloudSea.sky
            CloudSea(motion: .drifting, dot: 4) { 0.12 }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
