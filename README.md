# Swift-DiagramKit

The shared infrastructure of the Swift diagram engines: the engine contract,
the shared scene and export, and the helpers that each engine carries a copy
of today. Every engine depends on it;
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) depends on the
engines and re-exports DiagramKit as its `Diagrams` module.

## Place in the dependency graph

```
Swift-Fonts → Swift-Typography ─┐
              Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

DiagramKit must stay below the engines: an engine never depends on
Swift-Diagrams, and DiagramKit never depends on an engine.

## Products

- **`DiagramKit`**: `DiagramEngine`, `DiagramEngineDescriptor`,
  `DiagramRequest`, `DiagramArtwork`, `DiagramError`, `DiagramLanguage` and
  `DiagramRegistry`, moved here unchanged from Swift-Diagrams 0.3. Resolved
  design tokens reach the engines through it.
- **`DiagramKitWeb`**: helpers for engines that run JavaScript in
  JavaScriptCore or WebKit.
It stays lean on purpose: no engine, no catalogue, no assets and no binary
dependency. [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit)
ships a prebuilt Rust bridge that SwiftPM downloads for every package in the
graph (and that needs `unzip` on Linux), so the engines that draw through
VectorKit depend on it directly. That keeps DiagramKit buildable on Linux and
WebAssembly for the native engines.

## Status

The engine contract has moved here from Swift-Diagrams. `DiagramKitWeb` is an
empty namespace that the copied engine code moves into next.

0.2.0 removed the `DiagramKitVector` product and the Swift-VectorKit
dependency of 0.1.0.
