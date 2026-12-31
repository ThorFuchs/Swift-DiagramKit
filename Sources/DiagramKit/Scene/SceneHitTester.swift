// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Finds the elements of a scene by position. Make it once per scene; it keeps the flattened outlines.
public struct SceneHitTester: Sendable {
    /// One painted part of an element, in scene coordinates.
    private struct Part: Sendable {
        var element: DiagramElementID
        var lines: [[ScenePoint]]
        var isFilled: Bool
        var isEvenOdd = false
        /// Half the width of the stroke, or nil without one.
        var reach: Double?
        var box: SceneRect
        var clips: [(lines: [[ScenePoint]], box: SceneRect)] = []
    }

    private let parts: [Part]
    private let frames: [DiagramElementID: SceneRect]
    /// The elements that ``element(at:tolerance:)`` can find, by their lowest part, back to front.
    public let paintOrder: [DiagramElementID]

    public init(_ scene: DiagramScene) {
        var parts: [Part] = [], frames: [DiagramElementID: SceneRect] = [:], order: [DiagramElementID] = [], seen: Set<DiagramElementID> = []
        let elements = Dictionary(scene.elements.map { ($0.id, $0) }) { first, _ in first }

        func add(_ id: DiagramElementID?, _ lines: [[ScenePoint]], filled: Bool, evenOdd: Bool = false, reach: Double?, clips: [(lines: [[ScenePoint]], box: SceneRect)]) {
            guard let id, let element = elements[id], let box = SceneRect(around: lines.joined()) else { return }
            let outer = box.expanded(by: reach ?? 0)
            frames[id] = frames[id]?.union(outer) ?? outer
            switch element.hitArea {
            case .none: return
            case .drawn: parts.append(.init(element: id, lines: lines, isFilled: filled, isEvenOdd: evenOdd, reach: reach, box: outer, clips: clips))
            case .outline(let outline):
                // At the place of its lowest part, once.
                guard !seen.contains(id) else { return }
                let lines = outline.flattened()
                guard let box = SceneRect(around: lines.joined()) else { return }
                parts.append(.init(element: id, lines: lines, isFilled: true, reach: nil, box: box))
            }
            if seen.insert(id).inserted { order.append(id) }
        }
        func visit(_ nodes: [SceneNode], _ transform: SceneTransform?, _ clips: [(lines: [[ScenePoint]], box: SceneRect)]) {
            func clipped(by outline: SceneOutline?, _ transform: SceneTransform?) -> [(lines: [[ScenePoint]], box: SceneRect)] {
                guard let outline else { return clips }
                let lines = outline.flattened(transform)
                return clips + [(lines, SceneRect(around: lines.joined()) ?? .init(x: 0, y: 0, width: -1, height: -1))]
            }
            for node in nodes {
                switch node {
                case .shape(let shape):
                    guard shape.fill != nil || shape.stroke != nil else { continue }
                    add(shape.element, shape.outline.flattened(transform), filled: shape.fill != nil, evenOdd: shape.isEvenOdd,
                        reach: shape.stroke.map { $0.width / 2 * (transform?.scale ?? 1) }, clips: clips)
                case .text(let text):
                    let turned = text.rotation == 0 ? transform : SceneTransform(degrees: text.rotation, around: text.position).followed(by: transform ?? .init())
                    add(text.element, SceneOutline.rect(text.frame).flattened(turned), filled: true, reach: nil, clips: clips)
                case .image(let image):
                    add(image.element, SceneOutline.rect(image.frame).flattened(transform), filled: true, reach: nil, clips: clipped(by: image.clip, transform))
                case .group(let group):
                    let inner = group.transform.map { $0.followed(by: transform ?? .init()) } ?? transform
                    visit(group.nodes, inner, clipped(by: group.clip, inner))
                }
            }
        }
        visit(scene.nodes, nil, [])
        self.parts = parts
        self.frames = frames
        paintOrder = order
    }

    /// The topmost element at a point. A line counts within `tolerance` of its edge, unless something above it is hit exactly.
    /// Divide a tolerance in view points by the scale of the view.
    public func element(at point: ScenePoint, tolerance: Double = 4) -> DiagramElementID? {
        var near: (element: DiagramElementID, distance: Double)?
        for part in parts.reversed() where part.box.expanded(by: tolerance).contains(point) {
            guard part.clips.allSatisfy({ $0.box.contains(point) && Self.contains($0.lines, point, evenOdd: false) }) else { continue }
            if part.isFilled, Self.contains(part.lines, point, evenOdd: part.isEvenOdd) { return near?.element ?? part.element }
            guard let reach = part.reach else { continue }
            let distance = Self.distance(from: part.lines, to: point) - reach
            if distance <= tolerance, distance < near?.distance ?? .infinity { near = (part.element, distance) }
        }
        return near?.element
    }

    /// The box around everything that is drawn for an element.
    public func frame(of element: DiagramElementID) -> SceneRect? { frames[element] }

    /// The parts that ``element(at:tolerance:)`` tests, as polylines, without the clips of their groups.
    /// `reach` is half the width of a stroke.
    package func outlines(of element: DiagramElementID) -> [(lines: [[ScenePoint]], isFilled: Bool, reach: Double?)] {
        parts.filter { $0.element == element }.map { ($0.lines, $0.isFilled, $0.reach) }
    }

    private static func contains(_ lines: [[ScenePoint]], _ p: ScenePoint, evenOdd: Bool) -> Bool {
        var winding = 0, crossings = 0
        for line in lines {
            // An open outline is filled as if it were closed.
            for (a, b) in zip(line, line.dropFirst() + line.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
                guard p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) else { continue }
                crossings += 1
                winding += b.y > a.y ? 1 : -1
            }
        }
        return evenOdd ? crossings % 2 == 1 : winding != 0
    }

    private static func distance(from lines: [[ScenePoint]], to p: ScenePoint) -> Double {
        var best = Double.infinity
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
                let t = length > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1) : 0
                let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
                best = min(best, x * x + y * y)
            }
        }
        return best.squareRoot()
    }
}

extension SceneText {
    /// The box around the unturned line, with the usual height of letters above and below the baseline.
    var frame: SceneRect {
        let left = switch anchor {
        case .left: position.x
        case .center: position.x - width / 2
        case .right: position.x - width
        }
        return .init(x: left, y: position.y - 0.95 * size, width: width, height: 1.2 * size)
    }
}
