import SwiftUI

struct PillKeyboardView: View {
    @Bindable var model: PillDictation
    let place: KeyboardPlace
    let keys: PillKeys

    private var isBusy: Bool {
        switch model.phase {
        case .recording, .working: true
        case .idle, .pending: false
        }
    }

    var body: some View {
        Group {
            if let code = model.code {
                SignInKeys(code: code, model: model, place: place, keys: keys)
            } else {
                dictation
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var dictation: some View {
        VStack(spacing: 0) {
            topRow.frame(height: 44)
            Spacer(minLength: 0)
            Pill(phase: model.phase, label: label, mood: mood, isHearing: model.isHearing, level: { model.level }, action: model.tap)
            note
                .font(.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .frame(height: 44)
            Spacer(minLength: 0)
            EditingKeys(place: place, keys: keys)
                .frame(height: 44)
                .opacity(isBusy ? 0 : 1)
                .disabled(isBusy)
        }
        .animation(.snappy(duration: 0.25), value: model.phase)
        .animation(.snappy(duration: 0.25), value: model.notice)
        .animation(.snappy(duration: 0.25), value: model.last)
    }

    @ViewBuilder
    private var topRow: some View {
        HStack {
            if model.phase == .idle {
                if model.canRewrite {
                    HStack(spacing: 14) {
                        TidySwitch(isOn: $model.tidies)
                        TranslationMenu(translation: $model.translation)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, 4)
                }
                Spacer(minLength: 8)
                if !model.isSignedIn {
                    // Who is writing, where the plan would be.
                    Text(String(localized: "Apple 聽寫"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.trailing, 6)
                } else if let usage = model.usage {
                    UsageBadge(usage: usage)
                }
            } else {
                Button(action: model.cancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(Color.primary.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "取消"))
                // The end of it is what is being said now.
                Text(model.live.text)
                    .font(.system(size: 15))
                    .lineLimit(2)
                    .truncationMode(.head)
                    .foregroundStyle(model.phase == .working ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .accessibilityLabel(String(localized: "草稿：\(model.live.text)"))
                    .accessibilityHidden(model.live.text.isEmpty)
                if case .recording(let since) = model.phase, model.isHearing {
                    Text(since, style: .timer)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 6)
                }
            }
        }
    }

    private var label: String {
        switch model.phase {
        case .idle: String(localized: "按一下說話")
        case .recording: model.isHearing ? String(localized: "完成") : String(localized: "開麥克風…")
        case .pending: String(localized: "轉成文字")
        case .working:
            // Words already typed are being tidied; the rest is new.
            if model.last != nil { String(localized: "整理中…") }
            else if let target = model.target { String(localized: "翻成\(target.name)…") }
            else { String(localized: "轉成文字…") }
        }
    }

    private var mood: CloudBuddy.Mood {
        switch model.phase {
        case .idle: model.last == nil ? .calm : .happy
        case .recording: model.isHearing ? .listening : .calm
        case .working, .pending: .calm
        }
    }

    /// Under the pill: trouble first, then what can be done about the words
    /// just typed, then the plan running out.
    @ViewBuilder
    private var note: some View {
        if let notice = model.notice {
            Text(notice).foregroundStyle(.primary)
        } else if case .pending(let message) = model.phase {
            Text(message).foregroundStyle(.secondary)
        } else if model.phase == .idle, let last = model.last {
            if last.spoken != nil {
                FollowUp(title: String(localized: "改回原文"), systemImage: "arrow.uturn.backward", action: model.undoLast)
            } else if model.canRewrite {
                FollowUp(title: String(localized: "整理剛才這段"), systemImage: "text.badge.checkmark", action: model.tidyLast)
            }
        } else if model.phase == .idle, model.isSignedIn, let warning = model.usage?.warning() {
            Text(warning).foregroundStyle(.orange)
        }
    }
}

/// One more thing to do with the words just typed.
private struct FollowUp: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .frame(height: 34)
                .background(Color.primary.opacity(0.08), in: Capsule())
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PillPress())
        .transition(.opacity.combined(with: .offset(y: -8)))
    }
}

/// The one thing to press. It stays the same shape and place; what it says changes.
private struct Pill: View {
    let phase: PillDictation.Phase
    let label: String
    let mood: CloudBuddy.Mood
    let isHearing: Bool
    let level: () -> Float
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            content
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(CloudSea.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // Clear of the cloud, and as far in from the other end.
                .padding(.horizontal, 74)
                .frame(maxWidth: 300)
                .frame(height: 64)
                .overlay(alignment: .leading) {
                    CloudBuddy(mood: mood, width: 50, frameRate: 15).padding(.leading, 18)
                }
                .background { CloudSea(motion: motion, level: level) }
                .clipShape(Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PillPress())
        .disabled(phase == .working)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            Text(label)
        case .recording:
            if isHearing { Label(label, systemImage: "checkmark") } else { Text(label) }
        case .working:
            Text(label)
        case .pending:
            Label(label, systemImage: "arrow.clockwise")
        }
    }

    private var motion: CloudSea.Motion {
        switch phase {
        case .idle, .pending: .still
        case .recording: isHearing ? .voice : .still
        case .working: .passing
        }
    }
}

/// On or off, right where it is read.
private struct TidySwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(String(localized: "自動整理"), isOn: $isOn)
            .toggleStyle(SmallSwitch())
            .sensoryFeedback(.selection, trigger: isOn)
    }

    private struct SmallSwitch: ToggleStyle {
        func makeBody(configuration: Configuration) -> some View {
            Button { withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() } } label: {
                HStack(spacing: 8) {
                    Capsule()
                        .fill(configuration.isOn ? AnyShapeStyle(Color(red: 0.27, green: 0.47, blue: 0.7)) : AnyShapeStyle(Color.primary.opacity(0.2)))
                        .frame(width: 42, height: 25)
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Capsule().fill(.white).frame(width: 25, height: 19).padding(3)
                        }
                    configuration.label.foregroundStyle(configuration.isOn ? .primary : .secondary)
                }
                .font(.subheadline)
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Which language to type. While one is chosen it wears the pill's blue, so
/// nobody is surprised by what comes out.
private struct TranslationMenu: View {
    @Binding var translation: Translation?

    var body: some View {
        Menu {
            Picker(String(localized: "翻譯"), selection: $translation) {
                Text(String(localized: "不翻譯")).tag(Translation?.none)
                ForEach(Translation.allCases) { Text($0.name).tag(Translation?.some($0)) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(translation.map { String(localized: "翻成\($0.name)") } ?? String(localized: "翻譯"))
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).opacity(0.6)
            }
            .font(.subheadline)
            .fontWeight(translation == nil ? .regular : .semibold)
            .foregroundStyle(translation == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(CloudSea.ink))
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(translation == nil ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(CloudSea.sky), in: Capsule())
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        // Otherwise the label takes the accent colour, like a link.
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityLabel(translation.map { String(localized: "翻成\($0.name)") } ?? String(localized: "翻譯：關"))
    }
}

/// How much of the ChatGPT plan is left, always in sight.
private struct UsageBadge: View {
    let usage: ChatGPTUsage

    var body: some View {
        if let left = usage.remaining() {
            // Beside a long language name, the number alone.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    bar(left)
                    Text("剩 \(left)%")
                }
                HStack(spacing: 6) {
                    bar(left)
                    Text(verbatim: "\(left)%")
                }
                Text(verbatim: "\(left)%")
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1)
            .foregroundStyle(usage.isLow() ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            .padding(.trailing, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "ChatGPT 額度剩 \(left)%"))
        }
    }

    private func bar(_ left: Int) -> some View {
        Capsule()
            .fill(.quaternary)
            .frame(width: 40, height: 5)
            .overlay(alignment: .leading) {
                Capsule().fill(usage.isLow() ? Color.orange : .secondary)
                    .frame(width: 40 * CGFloat(left) / 100)
            }
    }
}

/// Space, delete and return, to fix up what was dictated.
private struct EditingKeys: View {
    let place: KeyboardPlace
    let keys: PillKeys

    var body: some View {
        HStack(spacing: 8) {
            if place.needsGlobe {
                key(String(localized: "切換鍵盤"), systemImage: "globe", action: keys.nextKeyboard)
            }
            Button(action: keys.space) {
                Text(String(localized: "空格"))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            key(String(localized: "刪除"), systemImage: "delete.left", action: keys.delete)
                .buttonRepeatBehavior(.enabled)
            key(String(localized: "換行"), systemImage: "return", action: keys.enter)
        }
        .padding(.horizontal, place.clearsCorners ? 60 : 0)
    }

    private func key(_ label: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .frame(width: 52, height: 40)
                .background(Color.primary.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
