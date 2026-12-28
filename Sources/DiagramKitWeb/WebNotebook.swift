// SPDX-License-Identifier: Apache-2.0
import DiagramKit
import Foundation
#if canImport(CoreText)
import CoreText
#endif
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// Draws ``DiagramLook/notebook`` for the engines that produce SVG.
///
/// It redraws the shapes of a finished SVG as if by hand, with the bundled
/// [rough.js](https://roughjs.com) 4.6.6 (MIT). An engine lays its diagram out
/// as usual, in the handwriting font, and passes the SVG through ``svg(_:)``
/// before it makes a PDF or PNG from it:
///
/// ```swift
/// let sketched = try WebNotebook.shared.svg(exact)
/// ```
///
/// Text, images, gradients, clip paths and everything else that isn't a shape
/// stay as they are. The strokes depend on the shapes alone, so equal SVG
/// gives equal bytes. Areas stay plain instead of hatched where hatching would
/// harm reading: under text as light or as dark as the paper, with more than nine
/// fill colors, as in heat maps, in contours and maps, and where they are small
/// or hardly differ from the paper. Areas side by side are all hatched or all plain.
///
/// An engine that draws in a web page loads ``scriptNames`` there and calls
/// `DiagramKitNotebook.sketch(svg, options)` itself.
public final class WebNotebook: @unchecked Sendable {
    /// The version of the drawing. It increases when the same SVG gives other
    /// strokes, so engines include it in the identity of notebook artwork.
    public static let version = 2

    /// The scripts, in the order a page loads them: `rough.js` defines `rough`
    /// and `notebook.js` defines `DiagramKitNotebook`.
    public static let scriptNames = ["rough.js", "notebook.js"]

    /// The font of the notebook look when the host names none: Noteworthy,
    /// the handwriting font that macOS and iOS include.
    public static let fontFamily = "Noteworthy"

    /// The URL of one of ``scriptNames`` in this package's resources.
    public static func scriptURL(_ name: String) -> URL? {
        guard scriptNames.contains(name) else { return nil }
        return Bundle.module.url(forResource: String(name.dropLast(3)), withExtension: "js")
    }

    /// The source of one of ``scriptNames``.
    /// - Throws: ``DiagramError/engine(_:)`` if the resource is missing.
    public static func script(_ name: String) throws(DiagramError) -> String {
        guard let url = scriptURL(name), let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw .engine("DiagramKitWeb's \(name) is missing")
        }
        return source
    }

    #if canImport(CoreText)
    /// The font file of ``fontFamily``, or nil where the system doesn't have
    /// the font or doesn't let the app read it.
    ///
    /// For engines that draw with font data of their own. One that gets nil
    /// keeps its own font, for measuring and for drawing.
    public static let fontData: Data? = {
        let font = CTFontCreateWithName(fontFamily as CFString, 12, nil)
        guard CTFontCopyFamilyName(font) as String == fontFamily,
              let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL else { return nil }
        return try? Data(contentsOf: url)
    }()

    /// Measures every text in ``fontFamily``, in the size, weight and style of
    /// its CSS font.
    public static let measurer = WebTextMeasurer { font in
        var handwriting = font
        handwriting.family = fontFamily
        return WebTextMeasurer.systemFont(handwriting)
    }
    #endif

    #if canImport(JavaScriptCore)
    /// The instance the engines share.
    public static let shared = WebNotebook()

    private let lock = NSLock()
    /// Guarded by `lock`.
    private var context: JSContext?

    /// Creates an instance with its own JavaScript context, created on first use.
    public init() {}

    /// Redraws the shapes of `svg` as if by hand, from any thread.
    ///
    /// Paint is read from attributes and `style` attributes, not from
    /// stylesheets.
    /// - Throws: ``DiagramError/engine(_:)`` if the scripts are missing or fail.
    public func svg(_ svg: String) throws(DiagramError) -> String {
        lock.lock()
        defer { lock.unlock() }
        let context = try loadedContext()
        let result = context.objectForKeyedSubscript("DiagramKitNotebook")?.invokeMethod("sketch", withArguments: [svg])
        if let exception = context.exception {
            context.exception = nil
            throw .engine("drawing the notebook look: \(exception.toString() ?? "exception")")
        }
        guard let result, result.isString, let text = result.toString() else {
            throw .engine("the notebook look returned no SVG")
        }
        return text
    }

    /// Call with `lock` held.
    private func loadedContext() throws(DiagramError) -> JSContext {
        if let context { return context }
        let created: JSContext? = JSContext()
        guard let context = created else { throw .engine("unable to create a JavaScript context") }
        for name in Self.scriptNames {
            context.evaluateScript(try Self.script(name), withSourceURL: Self.scriptURL(name))
            if let exception = context.exception {
                throw .engine("loading \(name): \(exception.toString() ?? "exception")")
            }
        }
        self.context = context
        return context
    }
    #endif
}
