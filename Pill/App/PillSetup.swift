import AVFAudio
import Observation
import UIKit

/// What is set up, what is left to do, and how much of the plan is used.
@MainActor
@Observable
final class PillSetup {
    /// The pages of the welcome, in order. `home` is past the last one. The
    /// keyboard comes before the account: it types the sign-in code.
    enum Page: Int, CaseIterable {
        case welcome, microphone, keyboard, account, trial, home
    }

    private static let pageKey = "welcomePage"

    private(set) var login = ChatGPTLogin.saved
    private(set) var microphone = AVAudioApplication.shared.recordPermission
    private(set) var keyboardAdded = false
    /// The keyboard has been open once with Full Access.
    private(set) var keyboardUsed = false
    private(set) var usage = ChatGPTUsage.saved
    private(set) var usageFailure: String?
    /// The user's own server for turning speech into text, switched on or not.
    var endpoint = SpeechEndpoint.saved {
        didSet { SpeechEndpoint.save(endpoint) }
    }
    var usesEndpoint: Bool { endpoint?.isUsable == true }
    /// How far the welcome has come; kept, so leaving for Settings loses nothing.
    private var reached = Page(rawValue: UserDefaults.standard.integer(forKey: pageKey)) ?? .welcome {
        didSet { if !isRehearsal { UserDefaults.standard.set(reached.rawValue, forKey: Self.pageKey) } }
    }

    /// The welcome gone through again for a look: nothing is kept, and the
    /// real sign-in is never touched.
    #if DEBUG
    private(set) var isRehearsal = false
    private var wentToSettings = false
    private var rehearsedTrip = false
    /// A rehearsal stands in for iOS, which asks each app only once.
    var isAskingForMicrophone = false
    #else
    let isRehearsal = false
    #endif

    /// Signing in was asked for after the welcome. Without ChatGPT, Apple's
    /// dictation does the work, so nobody has to.
    private var isConnecting = false

    /// Where the app is. After the welcome, a page comes back only when it is
    /// asked for, or when the microphone was switched off.
    var page: Page {
        guard reached == .home else { return reached }
        if isConnecting, login == nil { return .account }
        if microphone != .granted { return .microphone }
        return .home
    }

    /// True while the welcome is on its first run, page by page.
    var isWelcoming: Bool { reached != .home }

    var isKeyboardReady: Bool { keyboardAdded || keyboardUsed }

    func next() { move(by: 1) }
    func back() { move(by: -1) }

    func connect() { isConnecting = true }

    /// On without ChatGPT.
    func skipAccount() {
        isConnecting = false
        next()
    }

    private func move(by step: Int) {
        guard isWelcoming, let page = Page(rawValue: reached.rawValue + step) else { return }
        reached = page
    }

    /// On opening the app and on every return to it.
    func refresh() async {
        SettingsEscort.shared.finish()
        #if DEBUG
        if isRehearsal {
            refreshRehearsal()
            return comeBack()
        }
        #endif
        login = ChatGPTLogin.saved
        keyboardUsed = SharedInbox.read().keyboardSeenAt != nil
        keyboardAdded = Self.keyboardIsListed
        microphone = AVAudioApplication.shared.recordPermission
        comeBack()
        // Apple's part: the draft in the keyboard, or all of it without ChatGPT.
        Task { await LiveDraft.install() }
        guard login != nil else { return }
        isConnecting = false
        // Renewed here, days ahead, so the keyboard rarely has to.
        _ = try? await ChatGPTLogin.shared.tokens(ahead: ChatGPTLogin.early)
        await refreshUsage()
        await CodexModels.refresh(ifOlderThan: 24 * 3600)
    }

    func refreshUsage() async {
        do {
            let latest = try await ChatGPTUsage.fetch()
            // Signed out in the meantime: not for the next account to see.
            guard login != nil else { return ChatGPTUsage.forget() }
            usage = latest
            usageFailure = nil
        } catch {
            guard !Task.isCancelled else { return }
            usageFailure = error.localizedDescription
        }
    }

    /// iOS asks once; after a no, only Settings can change it.
    func allowMicrophone() async {
        if microphone == .denied { return openSettings(for: .microphone()) { 0 } }
        #if DEBUG
        if isRehearsal { return isAskingForMicrophone = true }
        #endif
        _ = await AVAudioApplication.requestRecordPermission()
        microphone = AVAudioApplication.shared.recordPermission
    }

    /// What came of the trip to Settings, said for a moment on the way back.
    enum Outcome { case added, missing }
    private(set) var outcome: Outcome?
    private static let tripKey = "wentToAddKeyboard"

    /// Kept on disk: turning on Full Access may end the app before it is back.
    private var isOnTrip: Bool {
        get {
            #if DEBUG
            if isRehearsal { return rehearsedTrip }
            #endif
            return UserDefaults.standard.bool(forKey: Self.tripKey)
        }
        set {
            #if DEBUG
            if isRehearsal { return rehearsedTrip = newValue }
            #endif
            UserDefaults.standard.set(newValue, forKey: Self.tripKey)
        }
    }

    private func comeBack() {
        guard isOnTrip else { return }
        isOnTrip = false
        guard page == .keyboard else { return }
        outcome = isKeyboardReady ? .added : .missing
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            outcome = nil
        }
    }

    func addKeyboard() {
        isOnTrip = true
        #if DEBUG
        if isRehearsal {
            // Everything is on already, so it ticks by the clock.
            let start = Date.now
            return openSettings(for: .keyboard()) { min(Int(Date.now.timeIntervalSince(start) / 7), 2) }
        }
        #endif
        // Full Access can't be seen from here, so there it ends.
        openSettings(for: .keyboard()) { Self.keyboardIsListed ? 1 : 0 }
    }

    private func openSettings(for guide: SettingsGuide, stage: @escaping @MainActor () -> Int) {
        #if DEBUG
        wentToSettings = true
        #endif
        SettingsEscort.shared.start(guide, stage: stage)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func signOut() async {
        login = nil
        isConnecting = false
        usage = nil
        ChatGPTUsage.forget()
        CodexModels.forget()
        await ChatGPTLogin.shared.signOut()
    }

    /// The keyboards switched on in Settings, by bundle id. Undocumented, so
    /// the page also lets people say it is done; opening the keyboard proves it.
    private static var keyboardIsListed: Bool {
        guard let app = Bundle.main.bundleIdentifier,
              let keyboards = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") else { return false }
        return keyboards.contains { $0.hasPrefix(app + ".") }
    }

    #if DEBUG
    func answerRehearsal(allows: Bool) { microphone = allows ? .granted : .denied }

    /// Settings are real, but count only once this run has been there, so
    /// every page shows its beginning.
    private func refreshRehearsal() {
        if wentToSettings { keyboardAdded = Self.keyboardIsListed || SharedInbox.read().keyboardSeenAt != nil }
        if wentToSettings, microphone == .denied { microphone = AVAudioApplication.shared.recordPermission }
    }

    static func rehearsal() -> PillSetup {
        PillSetup(page: .welcome, isRehearsal: true)
    }

    func pose(_ outcome: Outcome) { self.outcome = outcome }

    func rehearseSignIn() {
        login = ChatGPTTokens(access: "", refresh: "", account: nil, email: "you@example.com", expires: .distantFuture)
    }

    /// For drawing a page without setting anything up.
    init(page: Page, microphone: AVAudioApplication.recordPermission = .undetermined, login: ChatGPTTokens? = nil,
         keyboard: Bool = false, usage: ChatGPTUsage? = nil, isRehearsal: Bool = true) {
        // First: from here on `reached` is stored as it changes, even in an init.
        self.isRehearsal = isRehearsal
        self.microphone = microphone
        self.login = login
        self.usage = usage
        keyboardAdded = keyboard
        reached = page
    }
    #endif

    init() {
        // Left by an app that ended while it waited: nobody is asking for it now.
        PendingCode.clear()
        // Signed in and typing already: the welcome is behind them.
        if reached == .welcome, login != nil, microphone == .granted, SharedInbox.read().keyboardSeenAt != nil {
            reached = .home
        }
    }
}
