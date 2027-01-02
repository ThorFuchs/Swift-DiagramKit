// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import DiagramKit

@Test func colorsReadAndWriteHex() throws {
    #expect(DiagramColor(hex: "#0b6e75")?.hex == "#0B6E75")
    #expect(DiagramColor(hex: "abc")?.hex == "#AABBCC")
    #expect(DiagramColor(hex: "#11223380")?.hex == "#11223380")
    #expect(DiagramColor(hex: "#11223380")?.opaqueHex == "#112233")
    #expect(DiagramColor(hex: "#12345") == nil)
    #expect(DiagramColor(hex: "red") == nil)
}

@Test func styleIsPartOfTheRequestAndDecodesWithout() throws {
    let plain = DiagramRequest(language: .mermaid, source: "graph TD; A-->B")
    var styled = plain
    styled.style = DiagramStyle(fontFamily: "Literata", ink: DiagramColor(hex: "#222222"),
                                palette: [DiagramColor(hex: "#0B6E75")!, DiagramColor(hex: "#D55E00")!])
    #expect(plain != styled)
    #expect(Set([plain, styled]).count == 2)
    let data = try JSONEncoder().encode(styled)
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: data) == styled)
    // Requests written before styles existed still decode.
    let old = #"{"language":"mermaid","source":"graph TD; A-->B","appearance":"light"}"#
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: Data(old.utf8)) == plain)
}

@Test func styleValidationRejectsWhatEnginesCannotQuote() throws {
    try DiagramStyle(fontFamily: "Source Serif 4", fontSize: 12).validate()
    try DiagramStyle().validate()
    #expect(DiagramStyle().isEmpty)
    for family in ["", " Literata", "Lit\"erata", "a;b", "x{y}", "a\nb", String(repeating: "a", count: 101)] {
        #expect(throws: DiagramError.self) { try DiagramStyle(fontFamily: family).validate() }
    }
    #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: 0).validate() }
    #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: .infinity).validate() }
    #expect(throws: DiagramError.self) { try DiagramStyle(palette: [DiagramColor(hex: "#000")!]).validate() }
}

// MARK: - Consumer qualification (issue #8)
//
// DiagramKit carries the document style as the host wrote it: a family display
// name and a size in points. It converts no units and selects no font; exact
// face identity belongs to the font provider and loading evidence to the renderer.

@Test func legacyRequestsDecodeWithoutStyleInEveryShape() throws {
    let minimal = #"{"language":"mermaid","source":"graph TD; A-->B","appearance":"dark"}"#
    let request = try JSONDecoder().decode(DiagramRequest.self, from: Data(minimal.utf8))
    #expect(request.style == nil)
    #expect(request == DiagramRequest(language: .mermaid, source: "graph TD; A-->B", appearance: .dark))
    let full = #"{"language":"echarts","source":"{}","appearance":"light","chartSize":{"width":400,"height":300},"idPrefix":"d1-"}"#
    let chart = try JSONDecoder().decode(DiagramRequest.self, from: Data(full.utf8))
    #expect(chart.style == nil && chart.chartSize == DiagramSize(width: 400, height: 300) && chart.idPrefix == "d1-")
    // A request without style encodes without a style key, so its bytes match what 0.3.0 wrote.
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let bytes = String(decoding: try encoder.encode(request), as: UTF8.self)
    #expect(!bytes.contains("style"))
    #expect(bytes == #"{"appearance":"dark","language":"mermaid","source":"graph TD; A-->B"}"#)
}

@Test func styledRequestsRoundTripEveryField() throws {
    let style = DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12, ink: DiagramColor(hex: "#1A1A1A"),
                             background: DiagramColor(hex: "#FFFFFF80"), lineColor: DiagramColor(hex: "#555"),
                             accent: DiagramColor(hex: "#0B6E75"),
                             palette: [DiagramColor(hex: "#0B6E75")!, DiagramColor(hex: "#D55E00")!])
    let request = DiagramRequest(language: .vegaLite, source: "{}", appearance: .dark,
                                 chartSize: DiagramSize(width: 320, height: 200), idPrefix: "v-", style: style)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(request)
    let decoded = try JSONDecoder().decode(DiagramRequest.self, from: data)
    #expect(decoded == request && decoded.hashValue == request.hashValue)
    #expect(try encoder.encode(decoded) == data)   // stable bytes, so a persistent key is stable too
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains(#""fontFamily":"Source Sans 3""#) && text.contains(#""fontSize":12"#))
    #expect(text.contains(##""background":"#FFFFFF80""##) && text.contains(##""lineColor":"#555555""##))
}

@Test func partialStylesDecodeWithTheirDefaults() throws {
    // Every field of a style is optional, in JSON too: a host or a style sheet may
    // write only the fields it sets. An absent palette keeps the engine's palette.
    let json = #"{"fontSize":12}"#
    let style = try JSONDecoder().decode(DiagramStyle.self, from: Data(json.utf8))
    #expect(style == DiagramStyle(fontSize: 12))
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: Data("{}".utf8)).isEmpty)
    let request = #"{"language":"mermaid","source":"x","appearance":"light","style":{"fontFamily":"Literata"}}"#
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: Data(request.utf8)).style
            == DiagramStyle(fontFamily: "Literata"))
    // A palette that is present still decodes strictly.
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(DiagramStyle.self, from: Data(##"{"palette":["red","#000"]}"##.utf8))
    }
}

@Test func twelvePointsStayTwelvePoints() throws {
    // DiagramKit takes points and hands them on unchanged: no CSS px conversion here.
    for points in [12.0, 10.5, 9.75, 0.5, 200] {
        let style = DiagramStyle(fontSize: points)
        try style.validate()
        let request = DiagramRequest(language: .mermaid, source: "x", style: style)
        let decoded = try JSONDecoder().decode(DiagramRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded.style?.fontSize == points)
        #expect(decoded.style?.fontSize?.bitPattern == points.bitPattern)
    }
    let twelve = try JSONEncoder().encode(DiagramStyle(fontSize: 12))
    #expect(String(decoding: twelve, as: UTF8.self).contains(#""fontSize":12"#))
    #expect(!String(decoding: twelve, as: UTF8.self).contains("16"))
}

@Test func invalidSizesAreRejected() throws {
    for size in [0, -0.0, -12, .nan, -.nan, .infinity, -.infinity, 200.000_001, .greatestFiniteMagnitude] {
        #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: size).validate() }
        do {
            try DiagramStyle(fontSize: size).validate()
        } catch let error as DiagramError {
            guard case .invalidOptions = error else { Issue.record("\(size): \(error)"); continue }
        }
    }
    try DiagramStyle(fontSize: .leastNonzeroMagnitude).validate()   // positive and finite
    // Decoding accepts any number; engines validate before they draw.
    let decoded = try JSONDecoder().decode(DiagramStyle.self, from: Data(#"{"fontSize":-1,"palette":[]}"#.utf8))
    #expect(decoded.fontSize == -1)
    #expect(throws: DiagramError.self) { try decoded.validate() }
}

@Test func familyDisplayNamesStaySeparateFromResourceIDs() throws {
    // The family is the display name a document uses, kept as written: never
    // folded into a provider's family ID, selector or face ID, and never looked up.
    for name in ["Source Sans 3", "Cascadia Mono", "Source Serif 4", "Noto Sans CJK JP", "Literata", "IBM Plex Sans"] {
        let style = DiagramStyle(fontFamily: name, fontSize: 12)
        try style.validate()
        let decoded = try JSONDecoder().decode(DiagramStyle.self, from: JSONEncoder().encode(style))
        #expect(decoded.fontFamily == name)
    }
    let display = DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12)
    for id in ["source-sans-3", "sans.source", "source-sans-3/regular"] {
        let other = DiagramStyle(fontFamily: id, fontSize: 12)
        #expect(other != display)                           // no aliasing between names and IDs
        #expect(DiagramRequest(language: .mermaid, source: "x", style: other)
                != DiagramRequest(language: .mermaid, source: "x", style: display))
    }
    // A bare family name, never a quoted CSS value: engines quote and add fallbacks themselves.
    for quoted in ["\"Source Sans 3\"", "'Cascadia Mono'"] {
        #expect(throws: DiagramError.self) { try DiagramStyle(fontFamily: quoted).validate() }
    }
}

@MainActor
@Test func cachingSeparatesAbsentIdenticalAndChangedStyles() async throws {
    let language = DiagramLanguage(id: "alpha")!
    let engine = FakeEngine()
    let registry = try DiagramRegistry([.init(descriptor: FakeEngine.descriptor(language, fences: ["alpha"])) { engine }])
    let plain = DiagramRequest(language: language, source: "A")
    let styled = DiagramRequest(language: language, source: "A",
                                style: DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12))

    _ = try await registry.render(plain)
    #expect(registry.cached(plain) != nil)
    #expect(registry.cached(DiagramRequest(language: language, source: "A", style: nil)) != nil)   // absent = absent
    #expect(registry.cached(styled) == nil)                                                         // absent ≠ styled

    _ = try await registry.render(styled)
    let identical = DiagramRequest(language: language, source: "A",
                                   style: DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12))
    #expect(identical == styled && identical.hashValue == styled.hashValue)
    #expect(registry.cached(identical) != nil)                                                      // identical hits

    var changes: [DiagramStyle] = []
    changes.append(DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12.5))
    changes.append(DiagramStyle(fontFamily: "Cascadia Mono", fontSize: 12))
    changes.append(DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12, ink: DiagramColor(hex: "#000")))
    changes.append(DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12,
                                palette: [DiagramColor(hex: "#000")!, DiagramColor(hex: "#FFF")!]))
    for change in changes {
        #expect(registry.cached(DiagramRequest(language: language, source: "A", style: change)) == nil)
    }
    // An empty style draws like no style but is a different key; hosts that want one
    // entry pass nil for an empty style.
    let empty = DiagramRequest(language: language, source: "A", style: DiagramStyle())
    #expect(empty.style?.isEmpty == true && empty != plain)
    #expect(engine.renders == [plain, styled])
}

@Test func partsAreReadAndWrittenByName() throws {
    let color = try #require(DiagramColor(hex: "#17636A"))
    let style = DiagramStyle(fontSize: 12, parts: [
        .node: DiagramPartStyle(bold: true, fill: color, lineWidth: 1.5, radius: 4),
        DiagramPart(rawValue: "lane"): DiagramPartStyle(ink: color),
    ])
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = String(decoding: try encoder.encode(style), as: UTF8.self)
    #expect(json == ##"{"fontSize":12,"palette":[],"parts":{"lane":{"ink":"#17636A"},"##
        + ##""node":{"bold":true,"fill":"#17636A","lineWidth":1.5,"radius":4}}}"##)
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: Data(json.utf8)) == style)
    #expect(!DiagramStyle(parts: [.note: DiagramPartStyle(ink: color)]).isEmpty)
    #expect(DiagramPartStyle().isEmpty)
}

/// Hosts hash the JSON of a style as the identity of its artwork.
@Test func aStyleWithoutPartsKeepsItsJSON() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let style = DiagramStyle(fontFamily: "Literata", fontSize: 12, ink: DiagramColor(hex: "#222222"),
        background: DiagramColor(hex: "#FFFFFF"), lineColor: DiagramColor(hex: "#888888"),
        accent: DiagramColor(hex: "#0B6E75"), palette: [DiagramColor(hex: "#0B6E75")!, DiagramColor(hex: "#D55E00")!])
    #expect(String(decoding: try encoder.encode(style), as: UTF8.self)
        == ##"{"accent":"#0B6E75","background":"#FFFFFF","fontFamily":"Literata","fontSize":12,"ink":"#222222","##
        + ##""lineColor":"#888888","palette":["#0B6E75","#D55E00"]}"##)
    #expect(String(decoding: try encoder.encode(DiagramStyle()), as: UTF8.self) == #"{"palette":[]}"#)
}

@Test func theLookIsWrittenOnlyWhenItIsNotNormal() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    var style = DiagramStyle(fontSize: 12)
    let plain = style
    style.look = .notebook
    #expect(style != plain && !style.isEmpty)
    let json = String(decoding: try encoder.encode(style), as: UTF8.self)
    #expect(json == #"{"fontSize":12,"look":"notebook","palette":[]}"#)
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: Data(json.utf8)) == style)
    style.look = .normal
    #expect(String(decoding: try encoder.encode(style), as: UTF8.self) == #"{"fontSize":12,"palette":[]}"#)
}

@Test func valuesAndGridAreWrittenOnlyWhenTheyAreSet() throws {
    var style = DiagramStyle()
    #expect(try String(decoding: JSONEncoder().encode(style), as: UTF8.self) == #"{"palette":[]}"#)
    (style.values, style.grid) = (.insideEnd, .ultraFine)
    #expect(!style.isEmpty && style != DiagramStyle())
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: JSONEncoder().encode(style)) == style)
    let read = try JSONDecoder().decode(DiagramStyle.self, from: Data(#"{"values": "none", "grid": "coarse"}"#.utf8))
    #expect(read.values == .hidden && read.grid == .coarse)
}

@Test func partsAreValidated() throws {
    try DiagramStyle(parts: [.edge: DiagramPartStyle(fontSize: 9, lineWidth: 0, radius: 0)]).validate()
    for part in [
        DiagramPartStyle(fontFamily: "A; B"), DiagramPartStyle(fontSize: 0), DiagramPartStyle(lineWidth: -1),
        DiagramPartStyle(lineWidth: .infinity), DiagramPartStyle(radius: .nan), DiagramPartStyle(radius: 1001),
    ] {
        #expect(throws: DiagramError.self) { try DiagramStyle(parts: [.node: part]).validate() }
    }
}
