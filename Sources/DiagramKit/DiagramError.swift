// SPDX-License-Identifier: Apache-2.0

/// Why a diagram didn't draw. One type for every engine.
///
/// Cancellation is always `CancellationError`, never wrapped.
public enum DiagramError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The engine rejected the source. The diagnostic has the reason and,
    /// when the engine names one, the position in the source.
    case parse(DiagramDiagnostic)
    /// The source exceeds the engine's maximum source length.
    case tooLong(limit: Int)
    /// An argument is invalid, such as an ID prefix or a chart size.
    case invalidOptions(String)
    /// The engine failed or timed out. Transient: trying again may work.
    case engine(String)
    /// No engine in the registry renders this language.
    case unsupportedLanguage(DiagramLanguage)

    /// Whether the same request can succeed later. Only engine failures are
    /// transient; everything else depends on the request alone and may be
    /// cached.
    public var isTransient: Bool {
        if case .engine = self { true } else { false }
    }

    public var description: String {
        switch self {
        case .parse(let diagnostic): diagnostic.description
        case .tooLong(let limit): "The diagram is longer than \(limit) characters."
        case .invalidOptions(let message): "Invalid options: \(message)"
        case .engine(let message): "The diagram engine failed: \(message)"
        case .unsupportedLanguage(let language): "No engine renders \(language) diagrams."
        }
    }
}

/// The reason an engine rejected a source, with its position when known.
///
/// Positions refer to the source the caller passed. ``line`` and ``column``
/// are 1-based; ``column`` and ``utf16Offset`` count UTF-16 code units, like
/// `NSRange` and text views, so `String.Index(utf16Offset:in:)` converts them.
public struct DiagramDiagnostic: Hashable, Sendable, Codable, CustomStringConvertible, ExpressibleByStringLiteral {
    /// The reason, in the engine's words.
    public var message: String
    /// The 1-based line.
    public var line: Int?
    /// The 1-based column, in UTF-16 code units.
    public var column: Int?
    /// The 0-based offset from the start of the source, in UTF-16 code units.
    public var utf16Offset: Int?

    public init(message: String, line: Int? = nil, column: Int? = nil, utf16Offset: Int? = nil) {
        self.message = message
        self.line = line
        self.column = column
        self.utf16Offset = utf16Offset
    }

    public init(stringLiteral value: String) {
        self.init(message: value)
    }

    public var description: String {
        switch (line, column) {
        case let (line?, column?): "Line \(line), column \(column): \(message)"
        case let (line?, nil): "Line \(line): \(message)"
        default: message
        }
    }
}
