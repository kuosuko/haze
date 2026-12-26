import SwiftUI

/// Haze's sky: white clouds along the bottom, drawn in dithered dots. In the
/// pill they rise with the voice; in the app they fill the screen to a level,
/// with nothing painted between them (`drifting`).
struct CloudSea: View {
    enum Motion { case still, voice, passing, drifting }

    nonisolated static let sky = Color(red: 190 / 255, green: 211 / 255, blue: 234 / 255)
    nonisolated static let ink = Color(red: 20 / 255, green: 38 / 255, blue: 61 / 255)

    let motion: Motion
    let isPaused: Bool
    /// Loudness now, or how high the clouds stand when drifting, 0…1. Asked
    /// for on every frame rather than observed.
    let level: () -> Float

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painter: CloudPainter
    /// The clouds have sunk back down: nothing left to draw.
    @State private var settled = true

    /// `start` is how high they stand at first; from there they move to `level`.
    init(motion: Motion, dot: CGFloat = 2, from start: Float = 0, isPaused: Bool = false, level: @escaping () -> Float) {
        self.motion = motion
        self.isPaused = isPaused
        self.level = level
        _painter = State(initialValue: CloudPainter(dot: dot, height: start))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isPaused || motion == .still && settled)) { timeline in
            Canvas(opaque: motion != .drifting) { context, size in
                painter.advance(to: timeline.date, motion: motion, level: level(), drifts: !reduceMotion)
                guard let image = painter.image(size: size) else { return }
                context.draw(Image(decorative: image, scale: 1).interpolation(.none), in: CGRect(origin: .zero, size: size))
            }
        }
        .background(motion == .drifting ? .clear : Self.sky)
        .accessibilityHidden(true)
        .task(id: motion) {
            settled = false
            guard motion == .still else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { settled = true }
        }
    }
}

/// Moves the clouds and paints them, one white or sky-blue dot at a time.
@MainActor
final class CloudPainter {
    /// An 8 × 8 Bayer matrix: how bright a dot's place must be to turn white.
    static let thresholds: [Float] = [
        0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26,
        12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
        3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
        15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21,
    ].map { ($0 + 0.5) / 64 }
    // RGBA in memory, little endian.
    private static let white: UInt32 = 0xFFFF_FFFF
    private static let sky: UInt32 = 0xFFEA_D3BE
    private var motion = CloudSea.Motion.still
    private var height: Float
    /// Of `height`, per second. The big sea has weight: it gathers speed and slows.
    private var speed: Float = 0
    private var time: Float = 2
    /// Where the passing swell is, 0…1 across, a little beyond at both ends.
    private var swell: Float = -0.2
    private var last: Date?
    private let dot: CGFloat

    /// Shared by every big sea, so one can take over from another unseen.
    private static let epoch = Date.now

    init(dot: CGFloat, height: Float = 0) {
        self.dot = dot
        self.height = height
    }

    func advance(to now: Date, motion: CloudSea.Motion, level: Float, drifts: Bool) {
        // A long gap is a paused view, not a jump.
        let step = Float(min(max(last.map(now.timeIntervalSince) ?? 0, 0), 0.05))
        last = now
        if motion == .passing, self.motion != .passing { swell = -0.2 }
        self.motion = motion
        let goal: Float = switch motion {
        case .still: 0
        case .voice: 0.2 + 0.8 * min(max(level, 0), 1)
        case .passing: 0.08
        case .drifting: level
        }
        if motion == .drifting {
            // A spring without bounce: changing its mind midway never shows.
            let pull: Float = 7
            speed += (pull * pull * (goal - height) - 2 * pull * speed) * step
            height += speed * step
            if drifts { time = Float(now.timeIntervalSince(Self.epoch)) * 0.45 }
            return
        }
        // Up with the voice, down slower, so pauses between words don't flicker.
        height += (goal - height) * min(step * (goal > height ? 11 : 5), 1)
        guard drifts, motion != .still else { return }
        time += step * (0.6 + height * 2)
        swell += step * 0.75
        if swell > 1.2 { swell = -0.2 }
    }

    func image(size: CGSize) -> CGImage? {
        let columns = Int((size.width / dot).rounded()), rows = Int((size.height / dot).rounded())
        guard columns > 0, rows > 0 else { return nil }
        var dots = [UInt32](repeating: motion == .drifting ? 0 : Self.sky, count: columns * rows)
        let brightness = motion == .drifting ? 1 : 0.88 + 0.12 * height
        for column in 0..<columns {
            let layers = layers(at: Float(column) / Float(columns))
            // Nothing but sky above the highest bank.
            let highest = layers.map { $0.top - $0.softness }.min() ?? 0
            for row in min(max(Int(highest * Float(rows)), 0), rows)..<rows {
                let y = Float(row) / Float(rows)
                var light: Float = 0
                for layer in layers {
                    let depth = min(max((y - layer.top + layer.softness) / (layer.softness * 2), 0), 1)
                    light += depth * depth * (3 - 2 * depth) * layer.weight
                }
                light = min((light - 0.04) * 1.04, 1) * brightness
                if light > Self.thresholds[(row & 7) * 8 + (column & 7)] { dots[row * columns + column] = Self.white }
            }
        }
        guard let data = CGDataProvider(data: dots.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: (motion == .drifting ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private struct Layer {
        let top: Float
        let softness: Float
        let weight: Float
    }

    /// Three banks of cloud, the nearest the heaviest, at `x` 0…1.
    private func layers(at x: Float) -> [Layer] {
        var rise: Float = 1
        if motion == .voice {
            rise = min(pow(max(sin(.pi * x), 0), 0.7) * 1.05, 1)
        }
        return (0..<3).map { index in
            let i = Float(index)
            let drift = time * (1.3 + i * 0.6) * (index == 1 ? 1 : -1)
            let wave = sin(x * (7 + i * 3.4) + drift + i * 1.9)
            if motion == .drifting {
                // Risen high, they billow.
                let billow = min(max((height - 0.3) / 0.3, 0), 1)
                return Layer(top: 1 - height - wave * (0.022 + 0.023 * billow) + i * 0.012, softness: 0.05 + 0.03 * i + 0.04 * billow, weight: [0.5, 0.3, 0.2][index])
            }
            var top = 0.93 - rise * height * (0.6 - 0.1 * i) - wave * (0.03 + height * 0.27) * rise + (1 - rise) * 0.12
            if motion == .passing {
                let distance = (x - swell) / 0.17
                top -= 0.13 * exp(-distance * distance)
            }
            return Layer(top: top, softness: 0.13 + 0.09 * i + height * 0.1, weight: [0.5, 0.3, 0.2][index])
        }
    }
}
