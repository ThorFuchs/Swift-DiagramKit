// SPDX-License-Identifier: Apache-2.0

/// A part that diagrams of many languages share, such as a node or a note.
///
/// Every language names its parts differently; an adapter maps each one to
/// the closest part. Special shapes such as an actor or a task are nodes. The
/// canvas and the data series have no part: ``DiagramStyle/background`` and
/// ``DiagramStyle/palette`` style them.
///
/// More parts can be added without breaking a `switch`, so this isn't an enum.
public struct DiagramPart: RawRepresentable, Hashable, Sendable, Codable, CodingKeyRepresentable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// A shape that stands for a thing, such as a box, a class or a state.
    public static let node = DiagramPart(rawValue: "node")
    /// A line or arrow between nodes.
    public static let edge = DiagramPart(rawValue: "edge")
    /// The text on an edge.
    public static let edgeLabel = DiagramPart(rawValue: "edge-label")
    /// A frame around several nodes, such as a cluster or a package.
    public static let group = DiagramPart(rawValue: "group")
    /// A remark beside the drawing.
    public static let note = DiagramPart(rawValue: "note")
    /// The title of the diagram.
    public static let title = DiagramPart(rawValue: "title")
    /// The axes of a chart: labels, lines and grid.
    public static let axis = DiagramPart(rawValue: "axis")
    /// The legend.
    public static let legend = DiagramPart(rawValue: "legend")

    /// The parts this version names.
    public static let all: [DiagramPart] = [.node, .edge, .edgeLabel, .group, .note, .title, .axis, .legend]
}

/// How one ``DiagramPart`` looks. Every field is optional; without it the
/// part follows the general values of the ``DiagramStyle``, then the engine.
public struct DiagramPartStyle: Hashable, Sendable, Codable {
    /// The font family of the part's text; one family, no list.
    public var fontFamily: String?
    /// The text size in points.
    public var fontSize: Double?
    /// Whether the text is bold.
    public var bold: Bool?
    /// Whether the text is italic.
    public var italic: Bool?
    /// The color of the text.
    public var ink: DiagramColor?
    /// The color of the area.
    public var fill: DiagramColor?
    /// The color of the border, or of the line itself for edges and axes.
    public var lineColor: DiagramColor?
    /// The width of that line in points; 0 draws none.
    public var lineWidth: Double?
    /// The radius of the corners in points.
    public var radius: Double?
    /// A gradient or pattern of the area. ``fill`` stays its base color.
    public var fillStyle: DiagramFill?
    /// The dashes and gaps of the line in points, by turns; nil draws it solid
    /// or as the engine does.
    public var dash: [Double]?

    public init(fontFamily: String? = nil, fontSize: Double? = nil, bold: Bool? = nil, italic: Bool? = nil,
                ink: DiagramColor? = nil, fill: DiagramColor? = nil, lineColor: DiagramColor? = nil,
                lineWidth: Double? = nil, radius: Double? = nil) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.bold = bold
        self.italic = italic
        self.ink = ink
        self.fill = fill
        self.lineColor = lineColor
        self.lineWidth = lineWidth
        self.radius = radius
    }

    /// Whether the style changes nothing.
    public var isEmpty: Bool { self == DiagramPartStyle() }
}
