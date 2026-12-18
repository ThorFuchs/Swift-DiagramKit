# Adding an engine

Draw a language that the standard engines of Swift-Diagrams don't cover.

## Conform to the protocol

Conform a class to ``DiagramEngine``. It receives a ``DiagramRequest`` and
returns ``DiagramArtwork``, maps its own errors to ``DiagramError``, and may
answer ``DiagramEngine/cached(_:)``, ``DiagramEngine/prewarm()`` and
``DiagramEngine/reset()``.

## Describe and register it

A ``DiagramEngineDescriptor`` names the language, its fence names and file name
extensions, the source format, the maximum source length and whether the engine
has a dark theme. Pass it with a factory to ``DiagramRegistry/Registration``;
the registry calls the factory the first time the language is needed.

```swift
let registry = try DiagramRegistry(DiagramRegistry.standardRegistrations + [
    DiagramRegistry.Registration(descriptor: myDescriptor) { MyEngine() },
])
```

The registry rejects two engines that claim the same language, fence name or
file name extension with ``DiagramRegistryError``.
