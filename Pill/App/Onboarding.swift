import SwiftUI

/// The welcome: one thing per page, led by the cloud. The clouds below stand a
/// little higher on every page, and at the end they fill the sky.
struct Onboarding: View {
    let setup: PillSetup
    let tide: Tide

    @Environment(\.scenePhase) private var scenePhase
    @State private var connect: ChatGPTConnect
    @State private var voice = VoiceMeter()
    @State private var trial = ""
    /// Settings was opened from the keyboard page.
    @State private var wentToSettings = false
    @FocusState private var trying: Bool
    #if DEBUG
    @State private var isAsking = false
    #endif

    private var page: PillSetup.Page { setup.page }

    init(setup: PillSetup, tide: Tide, connect: ChatGPTConnect? = nil) {
        let connect = connect ?? ChatGPTConnect()
        self.setup = setup
        self.tide = tide
        #if DEBUG
        connect.isRehearsal = setup.isRehearsal
        #endif
        _connect = State(initialValue: connect)
    }

    var body: some View {
        GeometryReader { space in
            let layout = PageLayout(space)
            VStack(spacing: 0) {
                topBar
                    // Where nothing above keeps it off the edge, as on a folded iPhone Duo.
                    .padding(.top, max(28 - space.safeAreaInsets.top, 0))
                    .padding(.leading, space.safeAreaInsets.leading)
                    .padding(.trailing, space.safeAreaInsets.trailing)
                if layout.isWide {
                    // A side each, so nothing lies across an iPhone Duo's fold.
                    HStack(spacing: 0) {
                        figure(layout)
                            .frame(width: layout.leftSide)
                            .frame(maxHeight: .infinity)
                        VStack(spacing: 0) {
                            scroller(layout) { words(layout) }
                            buttonBar
                        }
                    }
                } else {
                    scroller(layout) {
                        if layout.hasRoomForFigure { figure(layout).transition(.scale(0.6).combined(with: .opacity)) }
                        words(layout)
                            .padding(.top, layout.isTight ? 12 : page == .trial ? 16 : 28)
                    }
                    buttonBar
                }
            }
            .animation(.snappy, value: layout.hasRoomForFigure)
            // Only the top row has a camera beside it; below, the whole width is free.
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .foregroundStyle(CloudSea.ink)
        .background {
            Sky(step: step, isPaused: connect.showingPage) { [voice, tide] in
                let rest = height + (follows ? voice.level() * 0.2 : 0)
                tide.level = rest
                return tide.phase == .rising(.page) ? 0.74 : rest
            }
        }
        .animation(.spring(duration: 0.6, bounce: 0.12), value: page)
        .animation(.snappy, value: connect.state)
        .animation(.snappy, value: isDone)
        .sensoryFeedback(.success, trigger: isDone) { $1 }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: tide.isRising) { $1 }
        .sensoryFeedback(.error, trigger: connect.state) { if case .failed = $1 { true } else { false } }
        .onChange(of: follows && scenePhase == .active, initial: true) { _, listens in
            if listens { voice.start() } else { voice.stop() }
        }
        .onDisappear { voice.stop(); connect.cancel() }
        .onChange(of: page == .trial && tide.phase == .resting, initial: true) { trying = $1 }
        #if DEBUG
        .onChange(of: setup.isAskingForMicrophone) { isAsking = $1 }
        .alert(String(localized: "「Haze」想要取用麥克風"), isPresented: $isAsking) {
            Button(String(localized: "不允許")) { answer(false) }
            Button(String(localized: "允許")) { answer(true) }
        } message: {
            Text(String(localized: "測試用的模擬畫面。第一次安裝時，iOS 會在這裡詢問。"))
        }
        #endif
        .onChange(of: scenePhase) { connect.sceneChanged(to: $1) }
        // Swiped away, a code goes on waiting: it stays on the page below.
        .sheet(isPresented: $connect.showingPage, onDismiss: connect.pageClosed) {
            signInPage
                .presentationDragIndicator(.visible)
                .presentationSizing(.page)
        }
    }

    @ViewBuilder
    private var signInPage: some View {
        switch connect.state {
        case .browsing(let page): SignInPage(page: page, connect: connect, hasKeyboard: setup.isKeyboardReady)
        case .waiting(let code): SignInPage(page: code.page, code: code, connect: connect, hasKeyboard: setup.isKeyboardReady)
        case .idle, .starting, .failed: EmptyView()
        }
    }

    /// The clouds follow the voice, once they have come to rest on this page.
    private var follows: Bool { page == .microphone && setup.microphone == .granted && tide.phase == .resting }

    private func scroller(_ layout: PageLayout, @ViewBuilder content: () -> some View) -> some View {
        let content = content()
        return GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) { content }
                    .padding(.horizontal, 28)
                    .padding(.top, 8)
                    // Clear of the clouds, unless the keyboard has covered them.
                    .padding(.bottom, page == .trial || layout.isShort ? 16 : 72)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: page == .trial && !layout.isWide ? .top : .center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var buttonBar: some View {
        buttons
            .padding(.horizontal, 28)
            .padding(.bottom, 8)
            .frame(maxWidth: 480)
            .allowsHitTesting(!tide.isRising)
    }

    /// What this page asks for is there.
    private var isDone: Bool {
        switch page {
        case .welcome, .home: false
        case .microphone: setup.microphone == .granted
        case .account: setup.login != nil
        case .keyboard: setup.isKeyboardReady
        case .trial: !trial.isEmpty
        }
    }

    /// Pages passed so far.
    private var step: CGFloat { CGFloat(min(page.rawValue, PillSetup.Page.trial.rawValue)) }

    /// How high the clouds stand, as a share of the screen.
    private var height: Float { 0.16 + Float(step) * 0.02 + (isDone ? 0.02 : 0) }

    // MARK: Parts

    private var topBar: some View {
        HStack {
            if setup.isWelcoming, page != .welcome {
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel(String(localized: "上一步"))
            }
            Spacer()
            // Up here, where the keyboard can't reach it.
            if page == .trial {
                Button(isDone ? String(localized: "開始使用") : String(localized: "稍後再試"), action: finish)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isDone ? .white : CloudSea.ink)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .contentShape(Capsule())
                    .glassEffect(.regular.tint(isDone ? CloudSea.ink.opacity(0.92) : nil).interactive(), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .frame(height: 44)
        .overlay {
            if page == .keyboard, let outcome = setup.outcome {
                OutcomeBanner(outcome: outcome)
                    .transition(.offset(y: -90).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.25), value: setup.outcome)
        .sensoryFeedback(trigger: setup.outcome) { _, outcome in
            switch outcome {
            case .added: .success
            case .missing: .warning
            case nil: nil
            }
        }
        .padding(.horizontal, 20)
        .opacity(tide.phase == .rising(.finale) ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: tide.phase)
    }

    private func goBack() {
        tide.turn {
            connect.cancel()
            setup.back()
        }
    }

    /// The cloud, always the same one, with what this page is about.
    private func figure(_ layout: PageLayout) -> some View {
        VStack(spacing: 0) {
            if page == .welcome { SpokenBubble().padding(.bottom, 20).hazy(tide.isRising) }
            HStack(spacing: 0) {
                if page == .account {
                    AccountPair(mood: mood, isJoined: isDone)
                } else {
                    CloudBuddy(mood: mood, width: buddyWidth(layout))
                }
                switch page {
                case .microphone:
                    // Its open end to the cloud's mouth, the string to you.
                    Prop(image: .tinCan, width: 138)
                        .padding(.leading, 6)
                        .padding(.trailing, -56)
                        .offset(y: 16)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .trial:
                    Prop(image: .paperPlane, width: layout.isTight ? 56 : 76)
                        .offset(x: isDone ? 260 : 12, y: isDone ? -160 : -8)
                        .animation(.easeIn(duration: 0.7), value: isDone)
                case .welcome, .account, .keyboard, .home: EmptyView()
                }
            }
            if page == .keyboard {
                Keycap(width: isCrowded(layout) ? 88 : layout.isShort ? 104 : 124)
                    .scaleEffect(y: isDone ? 0.88 : 1, anchor: .bottom)
                    .padding(.top, isDone ? 2 : 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .hazy(tide.phase == .rising(.finale))
    }

    /// Back from Settings with nothing done, a second button takes room, and a
    /// folded iPhone Duo has none to spare.
    private func isCrowded(_ layout: PageLayout) -> Bool {
        layout.isShort && page == .keyboard && wentToSettings && !isDone
    }

    private func buddyWidth(_ layout: PageLayout) -> CGFloat {
        switch page {
        case .welcome: layout.isShort ? 210 : 240
        case .microphone: 184
        case .account, .keyboard: isCrowded(layout) ? 84 : layout.isShort ? 96 : 116
        case .trial, .home: layout.isTight ? 72 : 100
        }
    }

    private var mood: CloudBuddy.Mood {
        switch page {
        case .welcome: .talking
        case .microphone: isDone ? .listening : .calm
        case .account: isDone ? .talking : .calm
        case .keyboard: isDone ? .happy : .calm
        case .trial, .home: isDone ? .happy : .listening
        }
    }

    /// What the page says, and what it shows or asks for below that.
    private func words(_ layout: PageLayout) -> some View {
        VStack(spacing: layout.isTight ? 16 : 24) {
            headline(layout)
            extra
        }
        .hazy(tide.isRising)
    }

    private func headline(_ layout: PageLayout) -> some View {
        VStack(spacing: 10) {
            HazyText(title)
                .font(.system(size: page == .welcome ? 44 : layout.isTight ? 24 : 32, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if let detail {
                HazyText(detail)
                    .font(.system(size: page == .welcome ? 20 : 17))
                    .lineSpacing(4)
                    .foregroundStyle(Color.haze)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        switch page {
        case .welcome, .home: "Haze"
        case .microphone: isDone ? String(localized: "說句話試試") : String(localized: "讓我聽見你")
        case .account:
            if isDone { String(localized: "接上了") }
            else if case .waiting = connect.state { String(localized: "你的登入代碼") }
            else { String(localized: "接上你的 ChatGPT") }
        case .keyboard: isDone ? String(localized: "鍵盤加好了") : String(localized: "把我加進鍵盤")
        case .trial: isDone ? String(localized: "就是這樣！") : String(localized: "換你說")
        }
    }

    private var detail: String? {
        switch page {
        case .welcome: String(localized: "你說，我打字。")
        case .home: nil
        case .microphone:
            if isDone { String(localized: "雲會隨你的聲音升高。") }
            else if setup.microphone == .denied { String(localized: "麥克風目前關閉，請在設定中開啟。") }
            else { String(localized: "只有按下鍵盤上的雲時才會收音。") }
        case .account:
            if isDone { setup.login?.email }
            else {
                switch connect.state {
                case .waiting:
                    setup.isKeyboardReady ? String(localized: "登入 OpenAI 後，切到 Haze 鍵盤，\n按一下代碼就會貼上。")
                        : String(localized: "登入 OpenAI 後，在那一頁貼上。")
                case .failed(let message): message
                case .idle, .starting, .browsing: String(localized: "你的帳號負責把聲音轉成文字。\n密碼只在 OpenAI 的網頁輸入。")
                }
            }
        case .keyboard: isDone ? String(localized: "之後在每個 App 都找得到我。") : String(localized: "在設定點「\(SettingsNames.current.keyboards)」，打開這兩個開關。")
        case .trial: isDone ? String(localized: "在任何 App 都一樣：切到 Haze，按一下，說話。") : nil
        }
    }

    /// What a page shows beyond words.
    @ViewBuilder
    private var extra: some View {
        switch page {
        case .welcome, .microphone, .home: EmptyView()
        case .account:
            if case .waiting(let code) = connect.state, !isDone { CodeCard(code: code.userCode) { connect.copy(code) } renew: { signIn(withCode: true) } }
        case .keyboard:
            SwitchesDemo(isDone: isDone)
        case .trial:
            VStack(alignment: .leading, spacing: 14) {
                if !isDone { TrialHints() }
                TextField(String(localized: "你說的話會出現在這裡"), text: $trial, axis: .vertical)
                    .font(.system(size: 18))
                    .lineLimit(2...5)
                    .focused($trying)
                    .tint(CloudSea.ink)
                    .card()
            }
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 4) {
            switch page {
            case .welcome:
                Button(String(localized: "開始"), action: goOn).buttonStyle(MainButton())
            case .microphone:
                if isDone { onward } else {
                    Button(setup.microphone == .denied ? String(localized: "打開設定") : String(localized: "允許麥克風")) {
                        Task { await setup.allowMicrophone() }
                    }
                    .buttonStyle(MainButton())
                }
            case .account:
                if isDone { onward } else { accountButton }
            case .keyboard:
                if isDone { onward } else {
                    Button(String(localized: "打開設定")) {
                        wentToSettings = true
                        setup.addKeyboard()
                    }
                    .buttonStyle(MainButton())
                    if wentToSettings {
                        Button(String(localized: "已經打開了"), action: goOn).buttonStyle(QuietButton())
                    }
                }
            case .trial, .home: EmptyView()
            }
        }
    }

    private var onward: some View {
        Button(String(localized: "繼續"), action: goOn).buttonStyle(MainButton())
    }

    @ViewBuilder
    private var accountButton: some View {
        switch connect.state {
        case .idle, .failed:
            Button { signIn() } label: {
                HStack(spacing: 10) {
                    Image(.chatGPTMark).resizable().frame(width: 22, height: 22)
                    Text(String(localized: "以 ChatGPT 登入"))
                }
            }
            .buttonStyle(MainButton())
            if connect.offersCode {
                Button(String(localized: "登入不了？改用代碼")) { signIn(withCode: true) }.buttonStyle(QuietButton())
            }
            Button(String(localized: "先不登入，用 Apple 聽寫"), action: skipAccount).buttonStyle(QuietButton())
        case .starting, .browsing:
            Button {} label: { ProgressView().tint(.white) }
                .buttonStyle(MainButton())
                .disabled(true)
                .accessibilityLabel(String(localized: "登入中"))
        case .waiting(let code):
            Button(setup.isKeyboardReady ? String(localized: "前往登入") : String(localized: "複製代碼，前往登入")) { connect.openPage(for: code) }
                .buttonStyle(MainButton())
        }
    }

    private func signIn(withCode: Bool = false) {
        let onSignedIn = {
            #if DEBUG
            if setup.isRehearsal { return setup.rehearseSignIn() }
            #endif
            await setup.refresh()
        }
        if withCode { connect.startWithCode(onSignedIn: onSignedIn) } else { connect.start(onSignedIn: onSignedIn) }
    }

    #if DEBUG
    private func answer(_ allows: Bool) {
        setup.isAskingForMicrophone = false
        setup.answerRehearsal(allows: allows)
    }
    #endif

    private func finish() {
        // The keyboard makes room for the clouds.
        trying = false
        tide.turn(.finale) { setup.next() }
    }

    private func skipAccount() {
        guard setup.isWelcoming else { return setup.skipAccount() }
        tide.turn { setup.skipAccount() }
    }

    private func goOn() { tide.turn { setup.next() } }
}

/// How a page makes use of the room there is. Asked of the room itself, never
/// of the device: an iPhone Duo changes size while the app runs.
private struct PageLayout {
    let isWide: Bool
    /// The folded iPhone Duo, and small phones.
    let isShort: Bool
    /// What is left above a keyboard.
    let isTight: Bool
    /// Above a tall keyboard, only words and the field are left.
    let hasRoomForFigure: Bool
    /// Up to the middle of the screen, where an iPhone Duo folds.
    let leftSide: CGFloat

    init(_ space: GeometryProxy) {
        let insets = space.safeAreaInsets
        isWide = space.size.width > 700
        isShort = space.size.height < 700
        isTight = space.size.height < 480 && !isWide
        hasRoomForFigure = space.size.height > 370 || isWide
        leftSide = (insets.leading + space.size.width + insets.trailing) / 2
    }
}
