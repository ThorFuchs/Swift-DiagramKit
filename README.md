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
                                   Swift-VectorKit ───↗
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
- **`DiagramKitVector`**: the link to
  [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit); macOS and
  iOS only.

It stays lean on purpose: no engine, no catalogue and no assets.

## Status

The engine contract has moved here from Swift-Diagrams. `DiagramKitWeb` and
`DiagramKitVector` are empty namespaces that the copied engine code moves
into next.
