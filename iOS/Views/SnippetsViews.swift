import SwiftUI

/// 我的資訊: cards the keyboard can type in one tap. In a field that asks
/// for an email, a phone number, a name or an address, the keyboard offers
/// the matching cards by itself.
struct CardsEditor: View {
    /// Writes an address in English; from the app's polish service.
    let englishAddress: (String) async -> String?
    @State private var cards = SharedSnippets.read().cards
    @State private var editing: SharedSnippets.Card?

    var body: some View {
        List {
            if cards.isEmpty {
                Text(String(localized: "加入地址、Email、電話這些常打的資料。在要填這些資料的欄位，鍵盤會直接列出來，按一下打出。"))
                    .foregroundStyle(.secondary)
            }
            ForEach(cards) { card in
                Button { editing = card } label: { CardRow(card: card) }
                    .tint(.primary)
            }
            .onDelete { cards.remove(atOffsets: $0); save() }
            .onMove { cards.move(fromOffsets: $0, toOffset: $1); save() }
        }
        .navigationTitle(String(localized: "我的資訊"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu(String(localized: "新增"), systemImage: "plus") {
                    Button(String(localized: "自己輸入"), systemImage: "square.and.pencil") {
                        editing = SharedSnippets.Card(title: "", text: "")
                    }
                    Button(String(localized: "從聯絡人選取"), systemImage: "person.crop.circle") {
                        ContactImport.shared.present { picked in add(picked) }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditToggle()
            }
        }
        .sheet(item: $editing) { card in
            CardEditor(card: card, englishAddress: englishAddress) { saved in
                if let index = cards.firstIndex(where: { $0.id == saved.id }) {
                    cards[index] = saved
                } else {
                    cards.append(saved)
                }
                save()
            }
        }
    }

    private func add(_ picked: [SharedSnippets.Card]) {
        let existing = Set(cards.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        let new = picked.filter { !existing.contains($0.text) }
        guard !new.isEmpty else { return }
        cards.append(contentsOf: new)
        save()
    }

    private func save() {
        let current = cards
        SharedSnippets.update { $0.cards = current }
    }
}

private struct CardRow: View {
    let card: SharedSnippets.Card

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: card.resolvedKind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(card.title).font(.headline)
                    if card.learned == true {
                        ParrotMark(height: 10)
                            .accessibilityLabel(String(localized: "從聽寫學到的"))
                    }
                }
                Text(card.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let english = card.english, !english.isEmpty {
                    Text(english)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct CardEditor: View {
    @State var card: SharedSnippets.Card
    let englishAddress: (String) async -> String?
    let onSave: (SharedSnippets.Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var translating = false
    @State private var translationFailed = false

    private var kind: SharedSnippets.Card.Kind { card.resolvedKind }
    private var english: Binding<String> {
        Binding(get: { card.english ?? "" }, set: { card.english = $0.isEmpty ? nil : $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "名稱，例如：住家地址"), text: $card.title)
                    TextField(String(localized: "內容"), text: $card.text, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section {
                    Picker(String(localized: "類型"), selection: $card.kind) {
                        Text(String(localized: "自動判斷（\(SharedSnippets.Card.guessKind(title: card.title, text: card.text).name)）"))
                            .tag(SharedSnippets.Card.Kind?.none)
                        ForEach(SharedSnippets.Card.Kind.allCases) { kind in
                            Label(kind.name, systemImage: kind.symbol).tag(Optional(kind))
                        }
                    }
                } footer: {
                    Text(kind.footer)
                }
                if kind == .address || kind == .name {
                    Section {
                        TextField(kind == .address ? String(localized: "英文地址") : String(localized: "英文姓名，例如：Ming Chen"),
                                  text: english, axis: .vertical)
                            .lineLimit(1...4)
                            .autocorrectionDisabled()
                        if kind == .address {
                            Button(action: translate) {
                                HStack {
                                    Label(String(localized: "用 AI 翻成英文"), systemImage: "character.bubble")
                                    if translating { Spacer(); ProgressView() }
                                }
                            }
                            .disabled(translating || card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    } header: {
                        Text(String(localized: "英文版"))
                    } footer: {
                        Text(translationFailed
                             ? String(localized: "翻譯沒有成功。請確認設定裡的服務，或自己輸入。")
                             : String(localized: "在對應的欄位點這張卡時，建議列會問要中文還是英文。"))
                    }
                }
            }
            .navigationTitle(card.title.isEmpty ? String(localized: "新的資訊") : card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "儲存"), systemImage: "checkmark") {
                        onSave(card)
                        dismiss()
                    }
                    .disabled(card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func translate() {
        translating = true
        translationFailed = false
        let address = card.text
        Task {
            let result = await englishAddress(address)
            translating = false
            if let result { card.english = result } else { translationFailed = true }
        }
    }
}

extension SharedSnippets.Card.Kind {
    var name: String {
        switch self {
        case .email: String(localized: "Email")
        case .phone: String(localized: "電話")
        case .address: String(localized: "地址")
        case .name: String(localized: "姓名")
        case .other: String(localized: "其他")
        }
    }

    var footer: String {
        switch self {
        case .email: String(localized: "在 Email 和帳號欄位，建議列會列出這張卡；在其他欄位打出開頭時也會列出。")
        case .phone: String(localized: "在電話欄位，建議列會列出這張卡；點一下，再選國內、國際或只有數字的寫法。")
        case .address: String(localized: "在地址欄位，建議列會列出這張卡：點一下選中文或英文，打出後再選要不要郵遞區號。郵遞區號、縣市欄位只列出那一段。")
        case .name: String(localized: "在姓名欄位，建議列會列出這張卡，點一下選中文或英文；姓、名分開的欄位只列出那一段。")
        case .other: String(localized: "沒有對應的欄位類型，鍵盤不會主動列出。")
        }
    }
}

/// The user's own kaomoji, shown first in the keyboard's kaomoji panel.
struct KaomojiEditor: View {
    @State private var items = SharedSnippets.read().kaomoji
    @State private var draft = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField(String(localized: "貼上或輸入顏文字"), text: $draft)
                        .onSubmit(add)
                    Button(String(localized: "加入"), action: add)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text(String(localized: "加入的顏文字會排在鍵盤顏文字面板的「我的」分類。"))
            }
            Section {
                ForEach(items, id: \.self) { Text($0) }
                    .onDelete { items.remove(atOffsets: $0); save() }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1); save() }
            }
        }
        .navigationTitle(String(localized: "顏文字"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditToggle() }
        }
    }

    private func add() {
        let value = draft.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, !items.contains(value) else { return }
        items.insert(value, at: 0)
        draft = ""
        save()
    }

    private func save() {
        let current = items
        SharedSnippets.update { $0.kaomoji = current }
    }
}

/// Edit mode behind an icon: an item with a title only never moves into the
/// Duo's side rail, so it would be left alone up top.
struct EditToggle: View {
    @Environment(\.editMode) private var editMode

    var body: some View {
        let editing = editMode?.wrappedValue.isEditing == true
        Button(editing ? String(localized: "結束編輯") : String(localized: "編輯"), systemImage: editing ? "pencil.slash" : "pencil") {
            withAnimation { editMode?.wrappedValue = editing ? .inactive : .active }
        }
        .contentTransition(.symbolEffect(.replace))
    }
}
