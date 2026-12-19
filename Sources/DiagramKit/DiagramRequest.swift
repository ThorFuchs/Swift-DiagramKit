// SPDX-License-Identifier: Apache-2.0

/// Whether a diagram is drawn for a light or a dark background.
public enum DiagramAppearance: String, Hashable, Sendable, Codable, CaseIterable {
    case light, dark
}

/// A size in points.
public struct DiagramSize: Hashable, Sendable, Codable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Everything that decides how a diagram is drawn.
///
/// Requests are values: equal requests to the same engine version draw equal
/// artwork, so a request is a cache key. Engines read only the fields that
/// apply to them and ignore the rest.
public struct DiagramRequest: Hashable, Sendable, Codable {
    /// The language of ``source``.
    public var language: DiagramLanguage
    /// The diagram's source, exactly as the document holds it.
    public var source: String
    /// The background the diagram is drawn for.
    public var appearance: DiagramAppearance
    /// The size a chart is drawn at when its source sets none. Only engines
    /// without an intrinsic size use it (ECharts and AntV G2); nil uses the
    /// engine adapter's default.
    public var chartSize: DiagramSize?
    /// A prefix for the IDs in the SVG, so several diagrams can share one
    /// HTML page. Nil lets the engine choose. Engines reject an invalid
    /// prefix with ``DiagramError/invalidOptions(_:)``.
    public var idPrefix: String?
    /// The document style the diagram takes on (font, ink, lines, palette),
    /// for ``appearance``. Nil draws with the engine's own theme. What the
    /// source sets itself wins. Engines reject an invalid style with
    /// ``DiagramError/invalidOptions(_:)`` (see ``DiagramStyle/validate()``).
    public var style: DiagramStyle?

    public init(language: DiagramLanguage, source: String, appearance: DiagramAppearance = .light,
                chartSize: DiagramSize? = nil, idPrefix: String? = nil, style: DiagramStyle? = nil) {
        self.language = language
        self.source = source
        self.appearance = appearance
        self.chartSize = chartSize
        self.idPrefix = idPrefix
        self.style = style
    }
}
