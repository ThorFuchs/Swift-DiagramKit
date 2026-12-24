# Adding an engine

Draw a language that the standard engines of Swift-Diagrams don't cover.

## Conform to the protocol

Conform a class to ``DiagramEngine``. It receives a ``DiagramRequest`` and
returns ``DiagramArtwork``, maps its own errors to ``DiagramError``, and may
answer ``DiagramEngine/cached(_:)``, ``DiagramEngine/prewarm()`` and
``DiagramEngine/reset()``.

## Take on the document style

A request may carry a ``DiagramStyle``: font family and size, ink, background,
line and accent color, and a data palette. Call ``DiagramStyle/validate()``
first, then map each field that is set to the engine's own options (a theme,
default attributes or a config). Fill defaults only: what the source sets
itself wins. Nil fields keep the engine's own values.

``DiagramStyle/parts`` says what single parts do differently, such as nodes or
notes. Map each ``DiagramPart`` to the closest part of the language, and let its
values win over the general ones. Ignore parts and fields the engine has no
option for.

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
