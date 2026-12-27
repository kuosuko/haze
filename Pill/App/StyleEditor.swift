import SwiftUI

/// Making a way of writing by talking it over with the cloud: say what it
/// should be like, hear it, say what to change. The wording can be edited too.
struct StyleEditor: View {
    let isNew: Bool
    let save: (WritingStyle) -> Void
    let delete: (WritingStyle) -> Void

    @State private var studio: StyleStudio
    /// Written by hand from the start.
    @State private var writesAlone = false
    @FocusState private var wishing: Bool
    @Environment(\.dismiss) private var dismiss

    init(studio: StyleStudio, isNew: Bool, save: @escaping (WritingStyle) -> Void, delete: @escaping (WritingStyle) -> Void) {
        self.isNew = isNew
        self.save = save
        self.delete = delete
        _studio = State(initialValue: studio)
    }

    private var showsDraft: Bool { studio.hasDraft || writesAlone || !studio.canHelp }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                conversation
                if studio.canHelp { wishField.padding(.top, 20) }
                if studio.previous != nil, !studio.isBusy {
                    Button(String(localized: "改回上一版")) { studio.goBack() }.buttonStyle(QuietButton())
                }
                if showsDraft {
                    draft.padding(.top, 28)
                } else {
                    Button(String(localized: "我自己寫")) { writesAlone = true }.buttonStyle(QuietButton()).padding(.top, 4)
                }
                if !isNew {
                    Button(String(localized: "刪除這個語氣"), role: .destructive) {
                        delete(studio.style)
                        dismiss()
                    }
                    .buttonStyle(QuietButton())
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { SettingsSky() }
        .foregroundStyle(CloudSea.ink)
        .tint(CloudSea.ink)
        .animation(.snappy, value: studio.step)
        .animation(.snappy, value: studio.said)
        .animation(.snappy, value: showsDraft)
        .navigationTitle(isNew ? String(localized: "新的語氣") : studio.style.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "儲存")) {
                    save(studio.style.tidied)
                    dismiss()
                }
                .disabled(!studio.style.isComplete || studio.isBusy)
            }
        }
        .onAppear { wishing = isNew && studio.canHelp }
        .onDisappear { studio.stop() }
        .sensoryFeedback(.error, trigger: studio.step) { $1 == .failed }
        .sensoryFeedback(.success, trigger: studio.said) { $1 != nil }
    }

    // MARK: The cloud

    private var conversation: some View {
        HStack(alignment: .center, spacing: 12) {
            CloudBuddy(mood: mood, width: 92)
            Text(line)
                .font(.system(size: 18, weight: studio.said == nil ? .regular : .semibold))
                .lineSpacing(3)
                .contentTransition(.opacity)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .card(padding: 16)
        }
    }

    private var mood: CloudBuddy.Mood {
        if studio.isBusy { return .listening }
        return studio.said != nil || !studio.hasDraft && studio.step == .resting ? .talking : .calm
    }

    private var line: String {
        if !studio.canHelp { return String(localized: "登入 ChatGPT 之後，我可以幫你想，也才能改寫。") }
        return switch studio.step {
        case .wording: String(localized: "我想想怎麼寫…")
        case .trying: String(localized: "我說一句給你聽…")
        case .failed: String(localized: "這次沒有成功，再試一次。")
        case .resting:
            studio.said ?? (studio.hasDraft ? String(localized: "按「試試看」，我說一句給你聽。") : String(localized: "你想要說話像什麼樣子？"))
        }
    }

    private var wishField: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(studio.hasDraft ? String(localized: "哪裡要改？像是「再誇張一點」") : String(localized: "像是「古裝劇裡的皇上」"),
                      text: $studio.wish, axis: .vertical)
                .font(.system(size: 17))
                .lineLimit(1...4)
                .focused($wishing)
                .padding(.vertical, 12)
            Button {
                wishing = false
                studio.grant()
            } label: {
                Group {
                    if studio.step == .wording { ProgressView().tint(.white) } else { Image(systemName: "arrow.up") }
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(CloudSea.ink.opacity(canSend ? 1 : 0.3), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(String(localized: "告訴 Haze"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var canSend: Bool { !studio.isBusy && !studio.wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: The wording

    private var draft: some View {
        VStack(alignment: .leading, spacing: 0) {
            field(String(localized: "名字")) {
                TextField(String(localized: "鍵盤上顯示的名字"), text: $studio.style.name)
                    .font(.system(size: 20, weight: .bold))
            }
            Divider()
            field(String(localized: "寫法")) {
                TextField(String(localized: "要怎麼改你說的話"), text: $studio.style.request, axis: .vertical)
                    .font(.system(size: 16))
                    .lineSpacing(3)
                    .lineLimit(2...10)
            }
            if studio.canHelp {
                Divider()
                field(String(localized: "例句")) {
                    TextField(String(localized: "說一句話當例子"), text: $studio.example, axis: .vertical)
                        .font(.system(size: 16))
                        .lineLimit(1...4)
                }
                Button(studio.said == nil ? String(localized: "試試看") : String(localized: "再說一次"), action: studio.tryOut)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .background(CloudSea.ink.opacity(0.07))
                    .opacity(canTry ? 1 : 0.4)
                    .disabled(!canTry)
            }
        }
        .background(.white.opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .disabled(studio.isBusy)
    }

    private var canTry: Bool { !studio.isBusy && studio.hasDraft && !studio.example.isEmpty }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.haze)
            content()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}
