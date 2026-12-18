// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// A small, deterministic DOM for running browser chart libraries in a bare
/// JavaScriptCore context, without WebKit.
///
/// The script `dom.js` covers what SVG-building libraries use: element trees,
/// attributes, inline styles, simple selectors, `innerHTML` as raw markup,
/// XML serialization, a 2D canvas with a pixel buffer, text measurement and
/// deterministic PNG encoding. It loads nothing, runs no timers and reads no
/// clock, so equal calls give equal markup on every platform.
///
/// The script defines `globalThis.DiagramKitDOM` and changes nothing else.
/// Libraries that take a document as an argument (Observable Plot's
/// `document` option) use `DiagramKitDOM.createDocument()`; libraries that use
/// the global `document` call `DiagramKitDOM.install()` from their prelude.
///
/// ```swift
/// let context = JSContext()!
/// try WebDOM.install(in: context, measurer: .system)
/// context.evaluateScript(engineScript)
/// ```
public enum WebDOM {
    /// The version of the `DiagramKitDOM` API, also `DiagramKitDOM.version` in
    /// JavaScript. It increases when the API changes in a way engines can see.
    public static let version = 1

    /// The URL of `dom.js` in this package's resources.
    public static var scriptURL: URL? {
        Bundle.module.url(forResource: "dom", withExtension: "js")
    }

    /// The source of `dom.js`.
    /// - Throws: ``DiagramError/engine(_:)`` if the resource is missing.
    public static func script() throws(DiagramError) -> String {
        guard let url = scriptURL, let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw .engine("DiagramKitWeb's dom.js is missing")
        }
        return source
    }

    #if canImport(JavaScriptCore)
    /// Defines `DiagramKitDOM` in `context`, with text measured by `measurer`.
    ///
    /// Installs `__measureText(cssFont, text)` unless the context already has
    /// one, then evaluates `dom.js`. Without a measurer, and without a host
    /// function of its own, the DOM estimates text at 0.6 em per character.
    /// - Throws: ``DiagramError/engine(_:)`` if the script is missing or fails.
    public static func install(in context: JSContext, measurer: WebTextMeasurer? = nil) throws(DiagramError) {
        if let measurer, context.objectForKeyedSubscript("__measureText")?.isUndefined ?? true {
            let measure: @convention(block) (String, String) -> [Double] = { font, text in
                measurer.metrics(of: text, font: font)
            }
            context.setObject(measure, forKeyedSubscript: "__measureText" as NSString)
        }
        let source = try script()
        context.evaluateScript(source, withSourceURL: scriptURL)
        if let exception = context.exception {
            context.exception = nil
            throw .engine("loading dom.js: \(exception.toString() ?? "exception")")
        }
    }
    #endif
}
