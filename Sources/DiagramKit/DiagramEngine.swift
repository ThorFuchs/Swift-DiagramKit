// SPDX-License-Identifier: Apache-2.0

/// An engine that draws one diagram language.
///
/// Adapters in `DiagramEngines` wrap the engine packages (Swift-Mermaid,
/// Swift-ECharts, …); an app can add its own. Engines coordinate on the main
/// actor and do their work elsewhere: in JavaScriptCore, WebKit's content
/// process or a native library.
@MainActor
public protocol DiagramEngine: AnyObject {
    /// Draws the request.
    ///
    /// - Throws: ``DiagramError``, or `CancellationError` when the task is
    ///   cancelled. The registry reports any other error as
    ///   ``DiagramError/engine(_:)``.
    func render(_ request: DiagramRequest) async throws -> DiagramArtwork

    /// The result of an earlier render of an equal request, without drawing.
    /// Nil if there is none. Only results that depend on the request alone
    /// are returned: artwork and parse errors, never engine failures.
    func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>?

    /// Loads the engine so the first diagram draws quickly. Never throws.
    func prewarm() async

    /// Empties in-memory caches and unloads what the engine can reload.
    func reset()
}

extension DiagramEngine {
    public func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? { nil }
    public func prewarm() async {}
    public func reset() {}
}

/// What a registry knows about an engine before it creates one.
public struct DiagramEngineDescriptor: Hashable, Sendable {
    /// The language the engine draws.
    public var language: DiagramLanguage
    /// The language's name for people, such as `Vega-Lite`.
    public var displayName: String
    /// The version of the engine's output, such as
    /// `mermaid-12.3.0+swift-mermaid.3`. It changes whenever the artwork for
    /// an equal request can change, so it belongs in every persistent cache
    /// key.
    public var engineVersion: String
    /// The version of the bundled upstream engine, such as `12.3.0`.
    public var upstreamVersion: String
    /// The Swift package that provides the engine, such as `Swift-Mermaid`.
    public var package: String
    /// Code fence info strings that name the language, such as `mermaid`.
    /// Matched exactly: no case folding, aliases or extra words.
    public var fenceNames: [String]
    /// File name extensions without the leading dot, such as `mmd` or
    /// `vl.json`. Matched case-insensitively against the end of a file name.
    public var fileExtensions: [String]
    /// Whether the engine reads its own language or JSON.
    public var sourceFormat: DiagramSourceFormat
    /// The longest source the engine accepts, as the engine counts it.
    public var maximumSourceLength: Int
    /// Whether the engine draws for a dark background itself. Diagrams of
    /// other engines are drawn for a light background whatever the request
    /// says, so hosts should place them on a light surface.
    public var supportsDarkAppearance: Bool

    public init(language: DiagramLanguage, displayName: String, engineVersion: String, upstreamVersion: String,
                package: String, fenceNames: [String], fileExtensions: [String], sourceFormat: DiagramSourceFormat,
                maximumSourceLength: Int, supportsDarkAppearance: Bool = true) {
        self.language = language
        self.displayName = displayName
        self.engineVersion = engineVersion
        self.upstreamVersion = upstreamVersion
        self.package = package
        self.fenceNames = fenceNames
        self.fileExtensions = fileExtensions
        self.sourceFormat = sourceFormat
        self.maximumSourceLength = maximumSourceLength
        self.supportsDarkAppearance = supportsDarkAppearance
    }
}
