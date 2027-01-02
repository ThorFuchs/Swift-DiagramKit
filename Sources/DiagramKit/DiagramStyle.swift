// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An sRGB color with alpha, as in a style sheet.
public struct DiagramColor: Hashable, Sendable, Codable, CustomStringConvertible {
    /// Red, green, blue and alpha, 0 to 255.
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// A color from `#RGB`, `#RRGGBB` or `#RRGGBBAA`, with or without `#`;
    /// nil for anything else.
    public init?(hex: String) {
        var text = Substring(hex)
        if text.first == "#" { text = text.dropFirst() }
        guard text.allSatisfy(\.isHexDigit) else { return nil }
        let digits = text.count == 3 ? String(text.flatMap { [$0, $0] }) : String(text)
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        let full = digits.count == 6 ? value << 8 | 0xFF : value
        self.init(red: UInt8(full >> 24 & 0xFF), green: UInt8(full >> 16 & 0xFF), blue: UInt8(full >> 8 & 0xFF),
                  alpha: UInt8(full & 0xFF))
    }

    /// `#RRGGBB` when opaque, else `#RRGGBBAA`, in capitals.
    public var hex: String {
        let rgb = [red, green, blue] + (alpha == 255 ? [] : [alpha])
        return "#" + rgb.map { byte in
            let text = String(byte, radix: 16, uppercase: true)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }

    /// `#RRGGBB` without alpha, for formats that take no alpha.
    public var opaqueHex: String { DiagramColor(red: red, green: green, blue: blue).hex }

    public var description: String { hex }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = DiagramColor(hex: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a hex color: \(text)")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

/// The document style a diagram takes on: its font, ink, lines and the
/// colors of its data, so diagrams look like the text around them.
///
/// Every field is optional; an engine leaves its own default where a field is
/// nil. What the diagram source sets itself wins over the style (a Mermaid
/// `%%{init}%%`, an ECharts `color`, a Vega-Lite `config`, a Graphviz
/// attribute, a PlantUML `skinparam`): the style only fills defaults.
public struct DiagramStyle: Hashable, Sendable, Codable {
    /// The longest font family name a style may carry.
    public static let maximumFamilyLength = 100
    /// The palette's size limits, when it has colors.
    public static let paletteSizes = 2...16

    /// The text font family, such as `Literata`; one family, no list. The
    /// engines add a generic fallback themselves.
    public var fontFamily: String?
    /// The text size in points.
    public var fontSize: Double?
    /// The color of text.
    public var ink: DiagramColor?
    /// The diagram's background; nil keeps it transparent.
    public var background: DiagramColor?
    /// The color of lines, edges and axes.
    public var lineColor: DiagramColor?
    /// The color of emphasized shapes, such as nodes and the first series.
    public var accent: DiagramColor?
    /// The colors of data series and categories, in order; empty keeps the
    /// engine's palette.
    public var palette: [DiagramColor]
    /// What single parts, such as nodes and notes, do differently; a part
    /// without an entry follows the values above. An engine that can't style
    /// a part or a field ignores it.
    public var parts: [DiagramPart: DiagramPartStyle]
    /// Whether lines and areas are exact or drawn as in a notebook. An engine
    /// without a hand-drawn look ignores it.
    public var look: DiagramLook = .normal
    /// Gradients and patterns of the categories, in the order of ``palette``.
    /// The color of the same position stays the base: a pattern is drawn in it,
    /// and an engine without gradients or patterns draws it alone. Categories
    /// without an entry are plain.
    public var fills: [DiagramFill] = []
    /// The shape of data marks: corners, gaps, a light gradient and lines.
    public var marks = DiagramMarkStyle()
    /// Where bars have their values, or nil for the engine's choice. An engine that can't place them ignores it.
    public var values: DiagramValuePlacement?
    /// How dense the grid behind the values is, or nil for the engine's choice. An engine that has no such levels ignores it.
    public var grid: DiagramGridDensity?
    /// How a view marks what the reader selects, or nil for the view's default. Exports ignore it.
    public var highlight: DiagramHighlight?

    public init(fontFamily: String? = nil, fontSize: Double? = nil, ink: DiagramColor? = nil,
                background: DiagramColor? = nil, lineColor: DiagramColor? = nil, accent: DiagramColor? = nil,
                palette: [DiagramColor] = []) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.ink = ink
        self.background = background
        self.lineColor = lineColor
        self.accent = accent
        self.palette = palette
        self.parts = [:]
    }

    /// A style that also sets single parts.
    public init(fontFamily: String? = nil, fontSize: Double? = nil, ink: DiagramColor? = nil,
                background: DiagramColor? = nil, lineColor: DiagramColor? = nil, accent: DiagramColor? = nil,
                palette: [DiagramColor] = [], parts: [DiagramPart: DiagramPartStyle]) {
        self.init(fontFamily: fontFamily, fontSize: fontSize, ink: ink, background: background,
                  lineColor: lineColor, accent: accent, palette: palette)
        self.parts = parts
    }

    /// Decodes a style in which every key may be absent, as written by hand or
    /// by a style sheet; an absent palette is empty and keeps the engine's.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = try container.decodeIfPresent(String.self, forKey: .fontFamily)
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize)
        ink = try container.decodeIfPresent(DiagramColor.self, forKey: .ink)
        background = try container.decodeIfPresent(DiagramColor.self, forKey: .background)
        lineColor = try container.decodeIfPresent(DiagramColor.self, forKey: .lineColor)
        accent = try container.decodeIfPresent(DiagramColor.self, forKey: .accent)
        palette = try container.decodeIfPresent([DiagramColor].self, forKey: .palette) ?? []
        parts = try container.decodeIfPresent([DiagramPart: DiagramPartStyle].self, forKey: .parts) ?? [:]
        look = try container.decodeIfPresent(DiagramLook.self, forKey: .look) ?? .normal
        fills = try container.decodeIfPresent([DiagramFill].self, forKey: .fills) ?? []
        marks = try container.decodeIfPresent(DiagramMarkStyle.self, forKey: .marks) ?? DiagramMarkStyle()
        values = try container.decodeIfPresent(DiagramValuePlacement.self, forKey: .values)
        grid = try container.decodeIfPresent(DiagramGridDensity.self, forKey: .grid)
        highlight = try container.decodeIfPresent(DiagramHighlight.self, forKey: .highlight)
    }

    /// Encodes the values that are set. A style without parts, fills and marks and
    /// with the normal look reads as in earlier versions, so identities made from its JSON stay.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(fontFamily, forKey: .fontFamily)
        try container.encodeIfPresent(fontSize, forKey: .fontSize)
        try container.encodeIfPresent(ink, forKey: .ink)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(lineColor, forKey: .lineColor)
        try container.encodeIfPresent(accent, forKey: .accent)
        try container.encode(palette, forKey: .palette)
        if !parts.isEmpty { try container.encode(parts, forKey: .parts) }
        if look != .normal { try container.encode(look, forKey: .look) }
        if !fills.isEmpty { try container.encode(fills, forKey: .fills) }
        if !marks.isEmpty { try container.encode(marks, forKey: .marks) }
        try container.encodeIfPresent(values, forKey: .values)
        try container.encodeIfPresent(grid, forKey: .grid)
        try container.encodeIfPresent(highlight, forKey: .highlight)
    }

    private enum CodingKeys: String, CodingKey {
        case fontFamily, fontSize, ink, background, lineColor, accent, palette, parts, look, fills, marks, values, grid, highlight
    }

    /// Whether the style changes nothing.
    public var isEmpty: Bool { self == DiagramStyle() }

    /// Checks what engines write into sources and options: a font family of
    /// at most ``maximumFamilyLength`` characters without quotes, backslashes,
    /// control characters or syntax characters (`;{}<>[]=`), a positive
    /// finite size up to 200 points, and 2 to 16 palette colors. Parts follow
    /// the same rules, with lines up to 100 and radii up to 1000 points. There
    /// are at most 16 fills, and none beyond a palette that is set. Gradients have
    /// 2 to 16 rising stops, patterns a name of letters, digits, dots and hyphens.
    ///
    /// - Throws: ``DiagramError/invalidOptions(_:)``.
    public func validate() throws {
        try Self.validate(family: fontFamily, size: fontSize)
        if !palette.isEmpty && !Self.paletteSizes.contains(palette.count) {
            throw DiagramError.invalidOptions("a palette needs 2 to 16 colors, not \(palette.count)")
        }
        let places = palette.isEmpty ? Self.paletteSizes.upperBound : palette.count
        guard fills.count <= places else {
            throw DiagramError.invalidOptions("\(fills.count) fills for \(places) colors")
        }
        for fill in fills { try Self.validate(fill) }
        try marks.validate()
        try highlight?.validate()
        for (part, style) in parts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            try Self.validate(family: style.fontFamily, size: style.fontSize)
            for (name, value, limit) in [("line width", style.lineWidth, 100.0), ("radius", style.radius, 1000)] {
                if let value, !(value.isFinite && value >= 0 && value <= limit) {
                    throw DiagramError.invalidOptions("\(name) \(value) of \(part.rawValue)")
                }
            }
            if let fill = style.fillStyle { try Self.validate(fill) }
            if let dash = style.dash {
                guard (1...8).contains(dash.count), dash.allSatisfy({ $0.isFinite && (0...1000).contains($0) }), dash.contains(where: { $0 > 0 }) else {
                    throw DiagramError.invalidOptions("dash \(dash) of \(part.rawValue)")
                }
            }
        }
    }

    private static func validate(_ fill: DiagramFill) throws {
        switch fill {
        case .plain: break
        case .gradient(let gradient): try gradient.validate()
        case .pattern(let pattern): try pattern.validate()
        }
    }

    private static func validate(family: String?, size: Double?) throws {
        if let family {
            let forbidden = Set("\"'\\`;{}<>[]=")
            let valid = !family.isEmpty && family.count <= maximumFamilyLength
                && family.trimmingCharacters(in: .whitespaces) == family
                && !family.unicodeScalars.contains { $0.properties.generalCategory == .control }
                && !family.contains { forbidden.contains($0) || $0.isNewline }
            guard valid else { throw DiagramError.invalidOptions("font family \(family.debugDescription)") }
        }
        if let size, !(size.isFinite && size > 0 && size <= 200) {
            throw DiagramError.invalidOptions("font size \(size)")
        }
    }
}
