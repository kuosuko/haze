import CoreText
import UIKit

/// Draws emoji into images through a private copy of Apple Color Emoji.
///
/// On iOS, CoreText keeps a decoded bitmap for every emoji glyph it has drawn
/// through a font, about 47 KB each, and never lets go while the font lives:
/// drawing all ~1,900 emoji through the system font added 90 MB (measured in
/// the simulator), and a keyboard is stopped at around 60 MB. The cache
/// belongs to the font object, so this loads its own copy from the font
/// file and replaces it every `glyphsPerFont` emoji; the whole set then costs
/// about 3 MB. Drawn images are kept in a small cache for scrolling back.
///
/// Drawing happens on a background queue: one emoji takes 0.4–2 ms and the
/// odd one far longer (a cold read of the 190 MB font file), and the strip
/// needs four per column, so drawing in `cellForItemAt` stuttered the scroll.
final class EmojiRenderer: @unchecked Sendable {
    static let shared = EmojiRenderer()

    private static let glyphsPerFont = 100
    /// Glyph size. Set by the strip from its row height; changing it drops
    /// the drawn images, which were drawn at the old size.
    var pointSize: CGFloat {
        get { lock.withLock { size } }
        set {
            let changed = lock.withLock { () -> Bool in
                guard abs(newValue - size) > 0.5 else { return false }
                size = newValue
                return true
            }
            if changed { purge() }
        }
    }
    private let lock = NSLock()
    private var size: CGFloat = 30
    private let scale: CGFloat
    private let fontURL: URL? = {
        let descriptor = CTFontDescriptorCreateWithNameAndSize("AppleColorEmoji" as CFString, 30)
        return CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute) as? URL
    }()
    /// Font state, touched only on `queue`.
    private var font: CTFont?
    private var drawnWithFont = 0
    private let queue = DispatchQueue(label: "stick.emoji.render", qos: .userInitiated)
    /// NSCache is thread-safe. Capped by bytes, not count: an image is
    /// 50 KB at 30 pt and three times that at the wide layout's size. 12 MB
    /// holds a couple of screens either side of the visible one.
    private let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 12_000_000
        return cache
    }()

    private init() {
        let current = UITraitCollection.current.displayScale
        scale = current > 0 ? current : 3
    }

    var side: CGFloat { pointSize * 1.25 }

    /// A drawn image if there is one, without drawing.
    func cachedImage(for emoji: String) -> UIImage? {
        images.object(forKey: emoji as NSString)
    }

    /// The image, drawn now if need be. For a handful of emoji (the search row).
    func image(for emoji: String) -> UIImage? {
        if let cached = cachedImage(for: emoji) { return cached }
        return queue.sync { draw(emoji) }
    }

    /// Draws `emoji` in the background and hands the image back on the main thread.
    func image(for emoji: String, completion: @escaping @MainActor (UIImage?) -> Void) {
        if let cached = cachedImage(for: emoji) {
            MainActor.assumeIsolated { completion(cached) }
            return
        }
        queue.async { [self] in
            let image = cachedImage(for: emoji) ?? draw(emoji)
            DispatchQueue.main.async { completion(image) }
        }
    }

    /// Draws ahead of the scroll, so cells find their images ready.
    func prefetch(_ emojis: [String]) {
        queue.async { [self] in
            for emoji in emojis where cachedImage(for: emoji) == nil {
                _ = draw(emoji)
            }
        }
    }

    /// Lets go of the font and its glyph cache, e.g. when the picker closes.
    func purge() {
        images.removeAllObjects()
        queue.async { [self] in
            font = nil
            drawnWithFont = 0
            images.removeAllObjects()
        }
    }

    /// On `queue` only.
    private func draw(_ emoji: String) -> UIImage? {
        guard let font = currentFont() else { return nil }
        let size = CGSize(width: side, height: side)
        let key = emoji as NSString
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: emoji, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            // CoreText draws upward from the baseline; UIKit's context is flipped.
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            cg.textPosition = CGPoint(x: (size.width - bounds.width) / 2 - bounds.minX,
                                      y: (size.height - bounds.height) / 2 - bounds.minY)
            CTLineDraw(line, cg)
        }
        // Drawn at a size since replaced: hand it back but don't keep it.
        if abs(CTFontGetSize(font) - pointSize) < 0.5 {
            let pixels = Int(size.width * scale) * Int(size.height * scale)
            images.setObject(image, forKey: key, cost: pixels * 4)
        }
        return image
    }

    private func currentFont() -> CTFont? {
        if font == nil || drawnWithFont >= Self.glyphsPerFont || abs(CTFontGetSize(font!) - pointSize) > 0.5 {
            font = makeFont()
            drawnWithFont = 0
        }
        drawnWithFont += 1
        return font
    }

    private func makeFont() -> CTFont? {
        if let fontURL, let provider = CGDataProvider(url: fontURL as CFURL), let cgFont = CGFont(provider) {
            return CTFontCreateWithGraphicsFont(cgFont, pointSize, nil, nil)
        }
        // No file to load: the shared font still draws, it just keeps its cache.
        return CTFontCreateWithName("AppleColorEmoji" as CFString, pointSize, nil)
    }
}
