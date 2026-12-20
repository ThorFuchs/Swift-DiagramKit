// SPDX-License-Identifier: Apache-2.0
// An external client of DiagramKit's public API only (no @testable): the registry,
// requests with and without a document style, and the cache keys hosts derive.
import Foundation
import Testing
import DiagramKit

/// A host's own engine: one fence, an in-memory cache keyed by the request.
@MainActor
final class ClientEngine: DiagramEngine {
    static let descriptor = DiagramEngineDescriptor(
        language: DiagramLanguage(id: "client")!, displayName: "Client", engineVersion: "client-1+wave2",
        upstreamVersion: "1", package: "Wave2DiagramKitClient", fenceNames: ["client"],
        fileExtensions: ["cl", "cl.json"], sourceFormat: .text, maximumSourceLength: 1_000)

    var renders: [DiagramRequest] = []
    var cache: [DiagramRequest: Result<DiagramArtwork, DiagramError>] = [:]

    func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        try request.style?.validate()
        renders.append(request)
        let size = request.style?.fontSize ?? 10
        let artwork = DiagramArtwork(language: request.language, pdf: Data(), svg: "<svg font-size=\"\(size)pt\"/>",
                                     width: size, height: size, engineVersion: Self.descriptor.engineVersion)
        cache[request] = .success(artwork)
        return artwork
    }

    func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? { cache[request] }
    func reset() { cache.removeAll() }
}

/// A persistent cache key as a host would build it: engine version plus the request's sorted JSON.
func persistentKey(_ request: DiagramRequest, _ descriptor: DiagramEngineDescriptor) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return descriptor.engineVersion + "|" + String(decoding: try encoder.encode(request), as: UTF8.self)
}

@MainActor
@Test func publicRegistryRoutesAndCachesByStyle() async throws {
    let engine = ClientEngine()
    let registry = try DiagramRegistry([.init(descriptor: ClientEngine.descriptor) { engine }])
    let language = try #require(registry.language(forFence: "client"))
    #expect(registry.language(forFileName: "chart.CL.JSON") == language)
    #expect(registry.descriptor(for: language)?.engineVersion == "client-1+wave2")
    #expect(!registry.isLoaded(language))

    let absent = DiagramRequest(language: language, source: "A")
    let style = DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12)
    let styled = DiagramRequest(language: language, source: "A", style: style)
    let identical = DiagramRequest(language: language, source: "A",
                                   style: DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12))
    let resized = DiagramRequest(language: language, source: "A", style: DiagramStyle(fontFamily: "Source Sans 3", fontSize: 10.5))
    let refamilied = DiagramRequest(language: language, source: "A", style: DiagramStyle(fontFamily: "Cascadia Mono", fontSize: 12))

    #expect(registry.cached(absent) == nil && !registry.isLoaded(language))   // reading the cache creates no engine
    let first = try await registry.render(absent)
    #expect(first.width == 10)
    #expect(registry.cached(absent) != nil && registry.cached(styled) == nil)

    let twelve = try await registry.render(styled)
    #expect(twelve.width == 12 && twelve.svg?.contains("12.0pt") == true)              // points arrive unchanged
    #expect(registry.cached(identical) != nil && identical == styled)
    #expect(registry.cached(resized) == nil && registry.cached(refamilied) == nil)

    let batch = try await registry.render(batch: [identical, resized, absent,
        DiagramRequest(language: language, source: "A", style: DiagramStyle(fontSize: 0))])
    #expect(batch.count == 4)
    if case .failure(.invalidOptions) = batch[3] {} else { Issue.record("invalid size drew: \(batch[3])") }
    #expect(engine.renders == [absent, styled, identical, resized, absent])  // the registry itself does not dedupe

    // Persistent keys: absent and identical styles give equal keys, changed styles differ.
    let d = ClientEngine.descriptor
    #expect(try persistentKey(absent, d) == persistentKey(DiagramRequest(language: language, source: "A"), d))
    #expect(try persistentKey(styled, d) == persistentKey(identical, d))
    let keys = try Set([absent, styled, resized, refamilied].map { try persistentKey($0, d) })
    #expect(keys.count == 4)
    #expect(try !persistentKey(absent, d).contains("style"))

    registry.unload()
    #expect(!registry.isLoaded(language) && registry.cached(styled) == nil)
    await #expect(throws: DiagramError.self) {
        try await registry.render(DiagramRequest(language: .mermaid, source: "graph TD"))
    }
}

@Test func legacyAndStyledRequestsDecode() throws {
    let legacy = #"{"language":"mermaid","source":"graph TD; A-->B","appearance":"light"}"#
    let request = try JSONDecoder().decode(DiagramRequest.self, from: Data(legacy.utf8))
    #expect(request.style == nil && request == DiagramRequest(language: .mermaid, source: "graph TD; A-->B"))
    let styled = #"{"language":"mermaid","source":"x","appearance":"dark","style":{"fontFamily":"Source Sans 3","fontSize":12,"palette":[]}}"#
    let decoded = try JSONDecoder().decode(DiagramRequest.self, from: Data(styled.utf8))
    #expect(decoded.style == DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12))
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: JSONEncoder().encode(decoded)) == decoded)
    for size in [0, -12, Double.nan, .infinity, 201] {
        #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: size).validate() }
    }
}
