// SPDX-License-Identifier: Apache-2.0

/// Where the value of a bar stands. The end is the side away from zero: the top of a column, the right side
/// of a bar, and for a negative value the opposite. An engine may choose another place where the value has no room.
public enum DiagramValuePlacement: String, Hashable, Sendable, Codable, CaseIterable {
    case outsideEnd, insideEnd, center, insideStart
    case hidden = "none"
}

/// How many lines the grid of the values has.
public enum DiagramGridDensity: String, Hashable, Sendable, Codable, CaseIterable {
    /// No lines.
    case hidden = "none"
    case coarse, normal
    /// With a fainter line between two lines.
    case fine
    /// With several fainter lines between two lines.
    case ultraFine
}
