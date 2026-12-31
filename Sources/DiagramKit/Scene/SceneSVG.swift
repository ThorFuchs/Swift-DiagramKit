// SPDX-License-Identifier: Apache-2.0
import Foundation

extension DiagramScene {
    /// The scene as a standalone SVG without scripts and links.
    ///
    /// Every painted part of an element is a `g` with `data-element` and `data-role`, and with the text for the
    /// pointer as its `title`, which browsers show where the SVG is part of the page. The first part also has the
    /// element's `id` and its data as `data-` attributes; the others are hidden from assistive technologies.
    ///
    /// Text stays text. The SVG names its fonts and doesn't embed them, so the viewer needs them.
    ///
    /// - Parameter idPrefix: What every `id` starts with, so that several drawings can share a page.
    public func svg(idPrefix: String = "") -> String { SceneSVGWriter(scene: self, prefix: idPrefix).document() }
}

private struct SceneSVGWriter {
    let scene: DiagramScene
    let prefix: String
    let elements: [DiagramElementID: DiagramElement]
    private var definitions = ""
    private var paints: [ScenePaint: String] = [:]
    private var clips: [SceneOutline: String] = [:]
    private var written: Set<DiagramElementID> = []

    init(scene: DiagramScene, prefix: String) {
        self.scene = scene
        self.prefix = prefix
        elements = Dictionary(scene.elements.map { ($0.id, $0) }) { first, _ in first }
    }

    func document() -> String {
        var writer = self
        let body = writer.markup(scene.nodes)
        let size = scene.size, width = number(size.width), height = number(size.height)
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" "
            + "role=\"\(scene.elements.isEmpty ? "img" : "graphics-document document")\""
        // The layout measured without optical sizes, see `SceneFont`.
        out += " style=\"font-optical-sizing:none\">\n"
        if !scene.title.isEmpty { out += "<title>\(escape(scene.title))</title>\n" }
        if !scene.summary.isEmpty { out += "<desc>\(escape(scene.summary))</desc>\n" }
        if !writer.definitions.isEmpty { out += "<defs>\n\(writer.definitions)</defs>\n" }
        if let background = scene.background { out += "<rect width=\"\(width)\" height=\"\(height)\"\(paint("fill", background))/>\n" }
        return out + body + "</svg>\n"
    }

    private mutating func markup(_ nodes: [SceneNode]) -> String {
        var out = "", open: DiagramElementID?
        for node in nodes {
            // Neighboring parts of an element share one `g`.
            if node.element != open {
                if open != nil { out += "</g>\n" }
                open = node.element
                if let open { out += start(open) }
            }
            out += markup(node)
        }
        return out + (open == nil ? "" : "</g>\n")
    }

    private mutating func start(_ id: DiagramElementID) -> String {
        let name = escape(prefix + id.description)
        guard let element = elements[id] else { return "<g data-element=\"\(name)\">\n" }
        var out = "<g"
        let isFirst = written.insert(id).inserted
        if isFirst { out += " id=\"\(name)\"" }
        out += " data-element=\"\(name)\" data-role=\"\(escape(element.role))\""
        if isFirst {
            out += " role=\"graphics-symbol\""
            var used: Set = ["element", "role"]
            for (key, value) in element.data.sorted(by: { $0.key < $1.key }) {
                var attribute = attributeName(key), count = 2
                while !used.insert(attribute).inserted { (attribute, count) = ("\(attributeName(key))-\(count)", count + 1) }
                out += " data-\(attribute)=\"\(escape(value))\""
            }
        } else {
            out += " aria-hidden=\"true\""
        }
        return out + ">\n" + (element.pointerText.map { "<title>\(escape($0))</title>\n" } ?? "")
    }

    /// Lowercase letters, digits and hyphens.
    private func attributeName(_ key: String) -> String {
        let name = String(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? Character($0) : "-" })
        return name.isEmpty ? "value" : name
    }

    private mutating func markup(_ node: SceneNode) -> String {
        switch node {
        case .shape(let shape): return self.shape(shape)
        case .text(let text): return self.text(text)
        case .image(let image):
            guard let picture = scene.resources.pictures[image.picture], let source = dataURL(picture) else { return "" }
            let f = image.frame
            return "<image x=\"\(number(f.x))\" y=\"\(number(f.y))\" width=\"\(number(f.width))\" height=\"\(number(f.height))\" "
                + "preserveAspectRatio=\"none\"\(clip(image.clip)) href=\"\(source)\"/>\n"
        case .group(let group):
            var out = "<g"
            if let t = group.transform { out += " transform=\"matrix(\([t.a, t.b, t.c, t.d, t.tx, t.ty].map { number($0, places: 6) }.joined(separator: " ")))\"" }
            if group.opacity < 1 { out += " opacity=\"\(number(max(0, group.opacity)))\"" }
            return out + clip(group.clip) + ">\n" + markup(group.nodes) + "</g>\n"
        }
    }

    private mutating func shape(_ shape: SceneShape) -> String {
        geometry(shape.outline) + fill(shape.fill) + (shape.isEvenOdd ? " fill-rule=\"evenodd\"" : "") + stroke(shape.stroke) + "/>\n"
    }

    private func geometry(_ outline: SceneOutline) -> String {
        switch outline {
        case .rect(let r, let corners) where corners.uniform != nil:
            let most = max(0, min(r.width, r.height) / 2), radius = corners.uniform.map { $0.isFinite ? min(max($0, 0), most) : 0 } ?? 0
            return "<rect x=\"\(number(r.x))\" y=\"\(number(r.y))\" width=\"\(number(r.width))\" height=\"\(number(r.height))\"" + (radius > 0 ? " rx=\"\(number(radius))\"" : "")
        case .ellipse(let r):
            return "<ellipse cx=\"\(number(r.center.x))\" cy=\"\(number(r.center.y))\" rx=\"\(number(r.width / 2))\" ry=\"\(number(r.height / 2))\""
        default: return "<path d=\"\(path(outline))\""
        }
    }

    private func path(_ outline: SceneOutline) -> String {
        outline.commands.map {
            switch $0 {
            case .move(let p): "M\(pair(p))"
            case .line(let p): "L\(pair(p))"
            case .curve(let a, let b, let p): "C\(pair(a)) \(pair(b)) \(pair(p))"
            case .close: "Z"
            }
        }.joined()
    }

    private mutating func text(_ text: SceneText) -> String {
        let font = scene.resources.fonts[text.font] ?? .init()
        let anchor = switch (text.anchor, text.isRightToLeft) {
        case (.center, _): "middle"
        case (.left, false), (.right, true): "start"
        case (.left, true), (.right, false): "end"
        }
        var out = "<text x=\"\(number(text.position.x))\" y=\"\(number(text.position.y))\""
        if anchor != "start" { out += " text-anchor=\"\(anchor)\"" }
        // Quotes in a name can't be written in every parser.
        let family = ([font.family].compactMap { $0 } + (font.fallbacks ?? [])).map { "'\($0.filter { !"'\"\\".contains($0) })', " }.joined()
        out += " font-family=\"\(escape(family))system-ui, sans-serif\" font-size=\"\(number(text.size))\""
        if font.weight != 400 { out += " font-weight=\"\(font.weight)\"" }
        if font.isItalic { out += " font-style=\"italic\"" }
        if !font.axes.isEmpty {
            let axes = font.axes.sorted { $0.key < $1.key }.map { "'\($0.key.filter { $0.isASCII && ($0.isLetter || $0.isNumber) })' \(number($0.value))" }
            out += " style=\"font-variation-settings:\(axes.joined(separator: ", "))\""
        }
        if text.tracking != 0 { out += " letter-spacing=\"\(number(text.tracking))\"" }
        if text.rotation != 0 { out += " transform=\"rotate(\(number(text.rotation)) \(number(text.position.x)) \(number(text.position.y)))\"" }
        if let language = text.language { out += " lang=\"\(escape(language))\" xml:lang=\"\(escape(language))\"" }
        if text.isRightToLeft { out += " direction=\"rtl\"" }
        out += paint("fill", text.color)
        if let halo = text.halo { out += stroke(halo) + " paint-order=\"stroke\"" }
        return out + " xml:space=\"preserve\">\(escape(text.string))</text>\n"
    }

    private func stroke(_ stroke: SceneStroke?) -> String {
        guard let stroke, stroke.width > 0 else { return "" }
        var out = paint("stroke", stroke.color) + " stroke-width=\"\(number(stroke.width))\""
        if !stroke.dash.isEmpty { out += " stroke-dasharray=\"\(stroke.dash.map { number($0) }.joined(separator: " "))\"" }
        if stroke.cap != .butt { out += " stroke-linecap=\"\(stroke.cap.rawValue)\"" }
        if stroke.join != .miter { out += " stroke-linejoin=\"\(stroke.join.rawValue)\"" }
        return out
    }

    private mutating func fill(_ fill: ScenePaint?) -> String {
        guard let fill else { return " fill=\"none\"" }
        if case .color(let color) = fill { return paint("fill", color) }
        if let id = paints[fill] { return " fill=\"url(#\(id))\"" }
        let id = escape("\(prefix)paint-\(paints.count + 1)")
        func stops(_ stops: [ScenePaint.Stop]) -> String {
            stops.map { "<stop offset=\"\(number($0.offset))\"\(paint("stop", $0.color, "stop-color"))/>" }.joined()
        }
        switch fill {
        case .color: break
        case .linear(let from, let to, let colors):
            definitions += "<linearGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" x1=\"\(number(from.x))\" y1=\"\(number(from.y))\" "
                + "x2=\"\(number(to.x))\" y2=\"\(number(to.y))\">\(stops(colors))</linearGradient>\n"
        case .radial(let center, let radius, let colors):
            definitions += "<radialGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" cx=\"\(number(center.x))\" cy=\"\(number(center.y))\" "
                + "r=\"\(number(radius))\">\(stops(colors))</radialGradient>\n"
        case .pattern(let name):
            guard let tile = scene.resources.tiles[name] else { return " fill=\"none\"" }
            var shapes = ""
            for shape in tile.shapes { shapes += self.shape(shape.withoutPattern) }
            definitions += "<pattern id=\"\(id)\" patternUnits=\"userSpaceOnUse\" width=\"\(number(tile.size.width))\" height=\"\(number(tile.size.height))\">\n"
                + shapes + "</pattern>\n"
        }
        paints[fill] = id
        return " fill=\"url(#\(id))\""
    }

    private mutating func clip(_ outline: SceneOutline?) -> String {
        guard let outline else { return "" }
        if let id = clips[outline] { return " clip-path=\"url(#\(id))\"" }
        let id = escape("\(prefix)clip-\(clips.count + 1)")
        definitions += "<clipPath id=\"\(id)\">\(geometry(outline))/></clipPath>\n"
        clips[outline] = id
        return " clip-path=\"url(#\(id))\""
    }

    private func dataURL(_ picture: ScenePicture) -> String? {
        if let svg = picture.svg { return "data:image/svg+xml;base64,\(Data(svg.utf8).base64EncodedString())" }
        if let png = picture.png { return "data:image/png;base64,\(Data(png).base64EncodedString())" }
        return picture.jpeg.map { "data:image/jpeg;base64,\(Data($0).base64EncodedString())" }
    }

    private func paint(_ attribute: String, _ color: DiagramColor, _ name: String? = nil) -> String {
        " \(name ?? attribute)=\"\(color.opaqueHex)\"" + (color.alpha == 255 ? "" : " \(attribute)-opacity=\"\(number(Double(color.alpha) / 255, places: 4))\"")
    }

    private func pair(_ p: ScenePoint) -> String { "\(number(p.x)),\(number(p.y))" }

    /// Never an exponent. A value that isn't finite becomes 0.
    private func number(_ value: Double, places: Int = 3) -> String {
        guard value.isFinite, abs(value) < 1e9 else { return "0" }
        let unit = (0..<places).reduce(1) { result, _ in result * 10 }
        let scaled = Int((value * Double(unit)).rounded()), fraction = abs(scaled) % unit
        let whole = "\(scaled < 0 ? "-" : "")\(abs(scaled) / unit)"
        guard fraction > 0 else { return whole }
        var digits = String(unit + fraction).dropFirst()
        while digits.last == "0" { digits.removeLast() }
        return "\(whole).\(digits)"
    }

    /// Escapes markup and drops characters that XML 1.0 can't contain.
    private func escape(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result += "&#\(scalar.value);"
            case _ where scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: break
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

extension SceneNode {
    /// The element that the node is a part of. A group has none, its nodes do.
    public var element: DiagramElementID? {
        switch self {
        case .shape(let shape): shape.element
        case .text(let text): text.element
        case .image(let image): image.element
        case .group: nil
        }
    }
}

extension SceneShape {
    /// Without a pattern, which a tile can't hold.
    var withoutPattern: SceneShape {
        guard case .pattern = fill else { return self }
        var shape = self
        shape.fill = nil
        return shape
    }
}
