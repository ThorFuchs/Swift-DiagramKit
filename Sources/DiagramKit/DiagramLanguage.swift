// SPDX-License-Identifier: Apache-2.0

/// A diagram language, such as Mermaid or a Vega-Lite specification.
///
/// A language is only a name. Whether it renders depends on the engines a
/// ``DiagramRegistry`` holds; a language without an engine keeps its source.
/// The identifier is lower-case ASCII letters, digits, `.` and `-`, 1 to 64
/// bytes, so it can be part of a content kind such as `diagram.mermaid`.
public struct DiagramLanguage: Hashable, Sendable, Codable, CustomStringConvertible {
    /// The identifier, for example `mermaid` or `vega-lite`.
    public let id: String

    /// Returns nil unless `id` is 1 to 64 bytes of lower-case ASCII letters,
    /// digits, `.` and `-`.
    public init?(id: String) {
        guard Self.isValidIdentifier(id) else { return nil }
        self.id = id
    }

    private init(validated id: String) { self.id = id }

    /// Mermaid diagrams.
    public static let mermaid = Self(validated: "mermaid")
    /// PlantUML diagrams.
    public static let plantUML = Self(validated: "plantuml")
    /// Graphviz graphs in DOT.
    public static let graphviz = Self(validated: "graphviz")
    /// Vega-Lite specifications in JSON.
    public static let vegaLite = Self(validated: "vega-lite")
    /// Apache ECharts option objects in JSON.
    public static let echarts = Self(validated: "echarts")
    /// AntV G2 specifications in JSON.
    public static let g2 = Self(validated: "g2")

    /// The languages this package knows by name, whether or not an engine
    /// for them is linked.
    public static let known: [DiagramLanguage] = [.mermaid, .plantUML, .graphviz, .vegaLite, .echarts, .g2]

    public var description: String { id }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let id = try container.decode(String.self)
        guard Self.isValidIdentifier(id) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "invalid diagram language \(id)")
        }
        self.id = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }

    /// Whether `name` is a valid identifier or fence name: 1 to 64 bytes of
    /// lower-case ASCII letters, digits, `.` and `-`.
    public static func isValidIdentifier(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "-")
        }
    }
}

/// What kind of text an engine reads.
public enum DiagramSourceFormat: String, Hashable, Sendable, Codable {
    /// The engine's own description language, such as Mermaid or DOT.
    case text
    /// A JSON document, such as a Vega-Lite specification.
    case json
}
