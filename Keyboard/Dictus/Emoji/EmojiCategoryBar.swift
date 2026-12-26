// From Dictus's EmojiCategoryBar.swift, reworked for Stick: outline SF
// Symbols like the system picker instead of emoji, no scroll view (all tabs
// fit, and a scroll view delayed taps), and search lives in the field above.
// ABC and delete sit on pills, as on the system picker; a drag across the
// tabs scrubs through the categories.
import SwiftUI
import AudioToolbox

/// ABC | a tab per category | delete. Tabs jump into the continuous strip.
struct EmojiCategoryBar: View {
    let sections: [CategoryInfo]
    let selectedCategoryID: String
    let onSelectCategory: (String) -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onDismiss) {
                Text("ABC")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 52, height: 32)
                    .background(Capsule().fill(Color.primary.opacity(0.1)))
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // One strip of tabs: a tap or a drag across them picks the
            // category under the finger, as on the system picker.
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(sections) { section in
                        let isSelected = selectedCategoryID == section.id
                        Image(systemName: section.icon)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(isSelected ? Color.primary.opacity(0.1) : .clear))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .accessibilityElement()
                            .accessibilityLabel(section.name)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { onSelectCategory(section.id) }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    pick(at: value.location.x, width: geometry.size.width)
                })
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)

            Button {
                HapticFeedback.keyTapped()
                AudioServicesPlaySystemSound(KeySound.delete)
                onDelete()
            } label: {
                Image(systemName: "delete.backward")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(width: 52, height: 32)
                    .background(Capsule().fill(Color.primary.opacity(0.1)))
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Delete"))
        }
        .padding(.horizontal, 4)
        .frame(height: 36)
    }

    /// Selects the tab under `x`, once per tab the finger enters.
    private func pick(at x: CGFloat, width: CGFloat) {
        guard !sections.isEmpty, width > 0 else { return }
        let index = min(max(Int(x / width * CGFloat(sections.count)), 0), sections.count - 1)
        let id = sections[index].id
        guard id != selectedCategoryID else { return }
        HapticFeedback.keyTapped()
        onSelectCategory(id)
    }
}
