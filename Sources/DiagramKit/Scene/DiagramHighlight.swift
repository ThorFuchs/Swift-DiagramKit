// SPDX-License-Identifier: Apache-2.0

/// How a view marks the elements that the reader selects or points at.
public struct DiagramHighlight: Hashable, Sendable, Codable {
    /// The border of a selected shape and the color of a selected line. Nil takes the accent color of the style.
    public var color: DiagramColor?
    /// The width of the border in points. A line gets wider by it.
    public var width: Double
    /// How visible everything else stays while something is selected, from 0 to 1. With 1 nothing fades.
    public var othersOpacity: Double

    public init(color: DiagramColor? = nil, width: Double = 2, othersOpacity: Double = 0.35) {
        self.color = color
        self.width = width
        self.othersOpacity = othersOpacity
    }

    func validate() throws {
        guard width.isFinite, (0...100).contains(width) else { throw DiagramError.invalidOptions("highlight width \(width)") }
        guard othersOpacity.isFinite, (0...1).contains(othersOpacity) else { throw DiagramError.invalidOptions("highlight opacity \(othersOpacity)") }
    }
}
