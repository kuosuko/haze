import CoreGraphics
import Foundation

/// Swipe typing's word list and decoding, off the main thread. The list is
/// the keyboard's English frequency list (40,000 words, already in the
/// bundle for suggestions), read once per process on the first swipe.
final class SwipeTyping: @unchecked Sendable {
    static let shared = SwipeTyping()

    /// Everything below is touched on this queue only.
    private let queue = DispatchQueue(label: "stick.swipe-typing", qos: .userInitiated)
    private var words: [(String, Int)]?
    private var decoder: SwipeDecoder?
    private var decoderKeys: [Character: CGRect] = [:]
    private var decoderLearned: Set<String> = []
    /// Words the user taught the keyboard rank like a fairly common word.
    private static let learnedCount = 2_000_000

    private init() {}

    /// Starts reading the word list, so the first swipe doesn't wait for it.
    func prepare() {
        queue.async { _ = self.wordList() }
    }

    /// The likeliest words for `path`, best first, on the main queue.
    /// `learned` are the user dictionary's words, lowercase.
    func decode(_ path: [CGPoint], keys: [Character: CGRect], learned: Set<String>,
                completion: @escaping @MainActor ([String]) -> Void) {
        queue.async {
            if self.decoder == nil || keys != self.decoderKeys || learned != self.decoderLearned {
                var words = self.wordList()
                let known = Set(words.map(\.0))
                words += learned.subtracting(known).map { ($0, Self.learnedCount) }
                self.decoder = SwipeDecoder(words: words, keys: keys)
                self.decoderKeys = keys
                self.decoderLearned = learned
            }
            let words = self.decoder?.decode(path, limit: 4) ?? []
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(words) } }
        }
    }

    private func wordList() -> [(String, Int)] {
        if let words { return words }
        var counts: [String: Int] = [:]
        if let url = Bundle.main.url(forResource: "en_frequency", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            counts = decoded
        }
        // Contractions the list lacks, spelled without the apostrophe like
        // the rest; `Self.written` puts it back.
        for word in Self.contractions.keys where counts[word] == nil {
            counts[word] = 1_000_000
        }
        let list = counts.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
        words = list
        return list
    }

    // MARK: Writing a decoded word

    /// Words the list keeps without their apostrophe, and how to write them.
    static let contractions: [String: String] = [
        "dont": "don't", "cant": "can't", "wont": "won't", "isnt": "isn't",
        "arent": "aren't", "wasnt": "wasn't", "werent": "weren't", "didnt": "didn't",
        "doesnt": "doesn't", "havent": "haven't", "hasnt": "hasn't", "hadnt": "hadn't",
        "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't",
        "mustnt": "mustn't", "neednt": "needn't", "aint": "ain't",
        "im": "I'm", "ive": "I've", "youre": "you're", "youve": "you've",
        "youll": "you'll", "youd": "you'd", "theyre": "they're", "theyve": "they've",
        "theyll": "they'll", "theyd": "they'd", "weve": "we've", "thats": "that's",
        "whats": "what's", "theres": "there's", "heres": "here's", "wheres": "where's",
        "whos": "who's", "hows": "how's", "shes": "she's", "hes": "he's", "itll": "it'll",
    ]

    /// Real words that are also a contraction without its apostrophe: typed
    /// as they are, with the contraction among the alternatives.
    static let ambiguous: [String: String] = [
        "ill": "I'll", "id": "I'd", "its": "it's", "lets": "let's", "were": "we're",
        "well": "we'll", "shell": "she'll", "hell": "he'll", "wed": "we'd", "shed": "she'd",
    ]

    /// The decoded words as they should be written: contractions with their
    /// apostrophe, and each ambiguous word followed by its contraction.
    /// Best first, no duplicates.
    static func written(_ decoded: [String]) -> [String] {
        var list: [String] = []
        for word in decoded {
            if let contraction = contractions[word] {
                list.append(contraction)
            } else {
                list.append(word)
                if let contraction = ambiguous[word] { list.append(contraction) }
            }
        }
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    /// `word` in the case the keyboard is in: first letter up after shift,
    /// all of it in caps lock.
    static func cased(_ word: String, shifted: Bool, capsLock: Bool) -> String {
        if capsLock { return word.uppercased() }
        guard shifted, let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }

    /// Whether a swiped word needs a space before it: not at the start of
    /// the text, after a space or line break, or right after an opening
    /// bracket or quote.
    static func needsLeadingSpace(after context: String) -> Bool {
        guard let last = context.last else { return false }
        if last.isWhitespace || last.isNewline { return false }
        return !"([{\"'“‘«¿¡/@#-".contains(last)
    }
}
