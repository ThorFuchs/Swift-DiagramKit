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
///     guard let name = font.family, let family = resolver.query(familyNamed: name),
///           let request = try? FaceRequest(family, weight: font.weight, slope: font.isItalic ? .italic : .upright, size: size)
///     else { return nil }
///     return try? resolver.outlineFace(request).coreTextFont(size: size)
/// }
/// ```
///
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
