// Swipe typing: which words a finger's path across the letter keys spells.
//
// Ported from FlorisBoard's StatisticalGlideTypingClassifier
// (https://github.com/florisboard/florisboard, Apache License 2.0,
// © The FlorisBoard Contributors), itself after Étienne Desticourt's write-up
// in AnySoftKeyboard PR #1870. Each candidate word gets an "ideal" path through
// the centres of its letters; the user's path is compared with it by shape
// (both scaled to a unit box) and by location (on the keyboard), and the two
// Gaussian likelihoods are weighed with the word's frequency.
//
// Changes from the original: the path is resampled to exactly `samples`
// points (the original could drift by one), the frequency prior is a log
// scale computed here from raw counts, scores are summed log-likelihoods with
// tuned weights, and a third measure checks the word's letters are passed in
// order. Pure Foundation and CoreGraphics so it can be tested off device.
import CoreGraphics
import Foundation

struct SwipeDecoder: Sendable {
    /// Points a path is resampled to: the comparison's resolution.
    static let samples = 200
    /// Spread of shape distances between two paths of the same word, for paths
    /// scaled to a unit box (so independent of key size).
    static let shapeSD = 22.08
    /// Spread of location distances between two paths of the same word, in key radii.
    static let locationSD = 0.5109
    /// A word whose ideal path is this many key radii longer or shorter than
    /// the user's is not considered.
    static let lengthTolerance = 8.42
    /// Weights of the three measures against each other, tuned on synthetic
    /// swipes of the 3,000 most common words and a spread of rarer ones (top-1
    /// about 87-94% and 77-84%; scratch harness, not in the repo). FlorisBoard
    /// multiplied its likelihoods by AOSP's 0-255 frequencies, which rate few
    /// words low; over this word list that let "store" beat a clean "swipe".
    static let geometryWeight = 4.0
    static let priorStrength = 0.5
    /// Not in FlorisBoard: every letter's key must be passed, in order. Its
    /// measures alone read a clean swipe of "swipe" as "stripe", which needs
    /// t before r. A pass within `nearRadii` key radii counts; only what lies
    /// beyond `alignmentSlack` radii is charged, so a corner the finger cuts
    /// costs nothing and a letter it skips or reaches out of order does.
    static let nearRadii = 1.0
    static let alignmentSlack = 0.8
    static let alignmentSD = 0.5

    struct Word: Sendable {
        let text: String
        /// 1 for the rarest word in the list, 255 for the most common.
        let weight: Double
    }

    private let keys: [Character: CGRect]
    private let radius: Double
    /// Words by their first and last letter.
    private let byEnds: [String: [Word]]

    /// `words` are lowercase, with raw frequency counts; `keys` are the letter
    /// keys' frames in the same coordinates as the paths to decode.
    init(words: [(String, Int)], keys: [Character: CGRect]) {
        self.keys = keys
        let first = keys.values.first ?? .zero
        radius = Double(max(1, min(first.width, first.height)))

        let logs = words.map { log(Double(max($0.1, 1))) }
        let low = logs.min() ?? 0
        let span = max((logs.max() ?? 1) - low, 1e-9)
        var index: [String: [Word]] = [:]
        for ((text, _), value) in zip(words, logs) {
            guard text.count >= 2, let a = text.first, let z = text.last,
                  keys[a] != nil, keys[z] != nil else { continue }
            index[String([a, z]), default: []].append(Word(text: text, weight: 1 + 254 * (value - low) / span))
        }
        byEnds = index
    }

    /// The likeliest words for `path`, best first.
    func decode(_ path: [CGPoint], limit: Int = 4) -> [String] {
        guard path.count >= 2, !keys.isEmpty else { return [] }
        let userLength = Self.length(path)
        let user = Self.resample(path, to: Self.samples)
        let userShape = Self.normalized(user)

        var best: [(text: String, score: Double)] = []
        for word in candidates(for: path) {
            let missed = misalignment(word.text, user) / (Self.alignmentSD * Self.alignmentSD)
            for ideal in idealPaths(word.text) {
                guard abs(Self.length(ideal) - userLength) < Self.lengthTolerance * radius else { continue }
                let sampled = Self.resample(ideal, to: Self.samples)
                let shape = Self.shapeDistance(Self.normalized(sampled), userShape)
                let location = Self.locationDistance(sampled, user)
                // Log-likelihoods, so tiny probabilities don't underflow to zero.
                let score = Self.geometryWeight * (Self.logGaussian(shape, sd: Self.shapeSD)
                    + Self.logGaussian(location, sd: Self.locationSD * radius))
                    + Self.priorStrength * log(word.weight)
                    - 0.5 * missed
                if let at = best.firstIndex(where: { $0.text == word.text }) {
                    if best[at].score >= score { continue }
                    best.remove(at: at)
                }
                best.append((word.text, score))
                best.sort { $0.score > $1.score }
                if best.count > limit { best.removeLast() }
            }
        }
        return best.map(\.text)
    }

    /// How far the path stays from `word`'s keys, taken in order: for each
    /// letter, the path's first close pass by its key after the previous
    /// letter's; summed squares, in key radii. A letter the path never
    /// comes near costs its nearest distance and doesn't move the cursor.
    func misalignment(_ word: String, _ path: [CGPoint]) -> Double {
        var cursor = 0
        var total = 0.0
        var previous: Character?
        for letter in word where letter != previous {
            previous = letter
            guard let key = keys[letter] else { continue }
            let centre = CGPoint(x: key.midX, y: key.midY)
            let near = Self.nearRadii * radius
            var hit: Int?
            for j in cursor..<path.count where Self.distance(path[j], centre) < near {
                hit = j
                break
            }
            if var j = hit {
                // Slide to where the path comes closest on this pass.
                while j + 1 < path.count, Self.distance(path[j + 1], centre) <= Self.distance(path[j], centre) { j += 1 }
                let d = max(0, Self.distance(path[j], centre) / radius - Self.alignmentSlack)
                total += d * d
                cursor = j
            } else {
                let d = path[cursor...].map { Self.distance($0, centre) }.min() ?? 0
                let excess = max(0, d / radius - Self.alignmentSlack)
                total += excess * excess
            }
        }
        return total
    }

    /// Words starting at one of the two keys nearest the path's start and
    /// ending at one of the two nearest its end.
    private func candidates(for path: [CGPoint]) -> [Word] {
        guard let start = path.first, let end = path.last else { return [] }
        var list: [Word] = []
        for a in nearestKeys(to: start, count: 2) {
            for z in nearestKeys(to: end, count: 2) {
                list += byEnds[String([a, z])] ?? []
            }
        }
        return list
    }

    private func nearestKeys(to point: CGPoint, count: Int) -> [Character] {
        keys.map { ($0.key, Self.distance(point, CGPoint(x: $0.value.midX, y: $0.value.midY))) }
            .sorted { $0.1 < $1.1 }
            .prefix(count)
            .map(\.0)
    }

    /// The path through the centres of `word`'s keys; for a doubled letter
    /// ("pool"), also one with a small loop on that key, so "pool" and "pol"
    /// can differ.
    func idealPaths(_ word: String) -> [[CGPoint]] {
        var plain: [CGPoint] = []
        var looped: [CGPoint] = []
        var previous: Character?
        for letter in word {
            guard let key = keys[letter] else { continue }
            let centre = CGPoint(x: key.midX, y: key.midY)
            if letter == previous {
                let dx = key.width / 4, dy = key.height / 4
                looped += [
                    CGPoint(x: centre.x + dx, y: centre.y + dy),
                    CGPoint(x: centre.x + dx, y: centre.y - dy),
                    CGPoint(x: centre.x - dx, y: centre.y - dy),
                    CGPoint(x: centre.x - dx, y: centre.y + dy),
                ]
            } else {
                looped.append(centre)
            }
            plain.append(centre)
            previous = letter
        }
        return looped.count == plain.count ? [plain] : [plain, looped]
    }

    // MARK: Geometry

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        Double(hypot(a.x - b.x, a.y - b.y))
    }

    static func length(_ path: [CGPoint]) -> Double {
        zip(path, path.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// `count` points evenly spaced along `path`, first and last included.
    static func resample(_ path: [CGPoint], to count: Int) -> [CGPoint] {
        guard let first = path.first else { return [] }
        let total = length(path)
        guard total > 0, path.count > 1 else { return Array(repeating: first, count: count) }
        let step = total / Double(count - 1)
        var result = [first]
        var segment = 0
        var walked = 0.0 // along the path, up to the start of `segment`
        for i in 1..<count {
            let target = Double(i) * step
            while segment < path.count - 2, walked + distance(path[segment], path[segment + 1]) < target {
                walked += distance(path[segment], path[segment + 1])
                segment += 1
            }
            let a = path[segment], b = path[segment + 1]
            let piece = distance(a, b)
            let t = piece > 0 ? min(max((target - walked) / piece, 0), 1) : 0
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }

    /// Scaled so the longer side of its bounding box is 1, centred on the origin.
    static func normalized(_ path: [CGPoint]) -> [CGPoint] {
        let xs = path.map(\.x), ys = path.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return path }
        let side = max(maxX - minX, maxY - minY, 0.00001)
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        return path.map { CGPoint(x: ($0.x - cx) / side, y: ($0.y - cy) / side) }
    }

    static func shapeDistance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        zip(a, b).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// Mean Manhattan distance between matching points, halved.
    static func locationDistance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        let total = zip(a, b).reduce(0.0) { $0 + Double(abs($1.0.x - $1.1.x) + abs($1.0.y - $1.1.y)) }
        return total / Double(max(a.count, 1)) / 2
    }

    static func logGaussian(_ value: Double, sd: Double) -> Double {
        -log(sd * (2 * Double.pi).squareRoot()) - 0.5 * (value / sd) * (value / sd)
    }
}
