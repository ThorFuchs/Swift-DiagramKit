// SPDX-License-Identifier: Apache-2.0
// DiagramKitWeb from another package: its scripts load, and it re-exports DiagramKit.
import DiagramKitWeb
import Foundation
import Testing

@Test func scriptsLoadFromAnotherPackage() throws {
    #expect(WebDOM.scriptNames == ["runtime.js", "dom.js", "canvas.js"])
    for name in WebDOM.scriptNames {
        let source = try WebDOM.script(name)
        #expect(!source.isEmpty && WebDOM.scriptURL(name) != nil)
    }
    #expect(try WebDOM.script("runtime.js").contains("DiagramKitRuntime"))
    #expect(try WebDOM.script("dom.js").contains("DiagramKitDOM"))
}

/// Compiles only while DiagramKitWeb re-exports DiagramKit.
@Test func styleWithoutPaletteDecodesThroughTheReexport() throws {
    let json = #"{"language":"mermaid","source":"x","appearance":"light","style":{"fontSize":12}}"#
    let request = try JSONDecoder().decode(DiagramRequest.self, from: Data(json.utf8))
    #expect(request.style == DiagramStyle(fontSize: 12) && request.style?.palette.isEmpty == true)
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: JSONEncoder().encode(request)) == request)
}
