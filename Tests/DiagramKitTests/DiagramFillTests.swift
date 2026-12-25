// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import DiagramKit

private let blue = DiagramColor(hex: "#0088FF")!, white = DiagramColor(hex: "#FFFFFF")!

@Test func fillsAndMarksRoundTrip() throws {
    var style = DiagramStyle(palette: [blue, white, blue], parts: [.node: DiagramPartStyle(fill: blue)])
    style.fills = [.plain, .gradient(DiagramGradient(colors: [white, blue])), .pattern(DiagramPattern("stripes.diagonal", background: white, size: 8))]
    style.marks = DiagramMarkStyle(radius: 4, gap: 1, lift: 0.2, lineWidth: 2)
    style.parts[.node]?.fillStyle = .pattern(DiagramPattern("dots.fine"))
    style.parts[.edge] = DiagramPartStyle(lineWidth: 1)
    style.parts[.edge]?.dash = [4, 2]
    try style.validate()
    #expect(!style.isEmpty)
    let data = try JSONEncoder().encode(style)
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: data) == style)
}

/// Hosts make identities from the JSON of a style, so a style without the new fields keeps its bytes.
@Test func olderStylesKeepTheirBytes() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let style = DiagramStyle(accent: blue, parts: [.node: DiagramPartStyle(fill: blue, radius: 3)])
    #expect(String(decoding: try encoder.encode(style), as: UTF8.self)
        == ##"{"accent":"#0088FF","palette":[],"parts":{"node":{"fill":"#0088FF","radius":3}}}"##)
}

@Test func fillsReadFromHandWrittenJSON() throws {
    let json = ##"{"palette":["#0088FF","#34C759"],"fills":[{},{"pattern":{"name":"dots.bold"}}],"marks":{"gap":1}}"##
    let style = try JSONDecoder().decode(DiagramStyle.self, from: Data(json.utf8))
    #expect(style.fills == [.plain, .pattern(DiagramPattern("dots.bold"))] && style.marks.gap == 1)
    let both = ##"{"gradient":{"angle":0,"stops":[]},"pattern":{"name":"a"}}"##
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(DiagramFill.self, from: Data(both.utf8)) }
}

@Test func evenGradientsRunFromTopToBottom() {
    let gradient = DiagramGradient(colors: [white, blue, white])
    #expect(gradient.angle == 90 && gradient.stops.map(\.offset) == [0, 0.5, 1])
}

@Test func brokenFillsAreRejected() throws {
    func rejected(_ change: (inout DiagramStyle) -> Void) {
        var style = DiagramStyle()
        change(&style)
        #expect(throws: DiagramError.self) { try style.validate() }
    }
    rejected { $0.fills = [.gradient(DiagramGradient(colors: [blue]))] }
    rejected { $0.fills = [.gradient(DiagramGradient(angle: .nan, colors: [blue, white]))] }
    rejected { $0.fills = [.gradient(DiagramGradient(stops: [.init(offset: 1, color: blue), .init(offset: 0, color: white)]))] }
    rejected { $0.fills = [.gradient(DiagramGradient(stops: [.init(offset: 0, color: blue), .init(offset: 1.1, color: white)]))] }
    for name in ["", "a b", "url(#x)", "\"", "ä", String(repeating: "a", count: 65)] { rejected { $0.fills = [.pattern(DiagramPattern(name))] } }
    for size in [0, 1, 201, .infinity, .nan] { rejected { $0.fills = [.pattern(DiagramPattern("dots.fine", size: size))] } }
    rejected { $0.fills = Array(repeating: .plain, count: 17) }
    rejected { $0.palette = [blue, white]; $0.fills = [.plain, .plain, .plain] }
    rejected { $0.marks.gap = -1 }
    rejected { $0.marks.lift = 1.1 }
    rejected { $0.marks.radius = .infinity }
    for dash in [[], [0, 0], [-1], [.nan], Array(repeating: 1, count: 9)] {
        rejected { $0.parts[.edge] = DiagramPartStyle(); $0.parts[.edge]?.dash = dash }
    }
    rejected { $0.parts[.node] = DiagramPartStyle(); $0.parts[.node]?.fillStyle = .pattern(DiagramPattern("<")) }
}
