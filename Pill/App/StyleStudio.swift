import Foundation
import Observation

/// Makes a way of writing out of a wish ("like an emperor in a costume
/// drama"): Luna words it, and an example shows how it comes out. Whatever is
/// not right yet is one more wish.
@MainActor
@Observable
final class StyleStudio {
    enum Step: Equatable {
        case resting
        /// Finding a name and the words for it.
        case wording
        /// Saying the example that way.
        case trying
        case failed
    }

    private(set) var step = Step.resting
    var style: WritingStyle
    var wish = ""
    var example = String(localized: "媽，我今天晚上會晚一點回家，不用等我吃飯。")
    /// The example in the voice of `style`; nil once either has been changed by hand.
    var said: String? { heard?.request == style.request && heard?.example == example ? heard?.text : nil }
    private var heard: Heard?
    /// The version before the last wish, in case that one was better.
    private(set) var previous: Version?

    struct Version: Equatable {
        let style: WritingStyle
        fileprivate let heard: Heard?
    }

    fileprivate struct Heard: Equatable {
        let request: String
        let example: String
        let text: String
    }

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let rewriters: [any TextRewriter]
    @ObservationIgnored private let writing = Spoken.current

    var isBusy: Bool { step == .wording || step == .trying }
    /// It takes ChatGPT, or Apple Intelligence.
    var canHelp: Bool { !rewriters.isEmpty }
    var hasDraft: Bool { !style.request.isEmpty }

    init(style: WritingStyle, rewriters: [any TextRewriter]) {
        self.style = style
        self.rewriters = rewriters
    }

    /// Words the wish, or changes the draft by it, and says the example.
    func grant() {
        let wish = wish.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wish.isEmpty, !isBusy else { return }
        step = .wording
        let before = Version(style: style, heard: heard)
        work = Task {
            let worded = await worded(wish)
            guard !Task.isCancelled else { return }
            guard let worded else { return step = .failed }
            previous = hasDraft ? before : nil
            style = worded
            self.wish = ""
            await sayExample()
        }
    }

    func tryOut() {
        guard hasDraft, !isBusy else { return }
        work = Task { await sayExample() }
    }

    func goBack() {
        guard let previous, !isBusy else { return }
        style = previous.style
        heard = previous.heard
        self.previous = nil
        step = .resting
    }

    func stop() {
        work?.cancel()
        step = .resting
    }

    private func sayExample() async {
        step = .trying
        heard = nil
        let request = style.tidied.request, example = example
        // The keyboard's own way of doing it, so what is shown is what will be typed.
        let result = await Polish.run(example, style: .tone(request), spellings: [],
                                      traditionalChinese: writing.writesTraditional, through: rewriters)
        guard !Task.isCancelled else { return }
        if result.polished { heard = Heard(request: style.request, example: example, text: writing.written(result.text)) }
        step = result.polished ? .resting : .failed
    }

    private func worded(_ wish: String) async -> WritingStyle? {
        for rewriter in rewriters {
            guard let answer = try? await rewriter.rewrite(system: Self.instructions, user: Self.message(wish, draft: hasDraft ? style : nil)),
                  let draft = Self.draft(from: answer) else { continue }
            return WritingStyle(id: style.id, name: writing.written(draft.name), request: writing.written(draft.request)).tidied
        }
        return nil
    }

    // MARK: What Luna is told

    private struct Draft: Codable {
        let name: String
        let request: String
    }

    private static let instructions = """
        Someone is making a way of writing for Haze, a voice keyboard: whatever they dictate gets rewritten that way \
        before it is typed. They tell you in a few words what they want. Reply with JSON only: {"name": "...", "request": "..."}

        - name: what to call it in a small menu, at most 6 Chinese characters or 14 letters. No quotes, no emoji.
        - request: what to tell the model that does the rewriting, in one to three short sentences. Be concrete: the \
        tone, the choice of words, turns of phrase that give it away, how sentences are built, how far to go. Only about \
        how things are said. Never make up what the messages will be about, and never ask for facts to be added or dropped.
        - Write both in the language they used, plainly enough for them to change it by hand.
        - When there is a current version, change it only as far as they ask, and keep the name if it still fits.
        """

    private static func message(_ wish: String, draft: WritingStyle?) -> String {
        guard let draft, let data = try? JSONEncoder().encode(Draft(name: draft.name, request: draft.request)) else { return "They want: \(wish)" }
        return "Current version: \(String(decoding: data, as: UTF8.self))\nThey want it changed: \(wish)"
    }

    /// The JSON in an answer, whatever was put around it.
    private static func draft(from answer: String) -> Draft? {
        guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end,
              let draft = try? JSONDecoder().decode(Draft.self, from: Data(answer[start...end].utf8)),
              WritingStyle(id: "", name: draft.name, request: draft.request).isComplete else { return nil }
        return draft
    }

    #if DEBUG
    func pose(_ step: Step, said: String? = nil, before: WritingStyle? = nil) {
        self.step = step
        heard = said.map { Heard(request: style.request, example: example, text: $0) }
        previous = before.map { Version(style: $0, heard: nil) }
    }
    #endif
}
