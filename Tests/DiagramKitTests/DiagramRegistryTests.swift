// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import DiagramKit

/// An engine that draws a one-point square and rejects the source `bad`.
@MainActor
final class FakeEngine: DiagramEngine {
    nonisolated static func descriptor(_ language: DiagramLanguage, fences: [String] = [],
                                       extensions: [String] = []) -> DiagramEngineDescriptor {
        DiagramEngineDescriptor(language: language, displayName: language.id, engineVersion: "fake-1",
                                upstreamVersion: "1", package: "Fake", fenceNames: fences,
                                fileExtensions: extensions, sourceFormat: .text, maximumSourceLength: 100)
    }

    var renders: [DiagramRequest] = []
    var resets = 0
    var prewarms = 0
    var cache: [DiagramRequest: Result<DiagramArtwork, DiagramError>] = [:]
    var failure: (any Error)?

    func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        renders.append(request)
        if let failure { throw failure }
        if request.source == "bad" {
            let error = DiagramError.parse(DiagramDiagnostic(message: "bad", line: 1, column: 1, utf16Offset: 0))
            cache[request] = .failure(error)
            throw error
        }
        let artwork = DiagramArtwork(language: request.language, pdf: Data(), svg: "<svg/>", width: 1, height: 1,
                                     engineVersion: "fake-1")
        cache[request] = .success(artwork)
        return artwork
    }

    func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? { cache[request] }
    func prewarm() async { prewarms += 1 }
    func reset() { resets += 1; cache.removeAll() }
}

@MainActor
struct DiagramRegistryTests {
    let alpha = DiagramLanguage(id: "alpha")!
    let beta = DiagramLanguage(id: "beta")!

    func registry(_ engines: [DiagramLanguage: FakeEngine]) throws -> DiagramRegistry {
        try DiagramRegistry([
            .init(descriptor: FakeEngine.descriptor(alpha, fences: ["alpha", "a"], extensions: ["al", "al.json"])) {
                engines[self.alpha]!
            },
            .init(descriptor: FakeEngine.descriptor(beta, fences: ["beta"], extensions: ["json"])) {
                engines[self.beta]!
            },
        ])
    }

    @Test func languageIdentifiers() {
        #expect(DiagramLanguage(id: "vega-lite") == .vegaLite)
        #expect(DiagramLanguage(id: "") == nil)
        #expect(DiagramLanguage(id: "Mermaid") == nil)
        #expect(DiagramLanguage(id: "a b") == nil)
        #expect(DiagramLanguage(id: String(repeating: "a", count: 65)) == nil)
        #expect(Set(DiagramLanguage.known).count == DiagramLanguage.known.count)
    }

    @Test func languageCodable() throws {
        let data = try JSONEncoder().encode(DiagramLanguage.mermaid)
        #expect(String(decoding: data, as: UTF8.self) == "\"mermaid\"")
        #expect(try JSONDecoder().decode(DiagramLanguage.self, from: data) == .mermaid)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(DiagramLanguage.self, from: Data("\"A\"".utf8)) }
    }

    @Test func fencesMatchExactly() throws {
        let registry = try registry([:])
        #expect(registry.language(forFence: "alpha") == alpha)
        #expect(registry.language(forFence: "  a\t") == alpha)
        #expect(registry.language(forFence: "beta") == beta)
        #expect(registry.language(forFence: "Alpha") == nil)
        #expect(registry.language(forFence: "alpha extra") == nil)
        #expect(registry.language(forFence: "gamma") == nil)
    }

    @Test func fileNamesMatchTheLongestExtension() throws {
        let registry = try registry([:])
        #expect(registry.language(forFileName: "chart.al.json") == alpha)
        #expect(registry.language(forFileName: "chart.JSON") == beta)
        #expect(registry.language(forFileName: "Diagram.AL") == alpha)
        #expect(registry.language(forFileName: "al") == nil)
        #expect(registry.language(forFileName: "notes.md") == nil)
    }

    @Test func refusesConflicts() {
        let one = FakeEngine.descriptor(alpha, fences: ["x"], extensions: ["e"])
        #expect(throws: DiagramRegistryError.languageClaimedTwice(alpha)) {
            try DiagramRegistry([.init(descriptor: one) { FakeEngine() }, .init(descriptor: one) { FakeEngine() }])
        }
        #expect(throws: DiagramRegistryError.fenceClaimedTwice("x")) {
            try DiagramRegistry([.init(descriptor: one) { FakeEngine() },
                                 .init(descriptor: FakeEngine.descriptor(beta, fences: ["x"])) { FakeEngine() }])
        }
        #expect(throws: DiagramRegistryError.fileExtensionClaimedTwice("E")) {
            try DiagramRegistry([.init(descriptor: one) { FakeEngine() },
                                 .init(descriptor: FakeEngine.descriptor(beta, extensions: ["E"])) { FakeEngine() }])
        }
        #expect(throws: DiagramRegistryError.invalidName("Bad Name")) {
            try DiagramRegistry([.init(descriptor: FakeEngine.descriptor(alpha, fences: ["Bad Name"])) { FakeEngine() }])
        }
    }

    @Test func createsEnginesLazily() async throws {
        let engines = [alpha: FakeEngine(), beta: FakeEngine()]
        let registry = try registry(engines)
        #expect(!registry.isLoaded(alpha))
        #expect(registry.cached(DiagramRequest(language: alpha, source: "x")) == nil)
        #expect(!registry.isLoaded(alpha))
        let artwork = try await registry.render(DiagramRequest(language: alpha, source: "x", appearance: .dark))
        #expect(artwork.language == alpha)
        #expect(artwork.baseline == artwork.height)
        #expect(registry.isLoaded(alpha))
        #expect(!registry.isLoaded(beta))
        #expect(engines[alpha]!.renders.map(\.appearance) == [.dark])
    }

    @Test func cachedReadsTheEngine() async throws {
        let engines = [alpha: FakeEngine(), beta: FakeEngine()]
        let registry = try registry(engines)
        let good = DiagramRequest(language: alpha, source: "x")
        let bad = DiagramRequest(language: alpha, source: "bad")
        _ = try await registry.render(good)
        await #expect(throws: DiagramError.self) { try await registry.render(bad) }
        #expect(try registry.cached(good)?.get().svg == "<svg/>")
        guard case .failure(.parse(let diagnostic))? = registry.cached(bad) else {
            Issue.record("expected a cached parse error")
            return
        }
        #expect(diagnostic.description == "Line 1, column 1: bad")
        registry.reset()
        #expect(engines[alpha]!.resets == 1)
        #expect(registry.cached(good) == nil)
    }

    @Test func unsupportedLanguage() async throws {
        let registry = DiagramRegistry()
        await #expect(throws: DiagramError.unsupportedLanguage(.mermaid)) {
            try await registry.render(DiagramRequest(language: .mermaid, source: "graph TD"))
        }
    }

    @Test func foreignErrorsBecomeEngineErrors() async throws {
        struct Boom: Error {}
        let engine = FakeEngine()
        engine.failure = Boom()
        let registry = try registry([alpha: engine, beta: FakeEngine()])
        do {
            _ = try await registry.render(DiagramRequest(language: alpha, source: "x"))
            Issue.record("expected an error")
        } catch let error as DiagramError {
            #expect(error.isTransient)
        }
    }

    @Test func cancellationIsNotWrapped() async throws {
        let engine = FakeEngine()
        engine.failure = CancellationError()
        let registry = try registry([alpha: engine, beta: FakeEngine()])
        await #expect(throws: CancellationError.self) {
            try await registry.render(DiagramRequest(language: alpha, source: "x"))
        }
    }

    @Test func batchKeepsOrderAndGroupsByLanguage() async throws {
        let engines = [alpha: FakeEngine(), beta: FakeEngine()]
        let registry = try registry(engines)
        let gamma = DiagramLanguage(id: "gamma")!
        let requests = [
            DiagramRequest(language: beta, source: "1"),
            DiagramRequest(language: alpha, source: "2"),
            DiagramRequest(language: gamma, source: "3"),
            DiagramRequest(language: alpha, source: "bad"),
        ]
        let results = try await registry.render(batch: requests)
        #expect(results.count == 4)
        #expect(try results[0].get().language == beta)
        #expect(try results[1].get().language == alpha)
        #expect(results[2] == .failure(.unsupportedLanguage(gamma)))
        guard case .failure(.parse) = results[3] else {
            Issue.record("expected a parse error")
            return
        }
        #expect(engines[alpha]!.renders.map(\.source) == ["2", "bad"])
    }

    @Test func prewarmAndUnload() async throws {
        let engines = [alpha: FakeEngine(), beta: FakeEngine()]
        let registry = try registry(engines)
        await registry.prewarm([beta])
        #expect(engines[beta]!.prewarms == 1)
        #expect(!registry.isLoaded(alpha))
        await registry.prewarm()
        #expect(engines[alpha]!.prewarms == 1)
        registry.unload()
        #expect(!registry.isLoaded(alpha) && !registry.isLoaded(beta))
        #expect(engines[beta]!.resets == 1)
    }
}
