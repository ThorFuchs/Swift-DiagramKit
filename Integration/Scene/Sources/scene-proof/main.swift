// SPDX-License-Identifier: Apache-2.0
// scene-proof <examples of Swift-Graph-Graphics> <output folder>
//
// Lays every example out with two fonts of the catalogue and writes the SVG. On the Mac it also draws the view and the
// PDF from the SVG, and fails where text is wider than measured or where the two drawings differ.
import DiagramKit
import Foundation
import GraphGraphicsCore
import GraphGraphicsScene
import Typography
#if canImport(CoreText)
import CoreText
import DiagramKitUI
import ImageIO
import UniformTypeIdentifiers
import VectorKit
#endif

guard CommandLine.arguments.count == 3 else { print("usage: scene-proof <examples> <output>"); exit(2) }
let examples = URL(fileURLWithPath: CommandLine.arguments[1]), output = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let resolver = try FaceResolver.bundled()
var failures = 0

struct Measure {
    let request: FaceRequest
    func width(_ text: String) -> Double { (try? resolver.measure(text, script: .automatic, with: request).width) ?? 0 }
    func width(lines: String) -> Double { lines.split(separator: "\n").map { width(String($0)) }.max() ?? 0 }

    /// The input of a layout with boxes that fit the text in this font.
    func fitted(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(fitted) }
        guard var object = value as? [String: Any] else { return value }
        for (key, part) in object { object[key] = fitted(part) }
        guard let width = object["width"] as? Double else { return object }
        if let words = object["text"] as? String {
            object["width"] = self.width(lines: words).rounded(.up)
        } else if let words = object["label"] as? String, !words.isEmpty {
            object["width"] = max(width, self.width(lines: words).rounded(.up) + (object["symbol"] == nil ? 0 : GraphSymbol.size + GraphSymbol.spacing) + 16)
        }
        return object
    }
}

func graph(_ name: String, _ measure: Measure) throws -> GraphScene {
    let data = try Data(contentsOf: examples.appendingPathComponent(name + ".json"))
    func place<Layout: GraphLayoutProvider>(_ layout: Layout) throws -> GraphScene where Layout.Input: Decodable {
        let fitted = try JSONSerialization.data(withJSONObject: measure.fitted(JSONSerialization.jsonObject(with: data)))
        return try layout.layout(JSONDecoder().decode(Layout.Input.self, from: fitted))
    }
    return switch name {
    case "tree": try place(MindMapLayout())
    case "tournament-bracket": try place(TournamentBracketLayout())
    case "structured-data": try place(StructuredDataLayout())
    case "cause-effect": try place(CauseEffectLayout())
    case "containment": try place(ContainmentLayout())
    case "process-cycle": try place(ProcessCycleLayout())
    case "organization-chart": try place(OrganizationChartLayout())
    case "family-tree": try place(FamilyTreeLayout())
    case "ring-network": try place(RingNetworkLayout())
    case "bipartite-network": try place(BipartiteNetworkLayout())
    case "bundled-network": try place(BundledNetworkLayout())
    case "causal-loop": try place(CausalLoopLayout())
    case "decision-tree": try place(DecisionTreeLayout())
    case "fault-tree": try place(FaultTreeLayout())
    case "bow-tie": try place(BowTieLayout())
    default: try place(TableGraphLayout())
    }
}

let names = ["tree", "tournament-bracket", "structured-data", "cause-effect", "containment", "process-cycle", "organization-chart", "family-tree",
             "ring-network", "bipartite-network", "bundled-network", "causal-loop", "decision-tree", "fault-tree", "bow-tie", "entity-relationship", "data-lineage"]

for (family, weight) in [("Inter", 500), ("Source Sans 3", 400)] {
    guard let query = resolver.query(familyNamed: family) else { print("no font \(family)"); exit(1) }
    let measure = Measure(request: try FaceRequest(query, weight: weight, size: 12)), face = try resolver.outlineFace(measure.request)
    let folder = output.appendingPathComponent(family.replacingOccurrences(of: " ", with: "-"))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try face.fontData.write(to: folder.appendingPathComponent("font.ttf"))
    #if canImport(CoreText)
    let fonts = SceneFonts { font, size in
        guard let name = font.family, let query = resolver.query(familyNamed: name), let request = try? FaceRequest(query, weight: font.weight, size: size) else { return nil }
        return try? resolver.outlineFace(request).coreTextFont(size: size)
    }
    let renderer = VectorRenderer(fonts: try .init(fonts: [face.fontData], sansSerif: 0))
    #endif
    for name in names {
        var style = GraphStyle.light
        style.background = .init(hex: 0xFFFFFF)
        style.font = .init(name: family, size: 12)
        let graph = try graph(name, measure)
        let scene = DiagramScene(graph, style: style, font: .init(family: family, weight: weight), title: name, measure: { measure.width($0) })
        let svg = scene.svg()
        try svg.write(to: folder.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
        try SVGExporter(style: style).svg(graph).write(to: folder.appendingPathComponent(name + ".before.svg"), atomically: true, encoding: .utf8)
        #if canImport(CoreText)
        var worst = 0.0
        // One font can't draw these, so the view and the PDF take different ones. It needs a common list of fallbacks.
        let missing = Set(scene.nodes.flatMap { node in
            if case .text(let text) = node { text.string.unicodeScalars.filter { !$0.properties.isWhitespace && face.glyphID(for: $0) == nil }.map(String.init) } else { [] }
        }).sorted()
        for case .text(let text) in scene.nodes {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.string, attributes: [.init(kCTFontAttributeName as String): fonts.font(scene.resources.fonts[text.font]!, size: text.size)]))
            worst = max(worst, abs(CTLineGetTypographicBounds(line, nil, nil, nil) - text.width))
        }
        let pdf = try renderer.pdf(from: svg)
        try pdf.data.write(to: folder.appendingPathComponent(name + ".pdf"))
        guard let view = ScenePainter(scene, fonts: fonts).image(), let printed = bitmap(pdf.data, width: view.width, height: view.height) else { failures += 1; print("FAIL \(name): no image"); continue }
        try save(view, to: folder.appendingPathComponent(name + ".view.png"))
        try save(printed, to: folder.appendingPathComponent(name + ".pdf.png"))
        let share = difference(view, printed), isGood = worst < 0.25 && share < 0.002
        if !isGood { failures += 1 }
        print("\(isGood ? "ok  " : "FAIL") \(family) \(name): text off by at most \(String(format: "%.3f", worst)) pt, \(String(format: "%.3f", share * 100)) % of the pixels differ" + (missing.isEmpty ? "" : ", not in the font: \(missing.joined())"))
        #else
        print("\(family) \(name): \(svg.utf8.count) bytes")
        #endif
    }
}
exit(failures == 0 ? 0 : 1)

#if canImport(CoreText)
func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func bitmap(_ pdf: Data, width: Int, height: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: pdf as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { return nil }
    let context = context(width, height), box = page.getBoxRect(.mediaBox)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill([CGRect(x: 0, y: 0, width: width, height: height)])
    context.translateBy(x: 0, y: Double(height) - 2 * box.height)
    context.scaleBy(x: 2, y: 2)
    context.drawPDFPage(page)
    return context.makeImage()
}

/// The share of pixels that are far from every pixel at the same place or right beside it in the other image, so that smoothing doesn't count.
func difference(_ a: CGImage, _ b: CGImage) -> Double {
    func grays(_ image: CGImage) -> [Int] {
        let context = context(image.width, image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<image.width * image.height).map { (Int(bytes[$0 * 4]) + Int(bytes[$0 * 4 + 1]) + Int(bytes[$0 * 4 + 2])) / 3 }
    }
    let width = a.width, height = a.height, one = grays(a), two = grays(b)
    func far(_ x: Int, _ y: Int, _ from: [Int], _ to: [Int]) -> Bool {
        let value = from[y * width + x]
        for row in max(0, y - 1)...min(height - 1, y + 1) {
            for column in max(0, x - 1)...min(width - 1, x + 1) where abs(to[row * width + column] - value) <= 64 { return false }
        }
        return true
    }
    var count = 0
    for y in 0..<height { for x in 0..<width where far(x, y, one, two) || far(x, y, two, one) { count += 1 } }
    return Double(count) / Double(width * height)
}

func save(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}
#endif
