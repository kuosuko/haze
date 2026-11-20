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
@MainActor
final class EmojiRenderer {
    static let shared = EmojiRenderer()

    private static let glyphsPerFont = 100
    private let pointSize: CGFloat = 30
    private let scale = UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
    private let fontURL: URL? = {
        let descriptor = CTFontDescriptorCreateWithNameAndSize("AppleColorEmoji" as CFString, 30)
        return CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute) as? URL
    }()
    private var font: CTFont?
    private var drawnWithFont = 0
    private let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 160
        return cache
    }()

    var side: CGFloat { pointSize * 1.25 }

    func image(for emoji: String) -> UIImage? {
        if let cached = images.object(forKey: emoji as NSString) { return cached }
        guard let font = currentFont() else { return nil }
        let size = CGSize(width: side, height: side)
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
        images.setObject(image, forKey: emoji as NSString)
        return image
    }

    /// Lets go of the font and its glyph cache, e.g. when the picker closes.
    func purge() {
        font = nil
        drawnWithFont = 0
        images.removeAllObjects()
    }

    private func currentFont() -> CTFont? {
        if font == nil || drawnWithFont >= Self.glyphsPerFont {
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
