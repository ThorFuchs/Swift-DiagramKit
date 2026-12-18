// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Why a registry refused its registrations.
public enum DiagramRegistryError: Error, Sendable, Equatable {
    /// Two engines draw the same language.
    case languageClaimedTwice(DiagramLanguage)
    /// Two engines claim the same fence name.
    case fenceClaimedTwice(String)
    /// Two engines claim the same file name extension.
    case fileExtensionClaimedTwice(String)
    /// A fence name or file name extension isn't 1 to 64 bytes of lower-case
    /// ASCII letters, digits, `.` and `-`.
    case invalidName(String)
}

/// Routes diagrams to their engines.
///
/// A registry holds registrations, not engines: an engine is created when
/// the first diagram of its language is drawn, cached or prewarmed, so a
/// document without diagrams loads no engine. Each language has one engine.
///
/// ```swift
/// let registry = DiagramRegistry.standard()          // DiagramEngines
/// if let language = registry.language(forFence: "mermaid") {
///     let request = DiagramRequest(language: language, source: source, appearance: .dark)
///     let artwork = try await registry.render(request)
/// }
/// ```
@MainActor
public final class DiagramRegistry {
    /// An engine's descriptor and a factory that creates it.
    public struct Registration: Sendable {
        public let descriptor: DiagramEngineDescriptor
        let make: @MainActor @Sendable () -> any DiagramEngine

        public init(descriptor: DiagramEngineDescriptor, make: @escaping @MainActor @Sendable () -> any DiagramEngine) {
            self.descriptor = descriptor
            self.make = make
        }
    }

    private let registrations: [DiagramLanguage: Registration]
    private let fences: [String: DiagramLanguage]
    private let extensions: [String: DiagramLanguage]
    private var engines: [DiagramLanguage: any DiagramEngine] = [:]

    /// The descriptors, in registration order.
    public let descriptors: [DiagramEngineDescriptor]

    /// A registry with these engines.
    /// - Throws: ``DiagramRegistryError`` if two registrations claim the same
    ///   language, fence name or file name extension, or a name is invalid.
    public init(_ registrations: [Registration]) throws(DiagramRegistryError) {
        var byLanguage: [DiagramLanguage: Registration] = [:]
        var fences: [String: DiagramLanguage] = [:]
        var extensions: [String: DiagramLanguage] = [:]
        for registration in registrations {
            let descriptor = registration.descriptor
            guard byLanguage.updateValue(registration, forKey: descriptor.language) == nil else {
                throw .languageClaimedTwice(descriptor.language)
            }
            for name in descriptor.fenceNames {
                guard DiagramLanguage.isValidIdentifier(name) else { throw .invalidName(name) }
                guard fences.updateValue(descriptor.language, forKey: name) == nil else { throw .fenceClaimedTwice(name) }
            }
            for name in descriptor.fileExtensions {
                let lower = name.lowercased()
                guard DiagramLanguage.isValidIdentifier(lower) else { throw .invalidName(name) }
                guard extensions.updateValue(descriptor.language, forKey: lower) == nil else {
                    throw .fileExtensionClaimedTwice(name)
                }
            }
        }
        self.registrations = byLanguage
        self.fences = fences
        self.extensions = extensions
        self.descriptors = registrations.map(\.descriptor)
    }

    /// A registry without engines: every diagram keeps its source.
    public convenience init() {
        try! self.init([])
    }

    // MARK: - Lookup

    /// The languages with an engine, in registration order.
    public var languages: [DiagramLanguage] { descriptors.map(\.language) }

    /// The descriptor of the engine for `language`, or nil if there is none.
    public func descriptor(for language: DiagramLanguage) -> DiagramEngineDescriptor? {
        registrations[language]?.descriptor
    }

    /// The language a code fence names, or nil.
    ///
    /// The whole info string, without leading and trailing spaces and tabs,
    /// must equal one of an engine's ``DiagramEngineDescriptor/fenceNames``:
    /// no case folding, aliases, extra words or content sniffing.
    public func language(forFence info: String) -> DiagramLanguage? {
        let trimmed = info.trimmingCharacters(in: [" ", "\t"])
        return fences[trimmed]
    }

    /// The language of a file, from the longest registered extension its name
    /// ends with, ignoring case; nil if none matches. `chart.vl.json` matches
    /// `vl.json` before `json`.
    public func language(forFileName name: String) -> DiagramLanguage? {
        let lower = name.lowercased()
        var best: (length: Int, language: DiagramLanguage)?
        for (ext, language) in extensions where lower.hasSuffix("." + ext) && ext.count > (best?.length ?? 0) {
            best = (ext.count, language)
        }
        return best?.language
    }

    /// Whether an engine for `language` has been created.
    public func isLoaded(_ language: DiagramLanguage) -> Bool {
        engines[language] != nil
    }

    /// The engine for `language`, created on first use; nil if none is registered.
    public func engine(for language: DiagramLanguage) -> (any DiagramEngine)? {
        if let engine = engines[language] { return engine }
        guard let registration = registrations[language] else { return nil }
        let engine = registration.make()
        engines[language] = engine
        return engine
    }

    // MARK: - Rendering

    /// Draws a diagram with the engine for its language.
    ///
    /// - Throws: ``DiagramError`` (``DiagramError/unsupportedLanguage(_:)`` if
    ///   no engine is registered), or `CancellationError`.
    public func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        try Task.checkCancellation()
        guard let engine = engine(for: request.language) else { throw DiagramError.unsupportedLanguage(request.language) }
        do {
            return try await engine.render(request)
        } catch let error as DiagramError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw DiagramError.engine(String(describing: error))
        }
    }

    /// The result of an earlier render of an equal request, without drawing
    /// and without creating an engine. Nil if there is none.
    ///
    /// Hosts that render a block only when the user leaves it can show a
    /// cached result at once and render the rest.
    public func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? {
        engines[request.language]?.cached(request)
    }

    /// Draws several diagrams and returns one result per request, in order.
    ///
    /// Requests are drawn one after another, grouped by language so each
    /// engine stays warm. Only cancellation throws.
    public func render(batch requests: [DiagramRequest]) async throws -> [Result<DiagramArtwork, DiagramError>] {
        var results = [Result<DiagramArtwork, DiagramError>?](repeating: nil, count: requests.count)
        let order = requests.indices.sorted { lhs, rhs in
            let left = languageRank(requests[lhs].language), right = languageRank(requests[rhs].language)
            return left == right ? lhs < rhs : left < right
        }
        for index in order {
            try Task.checkCancellation()
            do {
                results[index] = .success(try await render(requests[index]))
            } catch let error as DiagramError {
                results[index] = .failure(error)
            }
        }
        return results.map { $0! }
    }

    private func languageRank(_ language: DiagramLanguage) -> Int {
        descriptors.firstIndex { $0.language == language } ?? descriptors.count
    }

    // MARK: - Lifecycle

    /// Creates and loads the engines for `languages`, or for every registered
    /// language if nil. Never throws.
    public func prewarm(_ languages: [DiagramLanguage]? = nil) async {
        for language in languages ?? self.languages {
            await engine(for: language)?.prewarm()
        }
    }

    /// Empties the engines' in-memory caches and unloads what they can reload.
    /// The engines stay created.
    public func reset() {
        for engine in engines.values { engine.reset() }
    }

    /// Resets and releases every engine, for example under memory pressure.
    /// They are created again when needed.
    public func unload() {
        reset()
        engines.removeAll()
    }
}
