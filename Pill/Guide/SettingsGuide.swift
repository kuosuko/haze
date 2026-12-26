import Foundation
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit
#endif

/// The way through Settings, shown in the Dynamic Island while people are
/// there. One thing at a time: open, the island covers the top of the page, and
/// the switches it is talking about are right below.
struct SettingsGuide: Codable, Hashable, Sendable {
    struct Stage: Codable, Hashable, Sendable {
        let title: String
        let detail: String
        /// The next thing to touch, as a picture: all that fits beside the camera.
        let symbol: String
        /// `detail` says what has just been done.
        var isProgress = false
    }

    struct ContentState: Codable, Hashable, Sendable {
        var stage = 0
    }

    let stages: [Stage]

    func stage(_ state: ContentState) -> Stage { stages[min(max(state.stage, 0), stages.count - 1)] }

    static func keyboard(_ names: SettingsNames = .current) -> SettingsGuide {
        SettingsGuide(stages: [
            // Nobody tells Haze when the page is opened, so the switch behind it is named too.
            Stage(title: String(localized: "點「\(names.keyboards)」"), detail: String(localized: "然後打開「Haze」"), symbol: "keyboard"),
            Stage(title: String(localized: "再打開「\(names.fullAccess)」"), detail: String(localized: "Haze 已打開"), symbol: "switch.2", isProgress: true),
            Stage(title: String(localized: "都好了"), detail: String(localized: "點這裡回 Haze"), symbol: "checkmark"),
        ])
    }

    static func microphone(_ names: SettingsNames = .current) -> SettingsGuide {
        SettingsGuide(stages: [Stage(title: String(localized: "打開「\(names.microphone)」"), detail: String(localized: "做完點這裡回 Haze"), symbol: "mic")])
    }
}

/// What Settings calls things, in the phone's own language, word for word as
/// iOS has them: Haze may be shown in another one.
struct SettingsNames: Sendable {
    let keyboards, fullAccess, microphone, allow: String

    static var current: SettingsNames { named(in: Locale.preferredLanguages.first ?? "en") }

    static func named(in language: String) -> SettingsNames {
        let key = language.hasPrefix("zh-Hans") ? "zh-Hans" : String(language.prefix { $0 != "-" })
        return all[key] ?? all["en"]!
    }

    private init(_ keyboards: String, _ fullAccess: String, _ microphone: String, _ allow: String) {
        self.keyboards = keyboards
        self.fullAccess = fullAccess
        self.microphone = microphone
        self.allow = allow
    }

    private static let all = [
        "en": SettingsNames("Keyboards", "Allow Full Access", "Microphone", "Allow"),
        "zh": SettingsNames("鍵盤", "允許完整取用", "麥克風", "允許"),
        "zh-Hans": SettingsNames("键盘", "允许完全访问", "麦克风", "允许"),
        "ja": SettingsNames("キーボード", "フルアクセスを許可", "マイク", "許可"),
        "ko": SettingsNames("키보드", "전체 접근 허용", "마이크", "허용"),
        "vi": SettingsNames("Bàn phím", "Cho phép truy cập đầy đủ", "Micrô", "Cho phép"),
        "id": SettingsNames("Papan Ketik", "Izinkan Akses Penuh", "Mikrofon", "Izinkan"),
        "th": SettingsNames("แป้นพิมพ์", "อนุญาตการเข้าถึงทั้งหมด", "ไมโครโฟน", "อนุญาต"),
        "es": SettingsNames("Teclados", "Permitir acceso total", "Micrófono", "Permitir"),
        "fr": SettingsNames("Claviers", "Autoriser l’accès complet", "Micro", "Autoriser"),
        "de": SettingsNames("Tastaturen", "Vollen Zugriff erlauben", "Mikrofon", "Erlauben"),
        "it": SettingsNames("Tastiere", "Consenti accesso completo", "Microfono", "Consenti"),
        "pt": SettingsNames("Teclados", "Permitir Acesso Total", "Microfone", "Permitir"),
    ]
}

#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
extension SettingsGuide: ActivityAttributes {}
#endif
