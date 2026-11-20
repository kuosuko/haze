// From Dictus's EmojiCategoryBar.swift, reworked for Stick: outline SF
// Symbols like the system picker instead of emoji, no scroll view (all tabs
// fit, and a scroll view delayed taps), and search lives in the field above.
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
                    .frame(minWidth: 40, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                ForEach(sections) { section in
                    let isSelected = selectedCategoryID == section.id
                    Button {
                        onSelectCategory(section.id)
                    } label: {
                        Image(systemName: section.icon)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(isSelected ? Color.primary.opacity(0.1) : .clear))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(section.name)
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                HapticFeedback.keyTapped()
                AudioServicesPlaySystemSound(KeySound.delete)
                onDelete()
            } label: {
                Image(systemName: "delete.backward")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(minWidth: 40, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Delete"))
        }
        .padding(.horizontal, 4)
        .frame(height: 36)
    }
}
