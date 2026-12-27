import SwiftUI
import UIKit

/// A keyboard that is one long pill: tap, talk, tap. Typing by hand is left
/// to the user's other keyboards, one 🌐 away.
final class PillKeyboardViewController: UIInputViewController {
    private static let height: CGFloat = 236

    private let dictation = PillDictation()
    private let place = KeyboardPlace()
    private var height: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        dictation.controller = self
        let host = UIHostingController(rootView: PillKeyboardView(model: dictation, place: place, keys: PillKeys(controller: self)))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        let height = host.view.heightAnchor.constraint(equalToConstant: Self.height)
        // The system's own height wins while the keyboard is coming in.
        height.priority = UILayoutPriority(999)
        self.height = height
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
        host.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Tells the app this step is done: the container opens only with Full Access.
        if SharedInbox.isAvailable, SharedInbox.read().keyboardSeenAt == nil {
            SharedInbox.update { $0.keyboardSeenAt = .now }
        }
        dictation.appear()
        // The digits for signing in need more room.
        height?.constant = dictation.code == nil ? Self.height : SignInKeys.height
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Loaded now so the first tap on the pill starts at once.
        dictation.mic.preload(in: view)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dictation.stop()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        dictation.hostTextChanged()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        dictation.hostTextChanged()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let needsGlobe = needsInputModeSwitchKey
        // iOS draws its own globe and dictation keys in the bottom corners.
        // Given (nearly) the whole screen width, they land on our bottom row.
        let width = view.window?.windowScene?.screen.bounds.width ?? .infinity
        let clearsCorners = !needsGlobe && view.bounds.width > width * 0.85
        guard place.needsGlobe != needsGlobe || place.clearsCorners != clearsCorners else { return }
        // After this layout pass: changing it inside would lay out again at once.
        DispatchQueue.main.async { [place] in
            place.needsGlobe = needsGlobe
            place.clearsCorners = clearsCorners
        }
    }
}

/// Where iOS put the keyboard, as far as the bottom row cares.
@MainActor
@Observable
final class KeyboardPlace {
    var needsGlobe = false
    var clearsCorners = false
}

/// The few keys that fix up what was dictated.
@MainActor
struct PillKeys {
    weak var controller: UIInputViewController?

    func type(_ text: String) { controller?.textDocumentProxy.insertText(text) }
    func space() { type(" ") }
    func enter() { type("\n") }
    func delete() { controller?.textDocumentProxy.deleteBackward() }
    func dismiss() { controller?.dismissKeyboard() }
    func nextKeyboard() { controller?.advanceToNextInputMode() }
}
