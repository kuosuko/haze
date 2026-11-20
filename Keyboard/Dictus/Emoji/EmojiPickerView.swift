// DictusKeyboard/Views/EmojiPickerView.swift
import SwiftUI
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
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text(String(localized: "Search Emoji"))
                Spacer(minLength: 0)
            }
            .font(.system(size: 16))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            .contentShape(Capsule())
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
            rows: 4,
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

    /// The same capsule as the field on the emoji page, now with what was typed.
    private var searchInputBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            if searchText.isEmpty {
                caret
                Text(String(localized: "Search Emoji"))
                    .foregroundStyle(.secondary)
            } else {
                Text(searchText)
                    .foregroundStyle(.primary)
                caret
            }
            Spacer(minLength: 0)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 16))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private var caret: some View {
        Rectangle()
            .fill(Color.primary)
            .frame(width: 2, height: 19)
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

    /// Stick: English only, matched against Unicode emoji names.
    private func performSearch(query: String) -> [String] {
        searchUnicodeName(query: query.lowercased())
    }

    private let maxSearchResults = 30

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
