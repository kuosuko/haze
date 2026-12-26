import SwiftUI

/// The keyboard while the app waits for a sign-in: the code, one tap from the
/// page, and digits for the one OpenAI may send by mail or message.
struct SignInKeys: View {
    static let height: CGFloat = 296

    let code: String
    let model: PillDictation
    let place: KeyboardPlace
    let keys: PillKeys

    var body: some View {
        VStack(spacing: 10) {
            codeButton
            DigitPad(place: place, keys: keys)
                .padding(.horizontal, place.clearsCorners ? 60 : 0)
        }
        .frame(maxWidth: 440)
    }

    private var codeButton: some View {
        Button(action: model.typeCode) {
            VStack(spacing: 6) {
                CodeKeys(code: code, height: 46)
                HStack(spacing: 5) {
                    if model.hasTypedCode { Image(systemName: "checkmark") }
                    Text(model.hasTypedCode ? String(localized: "貼好了，在網頁上按繼續") : String(localized: "點網頁上的欄位，再按這裡貼上"))
                }
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.opacity)
            }
            .foregroundStyle(CloudSea.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 86)
            .background(CloudSea.sky, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PillPress())
        .accessibilityLabel(String(localized: "貼上代碼 \(code.map(String.init).joined(separator: " "))"))
    }
}

private struct DigitPad: View {
    let place: KeyboardPlace
    let keys: PillKeys

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach([1, 4, 7], id: \.self) { first in
                GridRow { ForEach(first..<first + 3, id: \.self) { digit($0) } }
            }
            GridRow {
                if place.needsGlobe {
                    symbol("globe", String(localized: "切換鍵盤"), action: keys.nextKeyboard)
                } else {
                    symbol("return", String(localized: "換行"), action: keys.enter)
                }
                digit(0)
                symbol("delete.left", String(localized: "刪除"), action: keys.delete).buttonRepeatBehavior(.enabled)
            }
        }
    }

    private func digit(_ number: Int) -> some View {
        Button { keys.type(String(number)) } label: {
            Text(String(number))
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .modifier(PadKey(isFilled: true))
        }
        .buttonStyle(PillPress())
    }

    private func symbol(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 18)).modifier(PadKey(isFilled: false))
        }
        .buttonStyle(PillPress())
        .accessibilityLabel(label)
    }
}

private struct PadKey: ViewModifier {
    let isFilled: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(Color.primary.opacity(isFilled ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}
