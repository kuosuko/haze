// From Dictus's KeyboardRootView.swift: only what a tap on the suggestion bar
// does. The toolbar, dictation, emoji and panels stayed behind.
import UIKit

@MainActor
final class SuggestionTaps {
    let suggestionState: SuggestionState
    weak var bridge: DictusKeyboardBridge?

    init(suggestionState: SuggestionState, bridge: DictusKeyboardBridge?) {
        self.suggestionState = suggestionState
        self.bridge = bridge
    }

    func handleSuggestionTap(index: Int) {
        guard index < suggestionState.suggestions.count else { return }
        let suggestion = suggestionState.suggestions[index]
        guard let proxy = bridge?.controller?.textDocumentProxy else { return }

        // Swipe alternatives (Stick): swap the swiped word in place; the one it
        // replaced becomes an alternative.
        if suggestionState.mode == .swipeAlternatives, let typed = suggestionState.swiped {
            // The typed word itself: it is already in the text.
            if suggestion == typed { return }
            if bridge?.replaceSwiped(typed, with: suggestion) == true {
                let others = [typed] + suggestionState.suggestions.filter { $0 != suggestion && $0 != typed }
                suggestionState.showSwipeAlternatives(typed: suggestion, alternatives: Array(others.prefix(3)))
            } else {
                suggestionState.clear()
            }
            HapticFeedback.keyTapped()
            return
        }

        // Prediction mode: insert word + trailing space, bypass autocorrect, chain predictions.
        if suggestionState.mode == .predictions {
            bridge?.handlePredictionTap(word: suggestion)
            HapticFeedback.keyTapped()
            return
        }

        // Undo mode: tap index 0 = revert autocorrect, tap 1-2 = accept completion/prediction
        if suggestionState.mode == .undoAvailable {
            if index == 0, let undo = suggestionState.pendingUndo {
                performUndo(undo: undo, proxy: proxy)
                suggestionState.pendingUndo = nil
                suggestionState.clear()
            } else {
                applyUndoModeSuggestion(suggestion, proxy: proxy)
            }
            HapticFeedback.keyTapped()
            return
        }

        if suggestionState.mode == .corrections {
            if index == 0 {
                keepTypedWord(proxy: proxy, rowWord: suggestion)
                // #548: reported, but deliberately NOT treated as a settling boundary.
                // Adding `noteBoundaryInserted` here would change when suspicion
                // clears, which is behaviour, and #548 is only about what the detector
                // is told. Which sites should settle is a separate question.
                let mirrorBefore = bridge?.mirrorLength() ?? 0
                proxy.insertText(" ")
                bridge?.observeMirror(before: mirrorBefore, inserted: 1)
            } else {
                replaceCurrentWord(
                    proxy: proxy,
                    currentWord: suggestionState.currentWord,
                    replacement: suggestion,
                    addSpace: true
                )
            }
            suggestionState.pendingUndo = nil
            suggestionState.clear()
            HapticFeedback.keyTapped()
            return
        }

        let addSpace = suggestionState.mode == .completions
        replaceCurrentWord(
            proxy: proxy,
            currentWord: suggestionState.currentWord,
            replacement: suggestion,
            addSpace: addSpace
        )

        suggestionState.pendingUndo = nil
        suggestionState.clear()
        HapticFeedback.keyTapped()
    }

    /// Applies a tap on slot 1-2 of the undo bar (#335).
    ///
    /// WHY this is not a plain prediction tap: `.undoAvailable` only says an undo
    /// chip is showing in slot 0. Slots 1-2 hold predictions when the cursor is
    /// after a space, but completions of the word IN PROGRESS when the user has
    /// started typing again — and inserting one of those glued the suggestion to
    /// the partial word ("concerne" + "concerné" -> "concerneconcerné").
    /// The live document decides, not the mode: see SuggestionTapRouting.
    private func applyUndoModeSuggestion(_ suggestion: String, proxy: UITextDocumentProxy) {
        switch SuggestionTapRouting.decide(
            context: proxy.documentContextBeforeInput,
            currentWord: suggestionState.currentWord
        ) {
        case .insert:
            // Cursor is on a boundary: a prediction lands here, insert + space,
            // and let the bridge chain the next predictions. Unchanged behavior.
            suggestionState.pendingUndo = nil
            bridge?.handlePredictionTap(word: suggestion)

        case .replace(let deleteCount):
            applyReplacement(
                proxy: proxy,
                deleteCount: deleteCount,
                replacement: suggestion,
                addSpace: true
            )
            suggestionState.pendingUndo = nil
            suggestionState.clear()

        case .abort(let reason):
            // Stale `currentWord` mid-word: inserting here would reproduce the
            // very bug this fixes. Swallow the tap — the bar refreshes on the
            // next keystroke (same outcome as replaceCurrentWord, #191).
            logReplacementAborted(proxy: proxy, word: suggestionState.currentWord, reason: reason)
        }
    }

    /// Reverts an autocorrection, preserving any characters typed after the correction.
    private func performUndo(undo: AutocorrectState, proxy: UITextDocumentProxy) {
        guard let context = proxy.documentContextBeforeInput else { return }

        // Try to find the corrected word with trailing space first, then without
        // (user may have deleted the space but the word is still intact).
        let correctedWithSpace = undo.correctedWord + " "
        let range: Range<String.Index>
        let matchedWithSpace: Bool

        if undo.insertedSpace, let r = context.range(of: correctedWithSpace, options: .backwards) {
            range = r
            matchedWithSpace = true
        } else if let r = context.range(of: undo.correctedWord, options: .backwards) {
            range = r
            matchedWithSpace = false
        } else {
            return
        }

        let afterCorrection = String(context[range.upperBound...])
        let matchLength = matchedWithSpace ? correctedWithSpace.count : undo.correctedWord.count
        let deleteCount = matchLength + afterCorrection.count

        // #548: `deleteCount` is measured off `context`, the mirror read at the top of
        // this function, so it can never exceed the mirror's length and a healthy undo
        // is consistent by construction.
        let mirrorBefore = bridge?.mirrorLength() ?? 0
        for _ in 0..<deleteCount {
            proxy.deleteBackward()
        }

        proxy.insertText(undo.originalWord)
        if matchedWithSpace {
            proxy.insertText(" ")
        }
        proxy.insertText(afterCorrection)
        bridge?.observeMirror(
            before: mirrorBefore,
            deleted: deleteCount,
            inserted: undo.originalWord.count + (matchedWithSpace ? 1 : 0) + afterCorrection.count
        )

        // A refusal, but nothing is learned on the tap (#872). The restored word is
        // often itself a typo the user fixes next (`crayin` → `crayim`), and learning
        // it here made the typo permanent. The memory learns the word the user ends
        // up committing at this place: the restored one if they move on past it,
        // their edit otherwise. Still one refusal, not two (#287 decision 4).
        guard let memory = bridge?.rejectionMemory else { return }
        memory.correctionUndone(prefix: context[..<range.lowerBound], original: undo.originalWord)
        // A host without a document identifier keeps no memory, so nothing could be
        // learned later: learn on the tap there, as before #872.
        if !memory.remembersRefusals {
            UserDictionary.shared.learn(undo.originalWord)
        }
    }

    /// The user tapped the word they typed, quoted in slot 0 of the corrections row:
    /// the correction is refused before it is made, and the word is learned at once,
    /// as on Apple's keyboard (#872). Unlike Undo there is no restored typo to fix
    /// afterwards, since the word is exactly what the user typed and chose.
    private func keepTypedWord(proxy: UITextDocumentProxy, rowWord: String) {
        guard let (prefix, word) = AutocorrectRejectionMemory.wordAtCursor(
            context: proxy.documentContextBeforeInput
        ) else { return }
        guard bridge?.rejectionMemory?.typedWordKept(prefix: prefix, word: word, rowWord: rowWord) == true
        else { return }
        UserDictionary.shared.learn(word)
    }

    /// Replaces the word currently being typed with a replacement string.
    ///
    /// Boundary-safe (#191): `currentWord` comes from SuggestionState's async
    /// update and can be stale when the user typed fast between the suggestion
    /// computation and the tap. Deleting a blind `currentWord.count` characters
    /// could then eat into the preceding word. Validate against the live
    /// context first; on mismatch, do nothing destructive — the suggestion bar
    /// refreshes on the next keystroke.
    private func replaceCurrentWord(
        proxy: UITextDocumentProxy,
        currentWord: String,
        replacement: String,
        addSpace: Bool
    ) {
        switch AutocorrectReplacement.check(
            context: proxy.documentContextBeforeInput,
            word: currentWord
        ) {
        case .ok(let deleteCount):
            applyReplacement(
                proxy: proxy,
                deleteCount: deleteCount,
                replacement: replacement,
                addSpace: addSpace
            )
        case .failed(let reason):
            logReplacementAborted(proxy: proxy, word: currentWord, reason: reason)
        }
    }

    /// Executes a validated replacement: deletes exactly `deleteCount` graphemes,
    /// then inserts. Only ever called with a count that a boundary check produced.
    ///
    /// Still a blind loop, deliberately (#530). The count comes from
    /// AutocorrectReplacement.check, which reads the proxy — the only source of
    /// truth an extension has, and so unable to catch itself lying. Clamping the
    /// loop on a word boundary was tried and is dead code by construction; see
    /// `WordBoundaryDelete`. #530's diagnostic round must not perturb what it
    /// measures, so this site behaves exactly as it does on develop.
    private func applyReplacement(
        proxy: UITextDocumentProxy,
        deleteCount: Int,
        replacement: String,
        addSpace: Bool
    ) {
        // #548: both callers derive `deleteCount` from AutocorrectReplacement.check
        // over the live mirror, so it is never larger than the mirror holds.
        let mirrorBefore = bridge?.mirrorLength() ?? 0
        for _ in 0..<deleteCount {
            proxy.deleteBackward()
        }
        proxy.insertText(replacement)
        if addSpace {
            proxy.insertText(" ")
        }
        bridge?.observeMirror(
            before: mirrorBefore,
            deleted: deleteCount,
            inserted: replacement.count + (addSpace ? 1 : 0)
        )
    }

    /// Logs a replacement the boundary check refused (#191). Debug builds only.
    private func logReplacementAborted(proxy: UITextDocumentProxy, word: String, reason: String) {}
}
