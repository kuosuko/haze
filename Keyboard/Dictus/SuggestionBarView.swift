// DictusKeyboard/Views/SuggestionBarView.swift
// Displays up to 3 word/accent suggestions in a horizontal row within the toolbar.
import SwiftUI

/// A 3-slot suggestion bar that appears in the toolbar while the user is typing.
///
/// WHY a separate view:
/// The suggestion bar has its own layout logic (equal-width slots, dividers,
/// bold center slot) that would clutter ToolbarView. Extracting it keeps
/// both views focused on a single responsibility.
///
/// WHY .frame(maxWidth: .infinity) per slot:
/// This ensures all slots take equal width regardless of text length,
/// matching Apple's native keyboard suggestion bar layout.
///
/// Visual states per mode:
/// - completions: bold best completion in slot 1, others regular.
/// - corrections: quoted original in slot 0, bold correction in slot 1.
/// - predictions: all slots equal weight.
/// - undoAvailable: slot 0 is the "undo chip", a tinted "teh → the" (#224):
///   autocorrect fires no haptic, so the chip is the correction feedback.
///   It says both "we corrected this" and "tap here to revert".
struct SuggestionBarView: View {
    let suggestions: [String]
    let mode: SuggestionMode
    /// The correction the undo chip takes back, for its "teh → the" label.
    var undo: AutocorrectState?
    let onTap: (Int) -> Void

    var body: some View {
        if suggestions.isEmpty {
            EmptyView()
        } else {
            HStack(spacing: 0) {
                ForEach(Array(suggestions.enumerated()), id: \.offset) { index, suggestion in
                    if index > 0 {
                        // Thin vertical divider between slots (Apple keyboard style)
                        Rectangle()
                            .fill(Color(.systemGray3))
                            .frame(width: 0.5)
                            .padding(.vertical, 8)
                    }

                    let isChip = mode == .undoAvailable && index == 0
                    Button {
                        onTap(index)
                    } label: {
                        slotLabel(suggestion, at: index)
                            .frame(maxWidth: isChip ? nil : .infinity)
                            .frame(height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // The chip is as wide as "teh → the" needs; the other slots share the rest.
                    .layoutPriority(isChip ? 1 : 0)
                }
            }
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.15), value: suggestions)
        }
    }

    // MARK: - Slot rendering

    /// Renders one suggestion slot. The undo chip (slot 0 in undo mode) gets
    /// dedicated styling; all other slots are plain text.
    @ViewBuilder
    private func slotLabel(_ suggestion: String, at index: Int) -> some View {
        if mode == .undoAvailable && index == 0 {
            undoChip(word: suggestion)
        } else {
            // In correction mode:
            //   index 0 = original word in quotes (tapping keeps it as-is)
            //   index 1 = bold correction (auto-applied on space)
            //   index 2 = alternative correction
            // In completion mode:
            //   index 1 = bold (best completion)
            //   others = regular weight
            // In prediction mode:
            //   All equal weight -- no "auto-applied" word, all are suggestions
            // This matches standard iOS keyboard suggestion bar behavior.
            Text(displayText(suggestion, at: index))
                .font(.system(size: 15))
                .fontWeight(fontWeight(at: index))
                .foregroundColor(Color(.label))
        }
    }

    /// The undo chip: what was typed, an arrow, and what it became.
    ///
    /// WHY both words (Stick): the chip used to show only the word a tap brings
    /// back, so a correction left no trace of what it changed, and the user could
    /// not tell a correction had happened at all. "teh → the" says that it
    /// happened and what a tap undoes. Static: no pulse, no entry flash.
    private func undoChip(word: String) -> some View {
        HStack(spacing: 4) {
            Text(word)
                .foregroundColor(Color(.secondaryLabel))
            if let corrected = undo?.correctedWord, undo?.originalWord == word {
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(.secondaryLabel))
                Text(corrected)
                    .foregroundColor(Color(.label))
            }
        }
        .font(.system(size: 15, weight: .medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.label).opacity(0.08))
                .padding(.vertical, 3)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "改回 \(word)"))
    }

    /// In correction mode, the original word (index 0) is shown in quotes
    /// to indicate it's the "as-typed" option. Matches iOS native behavior
    /// where the unquoted bold center word is the one that gets auto-applied.
    private func fontWeight(at index: Int) -> Font.Weight {
        switch mode {
        case .predictions:
            return .regular
        case .swipeAlternatives:
            return index == 0 ? .semibold : .regular
        case .undoAvailable:
            return index == 0 ? .semibold : .regular
        default:
            return index == 1 ? .semibold : .regular
        }
    }

    private func displayText(_ suggestion: String, at index: Int) -> String {
        if mode == .corrections && index == 0 {
            return "\u{201C}\(suggestion)\u{201D}"
        }
        return suggestion
    }
}
