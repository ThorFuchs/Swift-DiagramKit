// SPDX-License-Identifier: Apache-2.0
import Foundation

public struct ScenePoint: Hashable, Sendable, Codable {
    public var x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct SceneSize: Hashable, Sendable, Codable {
    public var width, height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct SceneRect: Hashable, Sendable, Codable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var center: ScenePoint { .init(x: x + width / 2, y: y + height / 2) }

    public func contains(_ point: ScenePoint) -> Bool { point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY }

    /// Larger by `distance` on every side.
    public func expanded(by distance: Double) -> SceneRect {
        .init(x: x - distance, y: y - distance, width: width + 2 * distance, height: height + 2 * distance)
    }

    public func union(_ other: SceneRect) -> SceneRect {
        let left = min(x, other.x), top = min(y, other.y)
        return .init(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }

    /// The box around points, or nil without one.
    init?(around points: some Sequence<ScenePoint>) {
        var box: (Double, Double, Double, Double)?
        for p in points { box = box.map { (min($0.0, p.x), min($0.1, p.y), max($0.2, p.x), max($0.3, p.y)) } ?? (p.x, p.y, p.x, p.y) }
        guard let box else { return nil }
        self.init(x: box.0, y: box.1, width: box.2 - box.0, height: box.3 - box.1)
    }
}

/// Maps (x, y) to (a·x + c·y + tx, b·x + d·y + ty), as `matrix` in SVG and `CGAffineTransform` do.
public struct SceneTransform: Hashable, Sendable, Codable {
    public var a, b, c, d, tx, ty: Double

    public init(a: Double = 1, b: Double = 0, c: Double = 0, d: Double = 1, tx: Double = 0, ty: Double = 0) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    /// Turned clockwise around a point.
    public init(degrees: Double, around center: ScenePoint) {
        let radians = degrees * .pi / 180, cosine = cos(radians), sine = sin(radians)
        self.init(a: cosine, b: sine, c: -sine, d: cosine,
                  tx: center.x - cosine * center.x + sine * center.y, ty: center.y - sine * center.x - cosine * center.y)
    }

    public func apply(to p: ScenePoint) -> ScenePoint { .init(x: a * p.x + c * p.y + tx, y: b * p.x + d * p.y + ty) }

    /// First this transform, then `outer`.
    public func followed(by outer: SceneTransform) -> SceneTransform {
        let origin = outer.apply(to: .init(x: tx, y: ty))
        return .init(a: outer.a * a + outer.c * b, b: outer.b * a + outer.d * b, c: outer.a * c + outer.c * d, d: outer.b * c + outer.d * d,
                     tx: origin.x, ty: origin.y)
    }

    /// How much it enlarges lengths, on average.
    var scale: Double { abs(a * d - b * c).squareRoot() }
}

/// The edge of a shape.
public enum SceneOutline: Hashable, Sendable, Codable {
    /// One step of a path. Convert arcs and quadratic curves to cubic ones.
    public enum Command: Hashable, Sendable, Codable {
        case move(ScenePoint)
        case line(ScenePoint)
        case curve(ScenePoint, ScenePoint, to: ScenePoint)
        case close
    }

    public struct Corners: Hashable, Sendable, Codable {
        public var topLeft, topRight, bottomRight, bottomLeft: Double

        public init(topLeft: Double = 0, topRight: Double = 0, bottomRight: Double = 0, bottomLeft: Double = 0) {
            self.topLeft = topLeft
            self.topRight = topRight
            self.bottomRight = bottomRight
            self.bottomLeft = bottomLeft
        }

        public init(_ radius: Double) { self.init(topLeft: radius, topRight: radius, bottomRight: radius, bottomLeft: radius) }

        /// The common radius, or nil if the corners differ.
        var uniform: Double? { topLeft == topRight && topRight == bottomRight && bottomRight == bottomLeft ? topLeft : nil }
    }

    /// A radius takes at most half of the shorter side.
    case rect(SceneRect, corners: Corners = .init())
    case ellipse(SceneRect)
    case path([Command])

    /// Any outline as a path.
    public var commands: [Command] {
        /// The usual share of the radius for a quarter of a circle.
        let round = 0.5522847498
        func p(_ x: Double, _ y: Double) -> ScenePoint { .init(x: x, y: y) }
        switch self {
        case .path(let commands): return commands
        case .ellipse(let r):
            let m = r.center, dx = r.width / 2 * round, dy = r.height / 2 * round
            return [.move(p(r.maxX, m.y)),
                    .curve(p(r.maxX, m.y + dy), p(m.x + dx, r.maxY), to: p(m.x, r.maxY)), .curve(p(m.x - dx, r.maxY), p(r.x, m.y + dy), to: p(r.x, m.y)),
                    .curve(p(r.x, m.y - dy), p(m.x - dx, r.y), to: p(m.x, r.y)), .curve(p(m.x + dx, r.y), p(r.maxX, m.y - dy), to: p(r.maxX, m.y)), .close]
        case .rect(let r, let corners):
            let most = max(0, min(r.width, r.height) / 2), k = 1 - round
            let (tl, tr, br, bl) = (limited(corners.topLeft, most), limited(corners.topRight, most), limited(corners.bottomRight, most), limited(corners.bottomLeft, most))
            var path: [Command] = [.move(p(r.x + tl, r.y)), .line(p(r.maxX - tr, r.y))]
            if tr > 0 { path.append(.curve(p(r.maxX - k * tr, r.y), p(r.maxX, r.y + k * tr), to: p(r.maxX, r.y + tr))) }
            path.append(.line(p(r.maxX, r.maxY - br)))
            if br > 0 { path.append(.curve(p(r.maxX, r.maxY - k * br), p(r.maxX - k * br, r.maxY), to: p(r.maxX - br, r.maxY))) }
            path.append(.line(p(r.x + bl, r.maxY)))
            if bl > 0 { path.append(.curve(p(r.x + k * bl, r.maxY), p(r.x, r.maxY - k * bl), to: p(r.x, r.maxY - bl))) }
            path.append(.line(p(r.x, r.y + tl)))
            if tl > 0 { path.append(.curve(p(r.x, r.y + k * tl), p(r.x + k * tl, r.y), to: p(r.x + tl, r.y))) }
            return path + [.close]
        }
    }

    private func limited(_ radius: Double, _ most: Double) -> Double { radius.isFinite ? min(max(radius, 0), most) : 0 }

    /// The outline as polylines. A closed one ends where it starts.
    func flattened(_ transform: SceneTransform? = nil, steps: Int = 12) -> [[ScenePoint]] {
        var lines: [[ScenePoint]] = [], line: [ScenePoint] = []
        func at(_ p: ScenePoint) -> ScenePoint { transform?.apply(to: p) ?? p }
        for command in commands {
            switch command {
            case .move(let p):
                if line.count > 1 { lines.append(line) }
                line = [at(p)]
            case .line(let p): line.append(at(p))
            case .curve(let a, let b, let end):
                guard let from = line.last else { line = [at(end)]; continue }
                let a = at(a), b = at(b), end = at(end)
                for step in 1...steps {
                    let t = Double(step) / Double(steps), u = 1 - t
                    let w0 = u * u * u, w1 = 3 * u * u * t, w2 = 3 * u * t * t, w3 = t * t * t
                    line.append(.init(x: w0 * from.x + w1 * a.x + w2 * b.x + w3 * end.x, y: w0 * from.y + w1 * a.y + w2 * b.y + w3 * end.y))
                }
            case .close:
                guard let first = line.first else { continue }
                line.append(first)
                lines.append(line)
                // A path may go on from the point it was closed at.
                line = [first]
            }
        }
        if line.count > 1 { lines.append(line) }
        return lines
    }
}
