// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(CoreText)
import CoreText
#endif

/// A CSS font shorthand, such as `italic bold 14px "Helvetica Neue", sans-serif`,
/// reduced to what text measurement needs.
public struct CSSFont: Hashable, Sendable {
    /// The size in points (CSS pixels), 12 when the shorthand names none.
    public var size: Double
    /// Whether the weight is bold: `bold`, `bolder` or 600 and above.
    public var bold: Bool
    /// Whether the style is `italic` or `oblique`.
    public var italic: Bool
    /// The first family, without quotes; `sans-serif` when the shorthand names none.
    public var family: String

    public init(size: Double = 12, bold: Bool = false, italic: Bool = false, family: String = "sans-serif") {
        self.size = size
        self.bold = bold
        self.italic = italic
        self.family = family
    }

    /// Parses `[style] [variant] [weight] <size>px[/line-height] family[, family…]`.
    /// Sizes are clamped to 1,000.
    public init(parsing css: String) {
        self.init()
        let tokens = css.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var familyStart = tokens.count
        for (index, token) in tokens.enumerated() {
            let lower = token.lowercased()
            let sizePart = lower.split(separator: "/").first.map(String.init) ?? lower
            if sizePart.hasSuffix("px"), let value = Double(sizePart.dropLast(2)), value.isFinite, value > 0 {
                size = min(value, 1_000)
                familyStart = index + 1
                break
            }
            if lower == "bold" || lower == "bolder" || (Int(lower).map { $0 >= 600 } ?? false) { bold = true }
            if lower == "italic" || lower == "oblique" { italic = true }
        }
        let rest = tokens[min(familyStart, tokens.count)...].joined(separator: " ")
        let first = rest.split(separator: ",").first.map(String.init) ?? ""
        let name = first.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        family = name.isEmpty ? "sans-serif" : name
    }

    /// Whether the family is a generic or system family rather than a font name.
    public var isGenericFamily: Bool {
        ["sans-serif", "serif", "monospace", "system-ui", "-apple-system", "blinkmacsystemfont", "ui-sans-serif",
         "ui-serif", "ui-monospace", "initial", "inherit"].contains(family.lowercased())
    }

    /// Whether the family means a monospaced font.
    public var isMonospaced: Bool {
        let lower = family.lowercased()
        return lower.contains("mono") || lower.contains("courier") || lower.contains("consol") || lower == "menlo"
    }
}

#if canImport(CoreText)
/// Measures text with CoreText for the `__measureText` host function of
/// ``WebDOM``.
///
/// A measurer resolves each CSS font to a `CTFont` once and caches it. Engines
/// that draw with bundled fonts pass a resolver that picks those fonts, so
/// text measured for layout fits the text drawn.
public final class WebTextMeasurer: @unchecked Sendable {
    /// A measurer with the system fonts: the system UI font for generic
    /// families, the monospaced system font for monospaced ones, and fonts by
    /// name otherwise.
    public static let system = WebTextMeasurer()

    private let resolve: @Sendable (CSSFont) -> CTFont
    private let lock = NSLock()
    /// Guarded by `lock`. Fonts by CSS shorthand.
    private var fonts: [String: CTFont] = [:]

    /// Creates a measurer.
    /// - Parameter resolve: The font for a parsed CSS font. Called once per
    ///   distinct shorthand, from any thread.
    public init(resolve: @escaping @Sendable (CSSFont) -> CTFont = { WebTextMeasurer.systemFont($0) }) {
        self.resolve = resolve
    }

    /// `[width, inkAscent, inkDescent, fontAscent, fontDescent]` of `text` in
    /// the CSS `font`, in points; the shape `__measureText` returns.
    public func metrics(of text: String, font css: String) -> [Double] {
        let font = self.font(for: css)
        let fontAscent = Double(CTFontGetAscent(font))
        let fontDescent = Double(CTFontGetDescent(font))
        guard !text.isEmpty else { return [0, 0, 0, fontAscent, fontDescent] }
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attributed)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let values = [width, Double(ink.maxY), Double(-ink.minY), fontAscent, fontDescent]
        return values.map { $0.isFinite ? $0 : 0 }
    }

    /// The advance width of `text` in the CSS `font`, in points.
    public func width(of text: String, font css: String) -> Double {
        metrics(of: text, font: css)[0]
    }

    /// The CoreText font for a CSS font shorthand, cached.
    public func font(for css: String) -> CTFont {
        lock.lock()
        defer { lock.unlock() }
        if let cached = fonts[css] { return cached }
        let font = resolve(CSSFont(parsing: css))
        if fonts.count > 512 { fonts.removeAll() }
        fonts[css] = font
        return font
    }

    /// The default resolver: system fonts, with the requested weight and style.
    public static func systemFont(_ css: CSSFont) -> CTFont {
        let size = CGFloat(css.size)
        var font: CTFont
        if css.isGenericFamily {
            let type: CTFontUIFontType = css.isMonospaced ? .userFixedPitch : .system
            font = CTFontCreateUIFontForLanguage(type, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        } else {
            font = CTFontCreateWithName(css.family as CFString, size, nil)
        }
        var traits: CTFontSymbolicTraits = []
        if css.bold { traits.insert(.traitBold) }
        if css.italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let styled = CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) {
            font = styled
        }
        return font
    }
}
#endif
