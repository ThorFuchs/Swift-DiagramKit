// SPDX-License-Identifier: Apache-2.0

/// How an area is filled, on top of its plain color.
///
/// The color itself stays where it was: in ``DiagramStyle/palette`` for a
/// category and in ``DiagramPartStyle/fill`` for a part. An engine that can't
/// draw a gradient or a pattern draws that color, so nothing gets lost.
///
/// An area whose color stands for a number is always plain. A gradient or a
/// pattern there would read as another value, so engines leave it out.
public enum DiagramFill: Hashable, Sendable, Codable {
    /// The color alone.
    case plain
    case gradient(DiagramGradient)
    case pattern(DiagramPattern)

    private enum CodingKeys: String, CodingKey { case gradient, pattern }

    /// `{}` is plain; `{"gradient": …}` and `{"pattern": …}` are the others.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let gradient = try container.decodeIfPresent(DiagramGradient.self, forKey: .gradient)
        let pattern = try container.decodeIfPresent(DiagramPattern.self, forKey: .pattern)
        switch (gradient, pattern) {
        case (nil, nil): self = .plain
        case (let gradient?, nil): self = .gradient(gradient)
        case (nil, let pattern?): self = .pattern(pattern)
        default:
            throw DecodingError.dataCorruptedError(forKey: .pattern, in: container,
                                                   debugDescription: "a fill is a gradient or a pattern, not both")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .plain: break
        case .gradient(let gradient): try container.encode(gradient, forKey: .gradient)
        case .pattern(let pattern): try container.encode(pattern, forKey: .pattern)
        }
    }
}

/// A linear gradient across the bounds of an area.
public struct DiagramGradient: Hashable, Sendable, Codable {
    public struct Stop: Hashable, Sendable, Codable {
        /// From 0 at the start to 1 at the end.
        public var offset: Double
        public var color: DiagramColor

        public init(offset: Double, color: DiagramColor) {
            self.offset = offset
            self.color = color
        }
    }

    /// The numbers of stops a gradient may have.
    public static let stopCounts = 2...16

    /// The direction in degrees, clockwise: 0 runs from left to right and 90
    /// from top to bottom.
    public var angle: Double
    /// In the order of their offsets.
    public var stops: [Stop]

    public init(angle: Double = 90, stops: [Stop]) {
        self.angle = angle
        self.stops = stops
    }

    /// Evenly spaced colors, from top to bottom unless `angle` says otherwise.
    public init(angle: Double = 90, colors: [DiagramColor]) {
        let last = Double(max(1, colors.count - 1))
        self.init(angle: angle, stops: colors.enumerated().map { Stop(offset: Double($0.offset) / last, color: $0.element) })
    }

    func validate() throws {
        guard Self.stopCounts.contains(stops.count) else {
            throw DiagramError.invalidOptions("a gradient needs 2 to 16 stops, not \(stops.count)")
        }
        guard angle.isFinite, stops.allSatisfy({ (0...1).contains($0.offset) }),
              zip(stops, stops.dropFirst()).allSatisfy({ $0.offset <= $1.offset }) else {
            throw DiagramError.invalidOptions("the stops of a gradient rise from 0 to 1, and its angle is a finite number")
        }
    }
}

/// A repeating pattern, drawn in the color of the area.
public struct DiagramPattern: Hashable, Sendable, Codable {
    /// The longest name a pattern may have.
    public static let maximumNameLength = 64
    /// The sizes a cell may have, in points.
    public static let cellSizes = 2.0...200.0

    /// The key of the pattern, such as `stripes.diagonal`. The keys are those of
    /// the tile catalogue in Swift-Color. An engine that doesn't know the key
    /// draws the plain color.
    public var name: String
    /// The color between the shapes; nil lets the engine choose a quiet one.
    public var background: DiagramColor?
    /// The size of one repetition in points; nil keeps the size of the pattern.
    public var size: Double?

    public init(_ name: String, background: DiagramColor? = nil, size: Double? = nil) {
        self.name = name
        self.background = background
        self.size = size
    }

    func validate() throws {
        let valid = !name.isEmpty && name.utf8.count <= Self.maximumNameLength && name.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46
        }
        guard valid else { throw DiagramError.invalidOptions("pattern \(name.debugDescription)") }
        if let size, !Self.cellSizes.contains(size) { throw DiagramError.invalidOptions("a pattern cell of \(size) points") }
    }
}

/// The shape of data marks, such as bars, cells and sectors. Every field is
/// optional; without it the engine keeps its own.
public struct DiagramMarkStyle: Hashable, Sendable, Codable {
    /// The radius of the corners in points.
    public var radius: Double?
    /// The gap between marks that touch, such as the pieces of a stack, in points.
    public var gap: Double?
    /// How far the upper end of a plain mark moves towards white, from 0 to 1.
    /// It gives every category the same light gradient.
    public var lift: Double?
    /// The width of data lines in points.
    public var lineWidth: Double?

    public init(radius: Double? = nil, gap: Double? = nil, lift: Double? = nil, lineWidth: Double? = nil) {
        self.radius = radius
        self.gap = gap
        self.lift = lift
        self.lineWidth = lineWidth
    }

    /// Whether the style changes nothing.
    public var isEmpty: Bool { self == DiagramMarkStyle() }

    func validate() throws {
        for (name, value, limit) in [("radius", radius, 1000.0), ("gap", gap, 100), ("lift", lift, 1), ("line width", lineWidth, 100)] {
            if let value, !(value.isFinite && value >= 0 && value <= limit) {
                throw DiagramError.invalidOptions("\(name) \(value) of the marks")
            }
        }
    }
}
