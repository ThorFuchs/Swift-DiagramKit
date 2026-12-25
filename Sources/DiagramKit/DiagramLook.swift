// SPDX-License-Identifier: Apache-2.0

/// How a diagram's lines and areas are drawn: exactly, or as if by hand.
///
/// The look changes strokes, areas and the default font, never the layout
/// rules, the data or the text. An engine without a hand-drawn look ignores it.
public enum DiagramLook: String, Hashable, Sendable, Codable, CaseIterable {
    /// Exact lines and plain areas, as the engine draws them.
    case normal
    /// Drawn as in a notebook: slightly wavering lines, hatched areas and,
    /// unless the style names a font, handwriting.
    case notebook
}
