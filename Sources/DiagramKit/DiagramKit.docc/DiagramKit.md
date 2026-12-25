# ``DiagramKit``

The shared infrastructure of the Swift diagram engines.

## Overview

`DiagramKit` is the contract between the engines and
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams): the
``DiagramEngine`` protocol, ``DiagramRequest`` and ``DiagramArtwork``, one
``DiagramError`` for every engine, and the ``DiagramRegistry`` that routes a
source to the engine for its language. Every engine package depends on it, and
Swift-Diagrams re-exports it as its `Diagrams` module.

It contains no engine, no catalogue and no assets.

## Topics

### Essentials

- ``DiagramRegistry``
- ``DiagramRequest``
- ``DiagramStyle``
- ``DiagramPart``
- ``DiagramPartStyle``
- ``DiagramLook``
- ``DiagramColor``
- ``DiagramArtwork``

### Languages

- ``DiagramLanguage``
- ``DiagramSourceFormat``
- ``DiagramAppearance``
- ``DiagramSize``

### Errors and caching

- <doc:ErrorsAndCaching>
- ``DiagramError``
- ``DiagramDiagnostic``
- ``DiagramRegistryError``

### Engines

- <doc:AddingAnEngine>
- ``DiagramEngine``
- ``DiagramEngineDescriptor``
