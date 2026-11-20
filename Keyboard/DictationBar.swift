import SwiftUI

/// The row above the keys. At rest: word suggestions while typing (the
/// polish style when there are none) and the microphone. While recording:
/// ✕ to drop it, the live waveform, the style, ✓ to type it.
struct DictationBar: View {
    let model: KeyboardDictation
    @ObservedObject var suggestions: SuggestionState
    let onSuggestionTap: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .idle:
                if suggestions.suggestions.isEmpty {
                    StyleMenu(model: model)
                    Spacer(minLength: 0)
                } else {
                    SuggestionBarView(suggestions: suggestions.suggestions, mode: suggestions.mode,
                                      onTap: onSuggestionTap)
                }
                RoundButton(systemImage: "mic.fill", label: String(localized: "聽寫"), filled: true, action: model.start)
            case .recording, .working:
                RoundButton(systemImage: "xmark", label: String(localized: "取消"), filled: false, action: model.cancel)
                if model.phase == .working {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "轉寫中…"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Waveform(levels: model.levels)
                }
                StyleMenu(model: model)
                RoundButton(systemImage: "checkmark", label: String(localized: "完成"), filled: true, action: model.finish)
                    .disabled(model.phase == .working)
            case .failed(let message, let opensApp):
                Button(action: model.openApp) {
                    Label(message, systemImage: opensApp ? "arrow.up.forward.app" : "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(opensApp ? .primary : .secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!opensApp)
                RoundButton(systemImage: "mic.fill", label: String(localized: "聽寫"), filled: true, action: model.start)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
        .animation(.snappy(duration: 0.2), value: model.phase)
    }
}

/// Which polish the next result gets. Opens a menu; the keyboard is tall
/// enough for the five styles.
private struct StyleMenu: View {
    let model: KeyboardDictation

    var body: some View {
        Menu {
            ForEach(model.styles) { style in
                Button {
                    model.select(style)
                } label: {
                    if style.id == model.style.id { Label(style.name, systemImage: "checkmark") } else { Text(style.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.style.name)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        // Otherwise the label takes the accent colour, like a link.
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "整理方式：\(model.style.name)"))
    }
}

private struct RoundButton: View {
    let systemImage: String
    let label: String
    let filled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(filled ? Color(uiColor: .systemBackground) : .primary)
                .frame(width: 38, height: 38)
                .background(filled ? Color.primary : Color.primary.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// One bar per recent chunk, newest on the right; silence is a dot.
private struct Waveform: View {
    let levels: [Float]

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(levels.count)
            let barWidth = max(step * 0.5, 1.5)
            for (index, level) in levels.enumerated() {
                let height = max(CGFloat(level) * size.height, barWidth)
                let rect = CGRect(x: CGFloat(index) * step + (step - barWidth) / 2,
                                  y: (size.height - height) / 2, width: barWidth, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(.primary))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .accessibilityLabel(String(localized: "正在收音"))
    }
}
