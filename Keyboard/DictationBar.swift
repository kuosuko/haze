import SwiftUI

/// The row above the keys. At rest: a recording cut off last time, else
/// 我的資訊 cards in a field that asks for one, word suggestions while
/// typing, the polish style when there is neither, and the microphone. While recording: ✕ to drop it, the live
/// waveform, the style, ✓ to type it.
struct DictationBar: View {
    let model: KeyboardDictation
    @ObservedObject var suggestions: SuggestionState
    let myInfo: MyInfo
    let onSuggestionTap: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .idle:
                let slots = myInfo.slots
                if let seconds = model.draftSeconds {
                    DraftOffer(seconds: seconds, onRecover: model.recoverDraft, onDiscard: model.discardDraft)
                } else if !slots.isEmpty {
                    CandidateBar(slots: slots, onTap: myInfo.tap)
                } else if suggestions.suggestions.isEmpty {
                    StyleMenu(model: model)
                    Spacer(minLength: 0)
                } else {
                    SuggestionBarView(suggestions: suggestions.suggestions, mode: suggestions.mode,
                                      undo: suggestions.pendingUndo, onTap: onSuggestionTap)
                }
                if let next = model.retryEndpoint {
                    RetryButton(endpoint: next, action: model.retry)
                }
                RoundButton(systemImage: "mic.fill", label: String(localized: "聽寫"), filled: true, action: model.start)
            case .recording, .working:
                RoundButton(systemImage: "xmark", label: String(localized: "取消"), filled: true, action: model.cancel)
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
        .animation(.snappy(duration: 0.2), value: myInfo.slots)
        .animation(.snappy(duration: 0.2), value: model.draftSeconds)
        .animation(.snappy(duration: 0.2), value: model.retryEndpoint)
    }
}

/// A recording that was cut off last time: type it here, or drop it.
private struct DraftOffer: View {
    let seconds: Int
    let onRecover: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(String(localized: "上次中斷的錄音 \(Self.duration(seconds))"))
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(String(localized: "刪除"), action: onDiscard)
                .buttonStyle(DraftButtonStyle(prominent: false))
            Button(String(localized: "轉成文字"), action: onRecover)
                .buttonStyle(DraftButtonStyle(prominent: true))
        }
        .padding(.leading, 6)
    }

    private static func duration(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct DraftButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: prominent ? .semibold : .regular))
            .foregroundStyle(prominent ? Color(uiColor: .systemBackground) : .primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(prominent ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Which polish the next result gets. Opens a menu; the keyboard is tall
/// enough for the five styles.
private struct StyleMenu: View {
    let model: KeyboardDictation

    var body: some View {
        Menu {
            Section(String(localized: "整理")) {
                ForEach(model.styles) { style in
                    Button {
                        model.select(style)
                    } label: {
                        if style.id == model.style.id { Label(style.name, systemImage: "checkmark") } else { Text(style.name) }
                    }
                }
            }
            if model.endpoints.count > 1 {
                Section(String(localized: "轉寫")) {
                    Button {
                        model.pin(nil)
                    } label: {
                        let title = String(localized: "自動，依順序")
                        if model.pinnedEndpoint == nil { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                    ForEach(model.endpoints) { endpoint in
                        Button {
                            model.pin(endpoint)
                        } label: {
                            if endpoint.id == model.pinnedEndpoint?.id {
                                Label(endpoint.displayName, systemImage: "checkmark")
                            } else {
                                Text(endpoint.displayName)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .lineLimit(1)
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
        .accessibilityLabel(String(localized: "整理方式：\(label)"))
    }

    /// The style, and the endpoint when one is picked: a mode that changes
    /// every result stays in view.
    private var label: String {
        guard let pinned = model.pinnedEndpoint else { return model.style.name }
        return "\(model.style.name)・\(pinned.displayName)"
    }
}

/// ↻ with where it goes: the last recording again, through another endpoint.
private struct RetryButton: View {
    let endpoint: SpeechEndpoint
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                Text(endpoint.displayName)
                    .lineLimit(1)
            }
            .font(.system(size: 15))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: 132)
            .frame(height: 38)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "用 \(endpoint.displayName) 重新轉寫"))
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
            let barWidth = max(step * 0.55, 2)
            for (index, level) in levels.enumerated() {
                let height = max(CGFloat(level) * size.height, barWidth)
                let rect = CGRect(x: CGFloat(index) * step + (step - barWidth) / 2,
                                  y: (size.height - height) / 2, width: barWidth, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(.primary))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .accessibilityLabel(String(localized: "正在收音"))
    }
}

/// 我的資訊 in the suggestion bar, laid out like word suggestions: up to
/// three slots split by hairlines (one sits in the middle), more scroll.
/// Each slot is one short word (住家地址, English, 不含郵遞區號).
private struct CandidateBar: View {
    let slots: [MyInfoSlot]
    let onTap: (MyInfoSlot) -> Void

    var body: some View {
        if slots.count <= 3 {
            HStack(spacing: 0) { slotViews }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    slotViews.containerRelativeFrame(.horizontal, count: 3, spacing: 0)
                }
            }
        }
    }

    private var slotViews: some View {
        ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
            if index > 0 {
                Rectangle()
                    .fill(Color(.systemGray3))
                    .frame(width: 0.5)
                    .padding(.vertical, 8)
            }
            Button { onTap(slot) } label: {
                Text(slot.title)
                    .font(.system(size: 15, weight: slot.isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(slot.title)
            .accessibilityAddTraits(slot.isCurrent ? .isSelected : [])
        }
    }
}
