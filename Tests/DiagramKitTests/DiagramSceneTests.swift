// SPDX-License-Identifier: Apache-2.0
import DiagramKit
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing

private let red = DiagramColor(red: 255, green: 0, blue: 0), black = DiagramColor(red: 0, green: 0, blue: 0)
private let a = DiagramElementID("node", "a"), b = DiagramElementID("node", "b"), edge = DiagramElementID("edge", "a", "b")

private func box(_ x: Double, _ element: DiagramElementID?) -> SceneNode {
    .shape(.init(.rect(.init(x: x, y: 20, width: 40, height: 20), corners: .init(4)), fill: .color(red), stroke: .init(black, width: 1), element: element))
}

/// A line below two boxes, with its label above them.
private func scene() -> DiagramScene {
    DiagramScene(size: .init(width: 200, height: 60), title: "A & B", nodes: [
        .shape(.init(.path([.move(.init(x: 50, y: 30)), .line(.init(x: 150, y: 30))]), stroke: .init(black, width: 2), element: edge)),
        box(10, a), box(150, b),
        .text(.init("A < 1", at: .init(x: 30, y: 34), anchor: .center, font: "body", size: 12, width: 30, color: black, element: a)),
        .text(.init("yes", at: .init(x: 100, y: 24), anchor: .center, font: "body", size: 12, width: 20, color: black, element: edge)),
    ], elements: [
        .init(a, role: "node", label: "A", value: "1", data: ["Größe": "\"1\"", "role": "start"]),
        .init(b, role: "node", label: "B", hint: "The second"),
        .init(edge, role: "edge", label: "A to B", related: [a, b]),
    ], resources: .init(fonts: ["body": .init(family: "Inter", weight: 600)]))
}

/// Every element with its attributes, and an error if the SVG isn't well-formed.
private func tags(_ svg: String) throws -> [(name: String, attributes: [String: String])] {
    final class Reader: NSObject, XMLParserDelegate {
        var tags: [(name: String, attributes: [String: String])] = []
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            tags.append((name, attributes))
        }
    }
    let reader = Reader(), parser = XMLParser(data: Data(svg.utf8))
    parser.delegate = reader
    guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
    return reader.tags
}

@Test func anElementIDIsAValidAndDistinctName() {
    #expect(DiagramElementID("mark", "2026", "Nord").description == "mark-2026-Nord")
    #expect(DiagramElementID("mark", "a-b").description != DiagramElementID("mark", "a", "b").description)
    #expect(DiagramElementID("mark", "a_2Db").description != DiagramElementID("mark", "a-b").description)
    #expect(DiagramElementID("mark", "Köln 1").description == "mark-K_C3_B6ln_201")
}

@Test func partsAreMarkedAndOnlyTheFirstHasTheID() throws {
    let tags = try tags(scene().svg(idPrefix: "x."))
    #expect(tags.filter { $0.attributes["data-element"] == "x.node-a" }.count == 2)
    let first = try #require(tags.first { $0.attributes["id"] == "x.node-a" })
    #expect(first.attributes["data-role"] == "node" && first.attributes["data-gr--e"] == "\"1\"" && first.attributes["data-role-2"] == "start")
    #expect(tags.filter { $0.attributes["aria-hidden"] == "true" }.count == 2)
    let ids = tags.compactMap { $0.attributes["id"] }
    #expect(Set(ids).count == ids.count)
}

@Test func theSVGNamesTheFallbacksInTheirOrder() throws {
    let font = SceneFont(family: "Inter", fallbacks: ["Source Han Sans", "Libertinus Sans"])
    let scene = DiagramScene(size: .init(width: 10, height: 10), nodes: [.text(.init("多", at: .init(x: 0, y: 9), font: "f", size: 9, width: 9, color: .init(red: 0, green: 0, blue: 0)))],
                             resources: .init(fonts: ["f": font]))
    #expect(scene.svg().contains("font-family=\"'Inter', 'Source Han Sans', 'Libertinus Sans', system-ui, sans-serif\""))
    // A scene that was saved before there were fallbacks still opens.
    #expect(try JSONDecoder().decode(SceneFont.self, from: Data(#"{"family":"Inter","weight":400,"isItalic":false,"axes":{}}"#.utf8)) == .init(family: "Inter"))
}

@Test func textNamesItsFontAndKeepsItsMeasure() throws {
    let svg = scene().svg()
    let text = try #require(try tags(svg).first { $0.name == "text" })
    #expect(text.attributes["font-family"] == "'Inter', system-ui, sans-serif" && text.attributes["font-weight"] == "600")
    // Without it, a font with an axis for optical sizes gets narrower than the layout measured.
    #expect(svg.contains("font-optical-sizing:none"))
}

@Test func gradientsPatternsAndClipsAreDefinedOnce() throws {
    let stops = [ScenePaint.Stop(offset: 0, color: red), .init(offset: 1, color: .init(red: 0, green: 0, blue: 0, alpha: 51))]
    let area = SceneOutline.rect(.init(x: 0, y: 0, width: 10, height: 10))
    let fills: [ScenePaint] = [.linear(from: .init(x: 0, y: 0), to: .init(x: 0, y: 10), stops: stops),
                               .radial(center: .init(x: 5, y: 5), radius: 5, stops: stops), .pattern("dots"), .pattern("missing")]
    var scene = DiagramScene(size: .init(width: 10, height: 10), nodes: (fills + fills).map { .group(.init([.shape(.init(area, fill: $0))], clip: .ellipse(.init(x: 0, y: 0, width: 10, height: 10)), opacity: 0.5, transform: .init(tx: 1))) })
    scene.resources.tiles["dots"] = .init(size: .init(width: 4, height: 4), shapes: [.init(.ellipse(.init(x: 1, y: 1, width: 2, height: 2)), fill: .color(red))])
    let tags = try tags(scene.svg())
    for name in ["linearGradient", "radialGradient", "pattern", "clipPath"] { #expect(tags.filter { $0.name == name }.count == 1, "\(name)") }
    #expect(tags.contains { $0.attributes["stop-opacity"] == "0.2" })
    #expect(tags.filter { $0.name == "rect" && $0.attributes["fill"] == "none" }.count == 2)
}

@Test func unusualNumbersAndCharactersStayReadable() throws {
    var scene = scene()
    scene.nodes.append(.text(.init("a\u{1}b\"]]>", at: .init(x: .nan, y: .infinity), font: "none", size: 1e-7, width: 0, color: black)))
    scene.nodes.append(.shape(.init(.rect(.init(x: -0.0004, y: 1.23456, width: 5, height: 5), corners: .init(topLeft: 99)), fill: .color(red))))
    let svg = scene.svg()
    for (name, attributes) in try tags(svg) {
        for key in ["x", "y", "width", "height", "font-size", "d"] {
            guard let value = attributes[key] else { continue }
            #expect(value.wholeMatch(of: /[-0-9. MLCZHVA,]*/) != nil, "\(name) \(key)=\(value)")
        }
    }
}

@Test func aSceneSurvivesJSON() throws {
    let scene = scene()
    #expect(try JSONDecoder().decode(DiagramScene.self, from: JSONEncoder().encode(scene)) == scene)
}

@Test func theTopmostElementIsHit() {
    let hits = SceneHitTester(scene())
    #expect(hits.element(at: .init(x: 30, y: 30)) == a)
    #expect(hits.element(at: .init(x: 80, y: 33)) == edge)
    // The line ends inside the box: exactly on the box wins over near the line.
    #expect(hits.element(at: .init(x: 49, y: 31)) == a)
    #expect(hits.element(at: .init(x: 100, y: 18)) == edge)
    #expect(hits.element(at: .init(x: 80, y: 50)) == nil)
    #expect(hits.paintOrder == [edge, a, b])
    #expect(hits.frame(of: b) == .init(x: 149.5, y: 19.5, width: 41, height: 21))
}

@Test func aLineOnAGroupIsHitBeforeTheGroup() {
    let group = DiagramElementID("group", "g")
    var scene = scene()
    scene.nodes.insert(.shape(.init(.rect(.init(x: 0, y: 0, width: 200, height: 60)), fill: .color(red), element: group)), at: 0)
    scene.elements.append(.init(group, role: "group", label: "G"))
    let hits = SceneHitTester(scene)
    #expect(hits.element(at: .init(x: 80, y: 33)) == edge)
    #expect(hits.element(at: .init(x: 80, y: 50)) == group)
}

@Test func aHitFollowsClipsTransformsAndAreas() {
    var element = DiagramElement(a, role: "mark", label: "A")
    let bar = SceneNode.shape(.init(.rect(.init(x: 0, y: 0, width: 10, height: 10)), fill: .color(red), element: a))
    let nodes: [SceneNode] = [.group(.init([bar], clip: .rect(.init(x: 0, y: 0, width: 5, height: 10)), transform: .init(a: 2, d: 2, tx: 20)))]
    func hit(_ x: Double, _ y: Double) -> DiagramElementID? {
        SceneHitTester(.init(size: .init(width: 100, height: 100), nodes: nodes, elements: [element])).element(at: .init(x: x, y: y))
    }
    #expect(hit(25, 15) == a && hit(35, 15) == nil && hit(5, 5) == nil)
    element.hitArea = .outline(.rect(.init(x: 50, y: 0, width: 10, height: 100)))
    #expect(hit(55, 90) == a && hit(25, 15) == nil)
    element.hitArea = .none
    #expect(hit(55, 90) == nil)
}

@Test func holesAreNotHit() {
    let ring = DiagramElementID("ring")
    func square(_ inset: Double, reversed: Bool) -> [SceneOutline.Command] {
        let low = inset, high = 40 - inset
        let points = [ScenePoint(x: low, y: low), .init(x: high, y: low), .init(x: high, y: high), .init(x: low, y: high)]
        let order = reversed ? points.reversed() : points
        return [.move(order[0])] + order.dropFirst().map { .line($0) } + [.close]
    }
    for (isEvenOdd, reversed) in [(true, false), (false, true)] {
        var shape = SceneShape(.path(square(0, reversed: false) + square(10, reversed: reversed)), fill: .color(red), element: ring)
        shape.isEvenOdd = isEvenOdd
        let hits = SceneHitTester(.init(size: .init(width: 40, height: 40), nodes: [.shape(shape)], elements: [.init(ring, role: "mark", label: "")]))
        #expect(hits.element(at: .init(x: 5, y: 20)) == ring && hits.element(at: .init(x: 20, y: 20)) == nil)
    }
}

@Test func thePointerTextComesFromTheDefinition() {
    let scene = scene()
    #expect(scene[a]?.pointerText == "A\n1" && scene[b]?.pointerText == "The second")
    #expect(scene[a]?.copyText == "A: 1" && scene[b]?.copyText == "B" && DiagramElement(a, role: "node", label: "").copyText == nil)
    #expect(DiagramElement(a, role: "node", label: "A", hint: "").pointerText == nil)
}

@Test func aHighlightIsPartOfTheStyle() throws {
    var style = DiagramStyle(accent: red)
    let before = try JSONEncoder().encode(style)
    #expect(!String(decoding: before, as: UTF8.self).contains("highlight"))
    style.highlight = .init(color: red, width: 3, othersOpacity: 0.5)
    #expect(try JSONDecoder().decode(DiagramStyle.self, from: JSONEncoder().encode(style)) == style)
    try style.validate()
    style.highlight?.othersOpacity = 2
    #expect(throws: DiagramError.self) { try style.validate() }
}
