import SwiftUI
import UIKit

/// Dictus's English keyboard (key grid, suggestions, autocorrect) with
/// dictation from the iPhone's microphone in the bar above the keys.
///
/// The key grid is UIKit, as in Dictus: a collection view gives keys
/// touch-down with no dead zones. The bar above is SwiftUI.
final class KeyboardViewController: UIInputViewController {
    private static let barHeight: CGFloat = 52

    private let dictation = KeyboardDictation()
    private let suggestionState = SuggestionState.shared
    private let myInfo = MyInfo()
    private var bridge: DictusKeyboardBridge?
    private var keyboard: GiellaKeyboardView?
    private var barView: UIView?
    private var suggestionTaps: SuggestionTaps?
    private var heightConstraint: NSLayoutConstraint?
    private var keyGridHeightConstraint: NSLayoutConstraint?
    private var barBottomConstraint: NSLayoutConstraint?
    /// Dictus's emoji picker, laid over the key grid while it is open.
    private var emojiHost: UIHostingController<EmojiPickerView>?
    private var builtNeedsGlobe: Bool?
    private var builtReservesCorners: Bool?

    /// iOS draws its own globe and dictation keys in the bottom corners. When it
    /// gives this keyboard (nearly) the whole screen width, those keys land on top
    /// of the bottom row; when it gives the narrower area between them, they don't.
    private var reservesSystemCorners: Bool {
        guard !needsInputModeSwitchKey, let screen = view.window?.windowScene?.screen else { return false }
        return view.bounds.width > screen.bounds.width * 0.85
    }
    private var isFirstLayoutPass = true

    override func viewDidLoad() {
        super.viewDidLoad()
        dictation.controller = self
        dictation.openApp = { [weak self] in self?.openStickApp() }
        myInfo.controller = self
        myInfo.onWatchTick = { [weak self] in self?.bridge?.refreshHostPolicy() }

        let inputView = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        inputView.backgroundColor = .clear
        inputView.isOpaque = false

        let bridge = DictusKeyboardBridge()
        bridge.controller = self
        bridge.suggestionState = suggestionState
        bridge.onEmojiToggle = { [weak self] in self?.toggleEmoji() }
        self.bridge = bridge
        let taps = SuggestionTaps(suggestionState: suggestionState, bridge: bridge)
        suggestionTaps = taps

        let bar = UIHostingController(rootView: DictationBar(
            model: dictation, suggestions: suggestionState, myInfo: myInfo,
            onSuggestionTap: { [weak taps] index in taps?.handleSuggestionTap(index: index) }
        ))
        bar.safeAreaRegions = []
        bar.view.backgroundColor = .clear
        bar.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(bar)
        inputView.addSubview(bar.view)
        bar.didMove(toParent: self)
        barView = bar.view
        let barHeight = bar.view.heightAnchor.constraint(equalToConstant: Self.barHeight)
        barHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            bar.view.leadingAnchor.constraint(equalTo: inputView.leadingAnchor),
            bar.view.trailingAnchor.constraint(equalTo: inputView.trailingAnchor),
            barHeight,
        ])
        self.inputView = inputView
        installKeyboard()
    }

    /// The globe key appears only where iOS doesn't draw its own, so the grid
    /// is rebuilt when that changes (an external display, an iPad).
    private func installKeyboard() {
        guard let inputView, let barView else { return }
        closeEmoji()
        keyboard?.removeFromSuperview()
        builtNeedsGlobe = needsInputModeSwitchKey
        builtReservesCorners = reservesSystemCorners
        KeyboardLayouts.reservesSystemCorners = reservesSystemCorners
        let keyboard = GiellaKeyboardView(definition: KeyboardLayouts.current(needsGlobe: needsInputModeSwitchKey),
                                          theme: Theme.current(for: traitCollection))
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        keyboard.delegate = bridge
        bridge?.keyboardView = keyboard
        self.keyboard = keyboard
        inputView.addSubview(keyboard)

        let gridHeight = keyboard.heightAnchor.constraint(equalToConstant: computeHeight() - Self.barHeight)
        gridHeight.priority = UILayoutPriority(999)
        keyGridHeightConstraint = gridHeight
        barBottomConstraint?.isActive = false
        let barBottom = barView.bottomAnchor.constraint(equalTo: keyboard.topAnchor)
        barBottomConstraint = barBottom
        NSLayoutConstraint.activate([
            keyboard.bottomAnchor.constraint(equalTo: inputView.bottomAnchor),
            keyboard.leadingAnchor.constraint(equalTo: inputView.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: inputView.trailingAnchor),
            gridHeight,
            barBottom,
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Lets the app tick off its setup step: the container opens only with Full Access.
        if SharedInbox.isAvailable, SharedInbox.read().keyboardSeenAt == nil {
            SharedInbox.update { $0.keyboardSeenAt = .now }
        }
        if builtNeedsGlobe != needsInputModeSwitchKey { installKeyboard() }
        dictation.checkDraft()
        dictation.refreshEndpoints()
        keyboard?.updateTheme(theme: Theme.current(for: traitCollection))
        bridge?.showLettersOnAppearance()
        bridge?.updateCapitalization()
        bridge?.refreshHostPolicy()
        UserDictionary.shared.reload()
        suggestionState.refreshSupplementaryLexicon(from: self)
        suggestionState.pruneUserDictionaryIfPossible(trigger: "keyboard-appeared")
        suggestionState.setLanguage("en")
        myInfo.reload()
        myInfo.reset()
        myInfo.hostChanged()
        updateHeight()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The system's edge gestures sit on our window and hold back touch-down
        // until the finger lifts, so keys would only light up on release.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        // Loaded now so the first tap on the microphone starts at once.
        dictation.mic.preload(in: view)
        myInfo.startWatching()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dictation.stop()
        myInfo.stopWatching()
        closeEmoji()
    }

    // MARK: Height

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if builtReservesCorners != nil, builtReservesCorners != reservesSystemCorners {
            // After this layout pass: rebuilding inside it would lay out again at once.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.builtReservesCorners != self.reservesSystemCorners else { return }
                self.installKeyboard()
            }
        }
        // Installed after the first pass: earlier, the system's own height
        // constraint conflicts with ours and the keyboard flashes at the wrong size.
        guard isFirstLayoutPass else { return }
        isFirstLayoutPass = false
        DispatchQueue.main.async { [weak self] in self?.installHeightConstraint() }
    }

    private func installHeightConstraint() {
        guard heightConstraint == nil, let inputView else { return }
        let constraint = inputView.heightAnchor.constraint(equalToConstant: computeHeight())
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
    }

    private func computeHeight() -> CGFloat {
        let grid = KeyboardHeightProvider.height(for: DeviceContext.current, traitCollection: traitCollection,
                                                 rowCount: KeyboardLayouts.drawsDigitRow ? 5 : nil)
        return grid + Self.barHeight
    }

    private func updateHeight() {
        let height = computeHeight()
        heightConstraint?.constant = height
        keyGridHeightConstraint?.constant = height - Self.barHeight
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in self?.updateHeight() })
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            keyboard?.updateTheme(theme: Theme.current(for: traitCollection))
        }
    }

    // MARK: Emoji

    private func toggleEmoji() {
        if emojiHost != nil { closeEmoji() } else { openEmoji() }
    }

    /// The emoji page takes the whole keyboard, the dictation bar too.
    private func openEmoji() {
        guard let inputView else { return }
        let size = inputView.bounds.size
        let picker = EmojiPickerView(
            onEmojiInsert: { [weak self] emoji in
                self?.textDocumentProxy.insertText(emoji)
                HapticFeedback.keyTapped()
            },
            onDelete: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
                HapticFeedback.keyTapped()
            },
            onDismiss: { [weak self] in self?.closeEmoji() },
            availableWidth: size.width,
            availableHeight: size.height
        )
        let host = UIHostingController(rootView: picker)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        inputView.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: inputView.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: inputView.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: inputView.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: inputView.bottomAnchor),
        ])
        host.didMove(toParent: self)
        keyboard?.isHidden = true
        barView?.isHidden = true
        emojiHost = host
    }

    private func closeEmoji() {
        guard let host = emojiHost else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        emojiHost = nil
        EmojiRenderer.shared.purge()
        keyboard?.isHidden = false
        barView?.isHidden = false
    }

    // MARK: Host text

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // Stick: some hosts report the keyboard's own edits here, and clearing the
        // undo outright took it away the moment a correction was made. It goes only
        // when the corrected word has left the text.
        bridge?.dropStaleUndo()
        bridge?.hostTextChanged()
        bridge?.updateCapitalization()
        bridge?.refreshHostPolicy()
        myInfo.hostChanged()
        dictation.hostTextChanged()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        bridge?.refreshHostPolicy()
        bridge?.caretMoved()
        myInfo.hostChanged()
        dictation.hostTextChanged()
    }

    // MARK: Opening the app

    /// Keyboards have no `UIApplication.shared`; the responder chain still
    /// reaches one that can open a URL.
    private func openStickApp() {
        guard let url = URL(string: "stickdictation://") else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url)
                return
            }
            responder = current.next
        }
    }
}
