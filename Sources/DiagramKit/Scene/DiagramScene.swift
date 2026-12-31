// SPDX-License-Identifier: Apache-2.0

/// A finished drawing with meaning: what an engine's layout hands to a view and to exports.
///
/// Positions are points, x to the right and y down from the upper left corner of ``size``. Colors,
/// fonts and line breaks are final, so another appearance or width needs a new scene.
///
/// ``nodes`` says what to paint and ``elements`` says what it means. They are two lists because
/// the parts of one element lie at several places of the paint order: the line of a connection
/// is below the nodes and its label above them.
///
/// The JSON of a scene serves caches of one version of this package. It isn't a stable format.
public struct DiagramScene: Hashable, Sendable, Codable {
    public var size: SceneSize
    /// Nil keeps the drawing transparent.
    public var background: DiagramColor?
    /// What the diagram shows, for assistive technologies.
    public var title: String
    public var summary: String
    /// Back to front.
    public var nodes: [SceneNode]
    /// What a reader can point at or select, in reading order. Every ID occurs once.
    public var elements: [DiagramElement]
    /// The fonts, tiles and pictures that nodes name.
    public var resources: SceneResources

    public init(size: SceneSize, background: DiagramColor? = nil, title: String = "", summary: String = "",
                nodes: [SceneNode] = [], elements: [DiagramElement] = [], resources: SceneResources = .init()) {
        self.size = size
        self.background = background
        self.title = title
        self.summary = summary
        self.nodes = nodes
        self.elements = elements
        self.resources = resources
    }

    public subscript(id: DiagramElementID) -> DiagramElement? { elements.first { $0.id == id } }
}

/// One step of the paint order.
public enum SceneNode: Hashable, Sendable, Codable {
    case shape(SceneShape)
    case text(SceneText)
    case image(SceneImage)
    case group(SceneGroup)
}

/// A filled or stroked outline. The stroke is painted over the fill, centered on the outline.
public struct SceneShape: Hashable, Sendable, Codable {
    public var outline: SceneOutline
    public var fill: ScenePaint?
    public var stroke: SceneStroke?
    /// Holes by the even-odd rule instead of the winding rule.
    public var isEvenOdd = false
    public var element: DiagramElementID?

    public init(_ outline: SceneOutline, fill: ScenePaint? = nil, stroke: SceneStroke? = nil, element: DiagramElementID? = nil) {
        self.outline = outline
        self.fill = fill
        self.stroke = stroke
        self.element = element
    }
}

public enum ScenePaint: Hashable, Sendable, Codable {
    public struct Stop: Hashable, Sendable, Codable {
        /// From 0 to 1, rising.
        public var offset: Double
        public var color: DiagramColor

        public init(offset: Double, color: DiagramColor) {
            self.offset = offset
            self.color = color
        }
    }

    case color(DiagramColor)
    /// Both ends are points of the scene.
    case linear(from: ScenePoint, to: ScenePoint, stops: [Stop])
    case radial(center: ScenePoint, radius: Double, stops: [Stop])
    /// A tile of ``SceneResources/tiles``, repeated from the origin, so that neighbors continue it.
    case pattern(String)
}

public struct SceneStroke: Hashable, Sendable, Codable {
    public enum Cap: String, Hashable, Sendable, Codable { case butt, round, square }
    public enum Join: String, Hashable, Sendable, Codable { case miter, round, bevel }

    public var color: DiagramColor
    public var width: Double
    /// Lengths of dashes and gaps, empty for a solid line.
    public var dash: [Double]
    public var cap: Cap
    public var join: Join

    public init(_ color: DiagramColor, width: Double, dash: [Double] = [], cap: Cap = .butt, join: Join = .round) {
        self.color = color
        self.width = width
        self.dash = dash
        self.cap = cap
        self.join = join
    }
}

/// One line of text in one font. The layout breaks lines and shortens text.
public struct SceneText: Hashable, Sendable, Codable {
    /// The part of the line that lies at ``SceneText/position``, whatever the writing direction.
    public enum Anchor: String, Hashable, Sendable, Codable { case left, center, right }

    public var string: String
    /// On the baseline.
    public var position: ScenePoint
    public var anchor: Anchor
    /// A key of ``SceneResources/fonts``.
    public var font: String
    public var size: Double
    /// The width that the layout measured with this font.
    public var width: Double
    public var color: DiagramColor
    /// Space added after every character.
    public var tracking = 0.0
    /// A stroke behind the letters, which keeps them readable on a drawing.
    public var halo: SceneStroke?
    /// Degrees clockwise around ``position``.
    public var rotation = 0.0
    /// A BCP 47 tag, such as `de`.
    public var language: String?
    public var isRightToLeft = false
    public var element: DiagramElementID?

    public init(_ string: String, at position: ScenePoint, anchor: Anchor = .left, font: String, size: Double, width: Double,
                color: DiagramColor, element: DiagramElementID? = nil) {
        self.string = string
        self.position = position
        self.anchor = anchor
        self.font = font
        self.size = size
        self.width = width
        self.color = color
        self.element = element
    }
}

/// A picture of ``SceneResources/pictures``, scaled to the frame.
public struct SceneImage: Hashable, Sendable, Codable {
    public var picture: String
    public var frame: SceneRect
    /// Cuts the picture off.
    public var clip: SceneOutline?
    public var element: DiagramElementID?

    public init(_ picture: String, frame: SceneRect, clip: SceneOutline? = nil, element: DiagramElementID? = nil) {
        self.picture = picture
        self.frame = frame
        self.clip = clip
        self.element = element
    }
}

/// Nodes with a common clip, opacity or transform. The clip belongs to the coordinates inside the transform.
public struct SceneGroup: Hashable, Sendable, Codable {
    public var nodes: [SceneNode]
    public var clip: SceneOutline?
    public var opacity: Double
    public var transform: SceneTransform?

    public init(_ nodes: [SceneNode], clip: SceneOutline? = nil, opacity: Double = 1, transform: SceneTransform? = nil) {
        self.nodes = nodes
        self.clip = clip
        self.opacity = opacity
        self.transform = transform
    }
}

public struct SceneResources: Hashable, Sendable, Codable {
    public var fonts: [String: SceneFont]
    public var tiles: [String: SceneTile]
    public var pictures: [String: ScenePicture]

    public init(fonts: [String: SceneFont] = [:], tiles: [String: SceneTile] = [:], pictures: [String: ScenePicture] = [:]) {
        self.fonts = fonts
        self.tiles = tiles
        self.pictures = pictures
    }
}

/// The font of a text, by name. Who draws the scene loads it.
///
/// A font with an axis for optical sizes keeps its default there at every size, unless ``axes``
/// sets it. The layout has to measure the same way.
public struct SceneFont: Hashable, Sendable, Codable {
    /// One family name, or nil for the system font.
    public var family: String?
    /// From 1 to 1000.
    public var weight: Int
    public var isItalic: Bool
    /// Values of variation axes besides the weight, by tag.
    public var axes: [String: Double] = [:]
    /// The digest of the font file that the layout measured with, where it is known.
    public var sha256: String?
    /// Families for the characters that this font lacks, such as Japanese in Inter. The first one that has a
    /// character draws it. The layout has to measure with the same ones.
    public var fallbacks: [String]?

    public init(family: String? = nil, weight: Int = 400, isItalic: Bool = false, sha256: String? = nil, fallbacks: [String]? = nil) {
        self.family = family
        self.weight = weight
        self.isItalic = isItalic
        self.sha256 = sha256
        self.fallbacks = fallbacks
    }
}

/// The cell of a pattern. A shape that crosses an edge comes again at the opposite one, because each cell is clipped.
public struct SceneTile: Hashable, Sendable, Codable {
    public var size: SceneSize
    /// Back to front. A tile holds no patterns.
    public var shapes: [SceneShape]

    public init(size: SceneSize, shapes: [SceneShape]) {
        self.size = size
        self.shapes = shapes
    }
}

/// Pixels, or the finished drawing of another engine. A view draws the PDF or the pixels, an SVG holds the SVG or the pixels.
public struct ScenePicture: Hashable, Sendable, Codable {
    public var png: [UInt8]?
    public var jpeg: [UInt8]?
    public var svg: String?
    public var pdf: [UInt8]?

    public init(png: [UInt8]? = nil, jpeg: [UInt8]? = nil, svg: String? = nil, pdf: [UInt8]? = nil) {
        self.png = png
        self.jpeg = jpeg
        self.svg = svg
        self.pdf = pdf
    }
}
