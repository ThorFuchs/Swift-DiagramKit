// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// A small, deterministic browser surface for running browser chart
/// libraries in a bare JavaScriptCore context, without WebKit.
///
/// It comes in three scripts, loaded in this order:
///
/// 1. `runtime.js` defines `DiagramKitRuntime`: a fixed UTC clock, seeded
///    `Math.random`, virtual timers and animation frames that the host runs
///    with ``runTimers(in:limit:)``, tracking of rejected promises nobody
///    handles, a recording console, `structuredClone`, and no network.
/// 2. `dom.js` defines `DiagramKitDOM`: element trees, attributes, inline
///    styles, selectors, `innerHTML` as raw markup, inert events, XML
///    serialization and text metrics through `__measureText`.
/// 3. `canvas.js` adds a 2D canvas with a pixel buffer, ink boxes for
///    `fillText`, and deterministic PNG encoding.
///
/// Loading changes nothing but the two namespaces. An engine's prelude opts
/// in: `DiagramKitRuntime.install()` sets the runtime globals and
/// `DiagramKitDOM.install()` sets `document` and the DOM constructors.
/// Libraries that take a document as an argument (Observable Plot's
/// `document` option) use `DiagramKitDOM.createDocument()` and need neither.
///
/// ```swift
/// let context = JSContext()!
/// try WebDOM.install(in: context, measurer: .system)
/// context.evaluateScript(engineScript)
/// ```
public enum WebDOM {
    /// The version of the `DiagramKitRuntime` and `DiagramKitDOM` APIs, also
    /// their `version` in JavaScript. It increases when the APIs change in a
    /// way engines can see.
    public static let version = 1

    /// The scripts, in the order ``install(in:measurer:)`` loads them.
    public static let scriptNames = ["runtime.js", "dom.js", "canvas.js"]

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

    #if canImport(JavaScriptCore)
    /// Defines `DiagramKitRuntime` and `DiagramKitDOM` in `context`, with text
    /// measured by `measurer`.
    ///
    /// Installs `__measureText(cssFont, text)` unless the context already has
    /// one, then evaluates the three scripts. Without a measurer, and without
    /// a host function of its own, text is estimated at 0.6 em per character.
    /// - Throws: ``DiagramError/engine(_:)`` if a script is missing or fails.
    public static func install(in context: JSContext, measurer: WebTextMeasurer? = nil) throws(DiagramError) {
        if let measurer, context.objectForKeyedSubscript("__measureText")?.isUndefined ?? true {
            let measure: @convention(block) (String, String) -> [Double] = { font, text in
                measurer.metrics(of: text, font: font)
            }
            context.setObject(measure, forKeyedSubscript: "__measureText" as NSString)
        }
        for name in scriptNames {
            let source = try script(name)
            context.evaluateScript(source, withSourceURL: scriptURL(name))
            if let exception = context.exception {
                context.exception = nil
                throw .engine("loading \(name): \(exception.toString() ?? "exception")")
            }
        }
    }

    /// Runs the timers and animation frames that the page queued, earliest
    /// first, until none is left or `limit` have run; each advances the
    /// virtual clock. Needs `DiagramKitRuntime.install()` with timers.
    /// - Returns: How many ran.
    /// - Throws: ``DiagramError/engine(_:)`` if the limit is reached with
    ///   timers left, as with an animation that never ends.
    @discardableResult
    public static func runTimers(in context: JSContext, limit: Int = 10_000) throws(DiagramError) -> Int {
        var count = 0
        while context.evaluateScript("DiagramKitRuntime.runTimer()")?.toBool() ?? false {
            count += 1
            if count >= limit {
                let pending = context.evaluateScript("DiagramKitRuntime.pendingTimers")?.toInt32() ?? 0
                if pending > 0 { throw .engine("timers still pending after \(limit) ran") }
                break
            }
        }
        if let exception = context.exception {
            context.exception = nil
            throw .engine(exception.toString() ?? "JavaScript exception")
        }
        return count
    }
    #endif
}
