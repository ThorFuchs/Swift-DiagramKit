// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreText)
import CoreText
import DiagramKit
import Foundation
import Synchronization

/// Where a view gets the fonts of a scene. Fonts are loaded once per name and size.
///
/// DiagramKit has no fonts of its own. ``system`` takes those that are installed or registered by
/// the app. A host with a font catalogue gives its own loader:
///
/// ```swift
/// let fonts = SceneFonts { font, size in
///     guard let name = font.family, let family = resolver.query(familyNamed: name) else { return nil }
///     return try? resolver.nearestFace(family, weight: font.weight, slope: font.isItalic ? .italic : .upright).coreTextFont(size: size)
/// }
/// ```
///
/// The loader is asked for each family of ``SceneFont/fallbacks`` too, when a text needs it.
/// A font that the loader doesn't have comes from the system.
public final class SceneFonts: Sendable {
    public typealias Loader = @Sendable (SceneFont, _ size: Double) -> CTFont?

    public static let system = SceneFonts { _, _ in nil }

    private struct Key: Hashable { var font: SceneFont, size: Double }
    private struct Box: @unchecked Sendable { var font: CTFont }

    private let load: Loader
    private let loaded = Mutex<[Key: Box]>([:])

    public init(_ load: @escaping Loader) { self.load = load }

    public func font(_ font: SceneFont, size: Double) -> CTFont {
        let key = Key(font: font, size: size)
        if let box = loaded.withLock({ $0[key] }) { return box.font }
        let box = Box(font: load(font, size) ?? Self.installed(font, size: size))
        loaded.withLock { cache in
            if cache.count >= 256 { cache.removeAll() }
            cache[key] = box
        }
        return box.font
    }

    /// The fonts for the parts of a text that the font itself lacks. What no fallback has stays with the system.
    func replacements(in string: String, _ font: SceneFont, size: Double) -> [(range: CFRange, font: CTFont)] {
        guard let families = font.fallbacks, !families.isEmpty else { return [] }
        let base = self.font(font, size: size)
        var found: [(range: CFRange, font: CTFont)] = [], start = 0
        for character in string {
            let length = character.utf16.count
            defer { start += length }
            if Self.has(character, base) { continue }
            for family in families {
                var fallback = font
                fallback.family = family
                fallback.axes = [:]
                fallback.sha256 = nil
                fallback.fallbacks = nil
                let candidate = self.font(fallback, size: size)
                guard Self.has(character, candidate) else { continue }
                // One run for neighbors, so that Arabic letters join.
                if let last = found.last, last.font === candidate, last.range.location + last.range.length == start {
                    found[found.count - 1].range.length += length
                } else {
                    found.append((CFRange(location: start, length: length), candidate))
                }
                break
            }
        }
        return found
    }

    private static func has(_ character: Character, _ font: CTFont) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            if scalar.properties.isWhitespace || scalar.properties.isDefaultIgnorableCodePoint { return true }
            let units = Array(String(scalar).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) && glyphs[0] != 0
        }
    }

    private static func installed(_ font: SceneFont, size: Double) -> CTFont {
        // The weights of CSS on the scale of Core Text, as `Font.Weight` has them.
        let scale = [(100.0, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4), (800, 0.56), (900, 0.62)]
        let weight = Double(min(max(font.weight, 100), 900)), upper = scale.firstIndex { $0.0 >= weight } ?? 8, lower = max(0, upper - 1)
        let (a, b) = (scale[lower], scale[upper])
        let trait = a.0 == b.0 ? b.1 : a.1 + (b.1 - a.1) * (weight - a.0) / (b.0 - a.0)
        var traits: [CFString: Any] = [kCTFontWeightTrait: trait]
        if font.isItalic { traits[kCTFontSymbolicTrait] = CTFontSymbolicTraits.traitItalic.rawValue }
        var attributes: [CFString: Any] = [kCTFontTraitsAttribute: traits]
        if !font.axes.isEmpty {
            attributes[kCTFontVariationAttribute] = Dictionary(uniqueKeysWithValues: font.axes.map { tag, value in
                (NSNumber(value: tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }), NSNumber(value: value))
            })
        }
        if let family = font.family {
            attributes[kCTFontFamilyNameAttribute] = family
            attributes[kCTFontOpticalSizeAttribute] = "none"
            let found = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil)
            if (CTFontCopyFamilyName(found) as String).lowercased() == family.lowercased() { return found }
            // The full or PostScript name of one font works too.
            return CTFontCreateWithName(family as CFString, size, nil)
        }
        let system = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(system), attributes as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
}
#endif
