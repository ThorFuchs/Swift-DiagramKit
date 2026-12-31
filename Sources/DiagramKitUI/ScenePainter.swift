// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreText)
import CoreGraphics
import CoreText
import DiagramKit
import Foundation
import ImageIO

/// Draws a scene with Core Graphics. ``DiagramSceneView`` uses it; exports come from ``DiagramKit/DiagramScene/svg(idPrefix:)``.
public struct ScenePainter {
    public let scene: DiagramScene
    private let fonts: SceneFonts

    public init(_ scene: DiagramScene, fonts: SceneFonts = .system) {
        self.scene = scene
        self.fonts = fonts
    }

    /// Draws in scene coordinates. The y axis of the context must point down.
    /// - Parameter selection: The element to mark. The drawing keeps its order.
    public func draw(in context: CGContext, selection: DiagramElementID? = nil, highlight: DiagramHighlight = .init()) {
        if let background = scene.background {
            context.setFillColor(background.cgColor)
            context.fill([CGRect(x: 0, y: 0, width: scene.size.width, height: scene.size.height)])
        }
        guard let selection, let element = scene[selection] else { return draw(scene.nodes, mark: nil, in: context) }
        // What belongs to the selection keeps its color: both ends of a connection, and the parts of a group.
        var clear = Set([selection] + element.related)
        var parents = [selection]
        while let parent = parents.popLast() {
            for child in scene.elements where child.parent == parent && clear.insert(child.id).inserted { parents.append(child.id) }
        }
        draw(scene.nodes, mark: .init(element: selection, isLine: isLine(selection), clear: clear, highlight: highlight), in: context)
    }

    /// The scene as an sRGB bitmap with `scale` pixels per point, for previews and tests.
    public func image(scale: Double = 2, selection: DiagramElementID? = nil, highlight: DiagramHighlight = .init()) -> CGImage? {
        let width = (scene.size.width * scale).rounded(.up), height = (scene.size.height * scale).rounded(.up)
        guard scale > 0, width >= 1, height >= 1, width * height <= Double(DiagramArtwork.maximumPixelCount),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // A size with fractions ends inside the last pixels, which would stay half transparent.
        if let background = scene.background {
            context.setFillColor(background.cgColor)
            context.fill([CGRect(x: 0, y: 0, width: width, height: height)])
        }
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: scale, y: -scale)
        draw(in: context, selection: selection, highlight: highlight)
        return context.makeImage()
    }

    /// Whether an element is a line, such as a connection with its arrowhead: its lowest shape has no fill.
    private func isLine(_ element: DiagramElementID) -> Bool {
        func first(_ nodes: [SceneNode]) -> SceneShape? {
            for node in nodes {
                switch node {
                case .shape(let shape) where shape.element == element: return shape
                case .group(let group): if let shape = first(group.nodes) { return shape }
                default: break
                }
            }
            return nil
        }
        return first(scene.nodes).map { $0.fill == nil } ?? false
    }

    private struct Mark {
        var element: DiagramElementID
        var isLine: Bool
        var clear: Set<DiagramElementID>
        var highlight: DiagramHighlight
    }

    private func draw(_ nodes: [SceneNode], mark: Mark?, in context: CGContext) {
        for node in nodes {
            if case .group(let group) = node {
                context.saveGState()
                if let t = group.transform { context.concatenate(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty)) }
                if let clip = group.clip { context.addPath(clip.cgPath); context.clip() }
                let isLayer = group.opacity < 1
                if isLayer { context.setAlpha(max(0, group.opacity)); context.beginTransparencyLayer(auxiliaryInfo: nil) }
                draw(group.nodes, mark: mark, in: context)
                if isLayer { context.endTransparencyLayer() }
                context.restoreGState()
                continue
            }
            // Parts of no element, such as grid lines, stay as they are: they explain the selected one.
            let fades = mark.map { mark in node.element.map { !mark.clear.contains($0) } ?? false } ?? false
            context.saveGState()
            if fades, let mark {
                context.setAlpha(min(max(mark.highlight.othersOpacity, 0), 1))
                context.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            let selected = mark.flatMap { $0.element == node.element ? $0 : nil }
            switch node {
            case .shape(let shape): draw(selected.map { marked(shape, $0) } ?? shape, in: context)
            case .text(let text): draw(text, in: context)
            case .image(let image): draw(image, in: context)
            case .group: break
            }
            if fades { context.endTransparencyLayer() }
            context.restoreGState()
        }
    }

    /// A line and its arrowheads change their color. An area keeps it and gets a border; what lies on it, such as a symbol, stays.
    private func marked(_ shape: SceneShape, _ mark: Mark) -> SceneShape {
        let color = mark.highlight.color ?? .init(red: 0x0A, green: 0x84, blue: 0xFF), width = mark.highlight.width
        var shape = shape
        if mark.isLine {
            if shape.fill != nil { shape.fill = .color(color) }
            shape.stroke?.color = color
            if shape.fill == nil { shape.stroke?.width += width }
        } else if shape.fill != nil {
            var border = shape.stroke ?? .init(color, width: 0)
            border.color = color
            border.width = max(border.width, width)
            shape.stroke = border
        }
        return shape
    }

    private func draw(_ shape: SceneShape, in context: CGContext) {
        let path = shape.outline.cgPath
        if let fill = shape.fill {
            draw(fill, in: path, evenOdd: shape.isEvenOdd, context: context)
        }
        guard let stroke = shape.stroke, stroke.width > 0 else { return }
        context.addPath(path)
        set(stroke, in: context)
        context.strokePath()
    }

    private func set(_ stroke: SceneStroke, in context: CGContext) {
        context.setStrokeColor(stroke.color.cgColor)
        context.setLineWidth(stroke.width)
        context.setLineCap(stroke.cap == .round ? .round : stroke.cap == .square ? .square : .butt)
        context.setLineJoin(stroke.join == .round ? .round : stroke.join == .bevel ? .bevel : .miter)
        // SVG's default.
        context.setMiterLimit(4)
        context.setLineDash(phase: 0, lengths: stroke.dash.map { CGFloat($0) })
    }

    private func draw(_ paint: ScenePaint, in path: CGPath, evenOdd: Bool, context: CGContext) {
        let rule: CGPathFillRule = evenOdd ? .evenOdd : .winding
        if case .color(let color) = paint {
            context.addPath(path)
            context.setFillColor(color.cgColor)
            context.fillPath(using: rule)
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path)
        context.clip(using: rule)
        let ends: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        switch paint {
        case .color: break
        case .linear(let from, let to, let stops):
            guard let gradient = Self.gradient(stops) else { return }
            context.drawLinearGradient(gradient, start: from.cgPoint, end: to.cgPoint, options: ends)
        case .radial(let center, let radius, let stops):
            guard let gradient = Self.gradient(stops) else { return }
            context.drawRadialGradient(gradient, startCenter: center.cgPoint, startRadius: 0, endCenter: center.cgPoint, endRadius: radius, options: ends)
        case .pattern(let name):
            guard let tile = scene.resources.tiles[name] else { return }
            draw(tile, in: path.boundingBoxOfPath, context: context)
        }
    }

    private static func gradient(_ stops: [ScenePaint.Stop]) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(colorsSpace: space, colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map { CGFloat($0.offset) })
    }

    /// Paths instead of a pattern of Core Graphics, which would ignore the zoom and offset of a canvas.
    private func draw(_ tile: SceneTile, in box: CGRect, context: CGContext) {
        let width = tile.size.width, height = tile.size.height
        guard width > 0, height > 0, !box.isNull, box.width / width * box.height / height < 250_000 else { return }
        let columns = Int((box.minX / width).rounded(.down))...Int((box.maxX / width).rounded(.down))
        let rows = Int((box.minY / height).rounded(.down))...Int((box.maxY / height).rounded(.down))
        // One path for all copies of a shape, so that neighbors meet without a seam.
        for shape in tile.shapes {
            let copy = shape.outline.cgPath, all = CGMutablePath()
            for row in rows {
                for column in columns { all.addPath(copy, transform: .init(translationX: Double(column) * width, y: Double(row) * height)) }
            }
            if case .color(let color) = shape.fill {
                context.addPath(all)
                context.setFillColor(color.cgColor)
                context.fillPath(using: shape.isEvenOdd ? .evenOdd : .winding)
            }
            if let stroke = shape.stroke, stroke.width > 0 {
                context.addPath(all)
                set(stroke, in: context)
                context.strokePath()
            }
        }
    }

    /// The width that a text gets here, to compare with the one that the layout measured.
    public func width(of text: SceneText) -> Double { CTLineGetTypographicBounds(line(text), nil, nil, nil) }

    /// - Parameter isOutline: The color comes from the context, not from the text.
    private func line(_ text: SceneText, isOutline: Bool = false) -> CTLine {
        let named = scene.resources.fonts[text.font] ?? .init()
        var attributes: [CFString: Any] = [kCTFontAttributeName: fonts.font(named, size: text.size)]
        attributes[isOutline ? kCTForegroundColorFromContextAttributeName : kCTForegroundColorAttributeName] = isOutline ? true : text.color.cgColor
        if text.tracking != 0 { attributes[kCTKernAttributeName] = text.tracking }
        if let language = text.language { attributes[kCTLanguageAttributeName] = language }
        if text.isRightToLeft { attributes[kCTWritingDirectionAttributeName] = [NSNumber(value: Int(CTWritingDirection.rightToLeft.rawValue) | kCTWritingDirectionEmbedding)] }
        let string = CFAttributedStringCreateMutable(nil, 0)!
        CFAttributedStringReplaceString(string, CFRange(location: 0, length: 0), text.string as CFString)
        CFAttributedStringSetAttributes(string, CFRange(location: 0, length: CFAttributedStringGetLength(string)), attributes as CFDictionary, true)
        for part in fonts.replacements(in: text.string, named, size: text.size) { CFAttributedStringSetAttribute(string, part.range, kCTFontAttributeName, part.font) }
        return CTLineCreateWithAttributedString(string)
    }

    private func draw(_ text: SceneText, in context: CGContext) {
        let letters = line(text), width = CTLineGetTypographicBounds(letters, nil, nil, nil)
        let start = switch text.anchor {
        case .left: 0.0
        case .center: -width / 2
        case .right: -width
        }
        context.translateBy(x: text.position.x, y: text.position.y)
        context.rotate(by: text.rotation * .pi / 180)
        // Core Text draws upwards.
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        if let halo = text.halo, halo.width > 0 {
            set(halo, in: context)
            context.setTextDrawingMode(.stroke)
            context.textPosition = CGPoint(x: start, y: 0)
            CTLineDraw(line(text, isOutline: true), context)
            context.setTextDrawingMode(.fill)
        }
        context.textPosition = CGPoint(x: start, y: 0)
        CTLineDraw(letters, context)
    }

    private func draw(_ image: SceneImage, in context: CGContext) {
        guard let picture = scene.resources.pictures[image.picture] else { return }
        if let clip = image.clip { context.addPath(clip.cgPath); context.clip() }
        let frame = image.frame
        context.translateBy(x: frame.x, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        if let pdf = picture.pdf, let provider = CGDataProvider(data: Data(pdf) as CFData), let page = CGPDFDocument(provider)?.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { return }
            context.scaleBy(x: frame.width / box.width, y: frame.height / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
        } else if let pixels = picture.png ?? picture.jpeg, let source = CGImageSourceCreateWithData(Data(pixels) as CFData, nil),
                  let bitmap = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            context.interpolationQuality = .high
            context.draw(bitmap, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        }
    }
}

extension DiagramColor {
    var cgColor: CGColor { CGColor(srgbRed: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: Double(alpha) / 255) }
}

extension ScenePoint {
    var cgPoint: CGPoint { .init(x: x, y: y) }
}

extension SceneOutline {
    var cgPath: CGPath {
        let path = CGMutablePath()
        for command in commands {
            switch command {
            case .move(let p): path.move(to: p.cgPoint)
            case .line(let p): path.addLine(to: p.cgPoint)
            case .curve(let a, let b, let p): path.addCurve(to: p.cgPoint, control1: a.cgPoint, control2: b.cgPoint)
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
#endif
