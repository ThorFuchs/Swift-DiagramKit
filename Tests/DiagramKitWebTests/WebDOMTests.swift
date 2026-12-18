// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif
#if canImport(ImageIO)
import ImageIO
#endif
@testable import DiagramKitWeb

@Test func parsesCSSFontShorthands() {
    #expect(CSSFont(parsing: "10px sans-serif") == CSSFont(size: 10, family: "sans-serif"))
    #expect(CSSFont(parsing: "italic bold 14px/1.2 \"Helvetica Neue\", Arial")
        == CSSFont(size: 14, bold: true, italic: true, family: "Helvetica Neue"))
    #expect(CSSFont(parsing: "600 9px system-ui").bold)
    #expect(CSSFont(parsing: "normal 400 9px system-ui").bold == false)
    #expect(CSSFont(parsing: "bold") == CSSFont(size: 12, bold: true, family: "sans-serif"))
    #expect(CSSFont(parsing: "99999px serif").size == 1_000)
    #expect(CSSFont(parsing: "12px Menlo").isMonospaced)
    #expect(CSSFont(parsing: "12px system-ui").isGenericFamily)
    #expect(!CSSFont(parsing: "12px Avenir").isGenericFamily)
}

@Test func bundlesTheScripts() throws {
    #expect(try WebDOM.script("runtime.js").contains("DiagramKitRuntime"))
    #expect(try WebDOM.script("dom.js").contains("DiagramKitDOM"))
    #expect(try WebDOM.script("canvas.js").contains("createCanvas"))
    #expect(WebDOM.scriptURL("other.js") == nil)
}

#if canImport(JavaScriptCore)
@Test func buildsAndSerializesSVG() throws {
    let context = try #require(JSContext())
    try WebDOM.install(in: context, measurer: .system)
    #expect(context.evaluateScript("DiagramKitDOM.version")?.toInt32() == Int32(WebDOM.version))
    #expect(context.evaluateScript("typeof document")?.toString() == "undefined", "install() is opt-in")
    let svg = context.evaluateScript("""
        (() => {
          const d = DiagramKitDOM.createDocument();
          const svg = d.createElementNS(DiagramKitDOM.SVG_NS, 'svg');
          const text = d.createElementNS(DiagramKitDOM.SVG_NS, 'text');
          text.setAttribute('class', 'label');
          text.style.fontWeight = 'bold';
          text.textContent = 'a < b & "c"';
          svg.append(text);
          return svg.querySelector('text.label') === text ? DiagramKitDOM.serialize(svg) : 'no match';
        })()
        """)?.toString()
    #expect(svg == #"<svg xmlns="http://www.w3.org/2000/svg"><text class="label" style="font-weight:bold">a &lt; b &amp; "c"</text></svg>"#)
    #expect(context.exception == nil)
}

@Test func measuresTextWithTheHost() throws {
    let context = try #require(JSContext())
    try WebDOM.install(in: context, measurer: .system)
    let wide = context.evaluateScript("DiagramKitDOM.metrics('12px sans-serif', 'WWWWWWWW').width")?.toDouble() ?? 0
    let narrow = context.evaluateScript("DiagramKitDOM.metrics('12px sans-serif', 'iiiiiiii').width")?.toDouble() ?? 0
    #expect(wide > narrow && narrow > 0)
    let measured = WebTextMeasurer.system.width(of: "WWWWWWWW", font: "12px sans-serif")
    #expect(abs(wide - measured) < 0.001)
}

@Test func runsVirtualTimers() throws {
    let context = try #require(JSContext())
    try WebDOM.install(in: context)
    context.evaluateScript("""
        DiagramKitRuntime.install();
        var log = [];
        setTimeout(() => log.push(performance.now()), 30);
        requestAnimationFrame(() => log.push(new Date().getUTCFullYear()));
        """)
    #expect(try WebDOM.runTimers(in: context) == 2)
    #expect(context.evaluateScript("log.join()")?.toString() == "2000,30")
    context.evaluateScript("(function spin() { setTimeout(spin, 1); })()")
    #expect(throws: DiagramError.engine("timers still pending after 50 ran")) {
        try WebDOM.runTimers(in: context, limit: 50)
    }
}

@Test func encodesCanvasesAsPNG() throws {
    let context = try #require(JSContext())
    try WebDOM.install(in: context)
    let url = context.evaluateScript("""
        (() => {
          const canvas = DiagramKitDOM.createDocument().createElement('canvas');
          canvas.width = 2; canvas.height = 1;
          const c = canvas.getContext('2d');
          c.fillStyle = '#ff0000'; c.fillRect(0, 0, 1, 1);
          return canvas.toDataURL();
        })()
        """)?.toString() ?? ""
    let prefix = "data:image/png;base64,"
    #expect(url.hasPrefix(prefix))
    let data = try #require(Data(base64Encoded: String(url.dropFirst(prefix.count))))
    #expect(data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    #if canImport(ImageIO)
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 2 && image.height == 1)
    #endif
}
#endif
