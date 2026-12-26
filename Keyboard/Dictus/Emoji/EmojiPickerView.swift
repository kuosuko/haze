// DictusKeyboard/Views/EmojiPickerView.swift
import SwiftUI
import UIKit
import AudioToolbox

/// Shared model for category bar items (recents + standard categories).
struct CategoryInfo: Identifiable {
    let id: String
    let name: String
    let icon: String
    let representativeEmoji: String?  // nil for recents (uses SF Symbol clock icon)
}

/// Full emoji picker matching Apple/SuperWhisper style:
/// - Search bar at top (pill shape)
/// - Single continuous horizontal LazyHGrid (4 rows, swipe left/right)
/// - Category bar at bottom as bookmarks into the grid
struct EmojiPickerView: View {
    let onEmojiInsert: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void
    /// Actual available width passed from the parent GeometryReader.
    /// WHY a parameter: In keyboard extensions, UIHostingController may not give
    /// SwiftUI content the full screen width due to safe area or layout margins.
    /// Using the measured parent width guarantees the grid fits without clipping.
    let availableWidth: CGFloat
    /// Actual available height for the picker (excludes the toolbar).
    let availableHeight: CGFloat

    @State private var recentEmojis: [String] = []
    @State private var selectedCategoryID: String = "smileys"
    @State private var isSearchActive: Bool = false
    @State private var searchText: String = ""
    @State private var filteredEmojis: [String] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var scrollTarget: EmojiGrid.ScrollTarget?
    @State private var scrollRequests = 0

    /// What Recents shows before anything has been used, as the system picker does.
    private static let starterRecents = ["👍", "😂", "❤️", "😍", "😊", "🙏", "😭", "🥰", "😘", "🔥", "😁", "👏"]

    private let categories = EmojiStore.categories

    // MARK: - Computed data

    private var sectionInfos: [CategoryInfo] {
        var infos: [CategoryInfo] = []
        let recents = String(localized: "Frequently Used", comment: "Emoji picker section header for recently used emoji.")
        infos.append(CategoryInfo(id: "recents", name: recents, icon: "clock", representativeEmoji: nil))
        for cat in categories {
            infos.append(CategoryInfo(id: cat.id, name: cat.name, icon: cat.icon, representativeEmoji: cat.representativeEmoji))
        }
        return infos
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            if isSearchActive {
                searchMode
            } else {
                normalMode
            }
        }
        .frame(width: availableWidth, height: availableHeight)
        .clipped()
        .onAppear {
            // Read once: Recents doesn't reorder under the finger while the picker is open.
            let saved = RecentEmojis.load()
            recentEmojis = saved.isEmpty ? Self.starterRecents : saved
            selectedCategoryID = "recents"
        }
    }

    // MARK: - Normal mode

    @ViewBuilder
    private var normalMode: some View {
        // Stick: search first, as on the system picker; tapping it opens search.
        Button {
            HapticFeedback.keyTapped()
            isSearchActive = true
        } label: {
            SystemSearchField(text: .constant(""), isActive: false)
                .frame(height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 4)

        // Stick: every category in one strip that scrolls sideways; the tab
        // below follows the category at the left edge.
        EmojiGrid(
            sections: [EmojiGrid.Section(id: "recents", emojis: recentEmojis)]
                + categories.map { EmojiGrid.Section(id: $0.id, emojis: $0.emojis) },
            // Apple's picker shows three rows of large emoji on a wide screen
            // (the unfolded Duo) and four on a phone-width one.
            rows: availableWidth >= 600 ? 3 : 4,
            scrollTarget: scrollTarget,
            onSelect: { emoji in
                HapticFeedback.keyTapped()
                onEmojiInsert(emoji)
                RecentEmojis.add(emoji)
            },
            onVisibleSection: { id in
                if selectedCategoryID != id { selectedCategoryID = id }
            }
        )
        .frame(maxHeight: .infinity)

        EmojiCategoryBar(
            sections: sectionInfos,
            selectedCategoryID: selectedCategoryID,
            onSelectCategory: { id in
                selectedCategoryID = id
                scrollRequests += 1
                scrollTarget = EmojiGrid.ScrollTarget(sectionID: id, request: scrollRequests)
            },
            onDelete: onDelete,
            onDismiss: onDismiss
        )
    }

    // MARK: - Search mode

    /// Stick: laid out like the system's emoji search. The field, one row
    /// of results (recents until something is typed), then a keyboard that
    /// looks like the letter keys.
    @ViewBuilder
    private var searchMode: some View {
        searchInputBar
            .padding(.horizontal, 8)
            .padding(.top, 6)

        let results = searchModeEmojis
        Group {
            if results.isEmpty {
                Text(String(localized: "No Emoji Found"))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, emoji in
                            Button {
                                HapticFeedback.keyTapped()
                                onEmojiInsert(emoji)
                                RecentEmojis.add(emoji)
                            } label: {
                                RenderedEmoji(emoji: emoji)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
        }
        .frame(height: 48)

        EquatableView(content: MiniSearchKeyboard(
            onCharacter: { searchText.append($0) },
            onDelete: { if !searchText.isEmpty { searchText.removeLast() } },
            onSpace: { searchText.append(" ") },
            onClose: { searchText = ""; isSearchActive = false }
        ))
        .frame(maxHeight: .infinity)
        .onChange(of: searchText) { _, newValue in
            searchTask?.cancel()
            if newValue.isEmpty {
                filteredEmojis = []
                return
            }
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                let results = performSearch(query: newValue)
                guard !Task.isCancelled else { return }
                filteredEmojis = results
            }
        }
    }

    /// The field from the emoji page, now editing.
    private var searchInputBar: some View {
        SystemSearchField(text: $searchText, isActive: true)
            .frame(height: 36)
            .onAppear { AppleEmojiSearch.warmUp() }
    }

    /// Emojis to show in search mode row.
    /// When nothing typed: recents (or first emojis from catalog if no recents).
    /// When searching: debounced filtered results.
    private var searchModeEmojis: [String] {
        if searchText.isEmpty {
            return recentEmojis
        }
        return filteredEmojis
    }

    // MARK: - Search logic (debounced, pre-computed names)

    /// Stick: English only. Apple's search first (it knows meanings), with
    /// the half-typed last word completed so results come before it's done
    /// ("hap" → happy), then emoji whose Unicode names contain the text.
    private func performSearch(query: String) -> [String] {
        let query = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        var found = AppleEmojiSearch.emojis(for: query)
        if let last = query.split(separator: " ").last, last.count >= 2, query.last != " " {
            let head = query.dropLast(last.count)
            for word in Self.completions(of: String(last)).prefix(3) where word != last {
                found += AppleEmojiSearch.emojis(for: head + word)
            }
        }
        found += searchUnicodeName(query: query)
        var seen = Set<String>()
        return Array(found.filter { seen.insert($0).inserted }.prefix(maxSearchResults))
    }

    private static let checker = UITextChecker()

    /// Words starting with `prefix`, likeliest first.
    private static func completions(of prefix: String) -> [String] {
        let range = NSRange(location: 0, length: (prefix as NSString).length)
        return checker.completions(forPartialWordRange: range, in: prefix, language: "en_US") ?? []
    }

    private let maxSearchResults = 60

    private func searchUnicodeName(query: String) -> [String] {
        var results: [String] = []
        for entry in EmojiStore.allEmojiNames where entry.name.contains(query) {
            results.append(entry.emoji)
            if results.count >= maxSearchResults { return results }
        }
        return results
    }
}

// MARK: - Supporting types

private struct EmojiGridItem: Identifiable {
    let id: String
    let emoji: String
    let categoryID: String
}

/// A drawn emoji, through `EmojiRenderer` for the reason given there.
private struct RenderedEmoji: View {
    let emoji: String

    var body: some View {
        if let image = EmojiRenderer.shared.image(for: emoji) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(2)
        } else {
            Text(emoji).font(.system(size: 30))
        }
    }
}

/// Letters for typing a search, drawn like Stick's letter keys: translucent
/// keys, the system's spacing, and a bottom row of emoji · space · delete.
private struct MiniSearchKeyboard: View, Equatable {
    let onCharacter: (String) -> Void
    let onDelete: () -> Void
    let onSpace: () -> Void
    /// Back to the emoji page.
    let onClose: () -> Void

    static func == (lhs: MiniSearchKeyboard, rhs: MiniSearchKeyboard) -> Bool { true }

    private static let rows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private let gap: CGFloat = 6
    private let rowGap: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let unit = (geometry.size.width - 6 - gap * 9) / 10
            let keyHeight = max((geometry.size.height - rowGap * 4) / 4, 30)
            VStack(spacing: rowGap) {
                HStack(spacing: gap) {
                    ForEach(Self.rows[0], id: \.self) { letter in
                        SearchKey(height: keyHeight, action: { onCharacter(letter) }) { Text(letter) }
                            .frame(width: unit)
                    }
                }
                HStack(spacing: gap) {
                    ForEach(Self.rows[1], id: \.self) { letter in
                        SearchKey(height: keyHeight, action: { onCharacter(letter) }) { Text(letter) }
                            .frame(width: unit)
                    }
                }
                HStack(spacing: gap) {
                    Color.clear.frame(width: unit * 1.5 - gap / 2, height: keyHeight)
                    ForEach(Self.rows[2], id: \.self) { letter in
                        SearchKey(height: keyHeight, action: { onCharacter(letter) }) { Text(letter) }
                            .frame(width: unit)
                    }
                    SearchKey(height: keyHeight, special: true, action: onDelete) {
                        Image(systemName: "delete.backward")
                    }
                    .frame(width: unit * 1.5 - gap / 2)
                }
                HStack(spacing: gap) {
                    SearchKey(height: keyHeight, special: true, action: onClose) {
                        Image(systemName: "face.smiling")
                    }
                    .frame(width: unit * 2.5)
                    SearchKey(height: keyHeight, action: onSpace) {
                        Text(String(localized: "space")).font(.system(size: 17))
                    }
                }
            }
            .padding(.horizontal, 3)
            .padding(.top, rowGap / 2)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
    }
}

private struct SearchKey<Label: View>: View {
    let height: CGFloat
    var special = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            HapticFeedback.keyTapped()
            action()
        } label: {
            label()
                .font(.system(size: 22))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(SearchKeyStyle())
    }

    /// The letter keys' translucent white (Theme), lighter for special keys.
    private var fill: Color {
        let alpha: Double = colorScheme == .dark ? (special ? 0.09 : 0.16) : (special ? 0.3 : 0.55)
        return Color.white.opacity(alpha)
    }
}

private struct SearchKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

// MARK: - Apple's emoji search

/// The system keyboard's emoji search, from Apple's private CoreEmoji
/// framework: it knows what emoji mean, so "tired" finds 😴🥱 and "love"
/// finds 🥰, where matching Unicode names finds only emoji named so. Looked
/// up at run time; without the framework or its symbols, search falls back
/// to names. Private API: fine for a keyboard installed from Xcode, likely
/// refused by App Review. Whole words only ("hap" finds nothing).
@MainActor
enum AppleEmojiSearch {
    private typealias CreateLocaleData = @convention(c) (CFString) -> UnsafeMutableRawPointer?
    private typealias TokensForString = @convention(c) (
        UnsafeMutableRawPointer, CFString, CFRange, Int, UnsafeMutableRawPointer?) -> Unmanaged<CFArray>?
    private typealias TokenString = @convention(c) (UnsafeRawPointer) -> Unmanaged<CFString>?

    private struct Engine {
        let tokens: TokensForString
        let string: TokenString
        let english: UnsafeMutableRawPointer
    }

    /// Search types, read off CoreEmoji: 1 is the short list the predictive
    /// bar offers; 0 adds looser matches (🙆 for "happy").
    private static let searchTypes = [1, 0]

    private static let engine: Engine? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/CoreEmoji.framework/CoreEmoji", RTLD_NOW),
              let create = dlsym(handle, "CEMCreateEmojiLocaleData"),
              let tokens = dlsym(handle, "CEMEmojiLocaleDataCreateEmojiTokensForString"),
              let string = dlsym(handle, "CEMEmojiTokenGetString"),
              let english = unsafeBitCast(create, to: CreateLocaleData.self)("en" as CFString)
        else { return nil }
        return Engine(tokens: unsafeBitCast(tokens, to: TokensForString.self),
                      string: unsafeBitCast(string, to: TokenString.self),
                      english: english)
    }()

    /// Loads the search data ahead of the first query.
    static func warmUp() { _ = engine }

    /// Emoji for `query`, closest first.
    static func emojis(for query: String) -> [String] {
        guard let engine, !query.isEmpty else { return [] }
        let text = query as CFString
        let range = CFRange(location: 0, length: CFStringGetLength(text))
        var found: [String] = []
        for type in searchTypes {
            guard let array = engine.tokens(engine.english, text, range, type, nil)?.takeRetainedValue() else { continue }
            for index in 0..<CFArrayGetCount(array) {
                guard let token = CFArrayGetValueAtIndex(array, index),
                      let emoji = engine.string(token)?.takeUnretainedValue() as String?,
                      !found.contains(emoji) else { continue }
                found.append(emoji)
            }
        }
        return found
    }
}

// MARK: - Search field

/// The system's search field (`UISearchTextField`), not a drawn copy: its
/// shape, colours, placeholder, clear button and blinking caret are the
/// ones the system emoji keyboard shows. Text comes from `MiniSearchKeyboard`;
/// the field is first responder only so it shows its caret, and gets an
/// empty input view so nothing else tries to type into it.
private struct SystemSearchField: UIViewRepresentable {
    @Binding var text: String
    /// Editing: caret and clear button. Otherwise a still picture of the field.
    let isActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UISearchTextField {
        let field = UISearchTextField()
        field.placeholder = String(localized: "Search Emoji")
        field.inputView = UIView()
        field.inputAssistantItem.leadingBarButtonGroups = []
        field.inputAssistantItem.trailingBarButtonGroups = []
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.delegate = context.coordinator
        field.isUserInteractionEnabled = isActive
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if isActive {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
        return field
    }

    func updateUIView(_ field: UISearchTextField, context: Context) {
        context.coordinator.text = $text
        if field.text != text { field.text = text }
    }

    static func dismantleUIView(_ field: UISearchTextField, coordinator: Coordinator) {
        field.resignFirstResponder()
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            text.wrappedValue = ""
            return true
        }

        /// Typing comes from the search keys, never from the field itself.
        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool { false }
    }
}
