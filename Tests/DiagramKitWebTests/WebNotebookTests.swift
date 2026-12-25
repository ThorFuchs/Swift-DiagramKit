// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import DiagramKitWeb

@Test func bundlesTheNotebookScripts() throws {
    let rough = try WebNotebook.script("rough.js")
    #expect(rough.contains("Copyright (c) 2019 Preet Shihn") && rough.contains("var rough="))
    #expect(try WebNotebook.script("notebook.js").contains("DiagramKitNotebook"))
    #expect(WebNotebook.scriptURL("runtime.js") == nil)
}

#if canImport(JavaScriptCore)
@Test func redrawsShapesAndKeepsText() throws {
    let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100"><rect x="10" y="10" width="60" height="40" \
        fill="#4e79a7" stroke="#222222"/><text x="20" y="80">Größe &lt; 5</text></svg>
        """
    let drawn = try WebNotebook.shared.svg(svg)
    #expect(!drawn.contains("<rect") && drawn.contains(##"stroke="#4e79a7""##) && drawn.contains(##"stroke="#222222""##))
    #expect(drawn.hasSuffix(#"<text x="20" y="80">Größe &lt; 5</text></svg>"#))
    #expect(try WebNotebook().svg(svg) == drawn, "another context gives the same bytes")
    #expect(XMLParser(data: Data(drawn.utf8)).parse())
}

@Test func drawsFromManyThreads() async throws {
    let results = try await withThrowingTaskGroup(of: String.self) { group in
        for _ in 0..<16 {
            group.addTask {
                try WebNotebook.shared.svg(##"<svg viewBox="0 0 99 99"><circle cx="50" cy="50" r="20" fill="#4e79a7"/></svg>"##)
            }
        }
        return try await group.reduce(into: Set<String>()) { $0.insert($1) }
    }
    #expect(results.count == 1)
}
#endif

#if canImport(CoreText)
@Test func measuresInTheHandwritingFont() {
    #expect(WebNotebook.fontData != nil, "macOS includes \(WebNotebook.fontFamily)")
    let text = "Handwriting"
    let named = WebTextMeasurer.system.metrics(of: text, font: "bold 14px \(WebNotebook.fontFamily)")
    #expect(WebNotebook.measurer.metrics(of: text, font: "bold 14px sans-serif") == named)
    #expect(named != WebTextMeasurer.system.metrics(of: text, font: "bold 14px sans-serif"))
}
#endif
