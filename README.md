# Swift-DiagramKit

The shared infrastructure of the Swift diagram engines: the engine contract,
the shared scene and export, and the helpers that each engine carries a copy
of today. Every engine depends on it;
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) depends on the
engines and re-exports DiagramKit as its `Diagrams` module.

## Place in the dependency graph

```
Swift-DiagramKit → engines → Swift-Diagrams, Swift-Diagram-Engine
```

DiagramKit has no package dependencies. It must stay below the engines: an
engine never depends on the package that collects them, and DiagramKit never
depends on an engine.

It also takes no token or font provider. The host resolves its design tokens
and fonts, converts sizes to points once, and passes the result as a
`DiagramStyle`; DiagramKit carries the family name and the points unchanged.
A host that uses `DesignTokens` or `Typography` itself declares that package
itself.

## Products

- **`DiagramKit`**: `DiagramEngine`, `DiagramEngineDescriptor`,
  `DiagramRequest`, `DiagramArtwork`, `DiagramError`, `DiagramLanguage` and
  `DiagramRegistry`, moved here unchanged from Swift-Diagrams 0.3.
  Since 0.3.1, `DiagramRequest.style` (`DiagramStyle`: font, ink, background,
  line and accent color, data palette) lets a document's style sheet reach
  every engine; each engine fills its own defaults from it, and what the
  source sets itself wins.
  `DiagramStyle.parts` styles single parts: nodes, edges, edge labels, groups,
  notes, the title, axes and the legend.
  `DiagramStyle.fills` gives categories a gradient or a pattern on top of their
  palette color, and `DiagramStyle.marks` sets corners, gaps, a light gradient
  and the width of data lines. An engine that can't draw one keeps the color.
  `DiagramStyle.look` chooses between the normal and the hand-drawn notebook
  look (`DiagramLook`).
  `DiagramStyle.values` places the values of bars and `DiagramStyle.grid` says
  how dense their grid is; without them the engine decides.
  `DiagramScene` is the drawing that the native engines share: shapes, texts,
  images and groups with the terms of SVG, and beside them a list of
  `DiagramElement`s with a stable ID, a role, a label, a text for the pointer
  and data. `scene.svg()` writes it as SVG on every platform, with a
  `data-element` on each part. PDF and PNG come from that SVG.
  `SceneHitTester` finds the element at a point. `DiagramStyle.highlight` says
  how a selected element looks. An engine that makes a scene puts it in
  `DiagramArtwork.scene`.
- **`DiagramKitUI`**: `DiagramSceneView`, the SwiftUI view of a scene, for Apple
  platforms: text at the pointer, a selection binding, `onElementTap`,
  a context menu for each element that copies its name and value and takes
  entries of the app (`elementMenu`), arrow keys, and an
  accessibility element for each part. `SceneFonts` takes a loader for fonts
  that aren't installed; Swift-Typography's `coreTextFont(size:)` is one.
  `SceneFont.fallbacks` names the fonts for characters that a font lacks, in
  the same order for the view and the SVG.
- **`DiagramKitWeb`**: helpers for engines that run JavaScript in
  JavaScriptCore or WebKit:
  - `WebDOM` installs a small deterministic browser surface in three
    scripts, so browser chart libraries run in a bare JavaScriptCore context
    without WebKit:
    1. `runtime.js` (`DiagramKitRuntime`): fixed UTC clock, seeded
       `Math.random`, virtual timers and animation frames run by the host
       (`WebDOM.runTimers`), tracking of unhandled promise rejections,
       recording console, `structuredClone`, no network.
    2. `dom.js` (`DiagramKitDOM`): element trees, attributes, styles,
       selectors, `innerHTML` as raw markup, inert events, XML serialization,
       text metrics.
    3. `canvas.js`: a 2D canvas with a pixel buffer, ink boxes for
       `fillText`, stored-block PNG.

    Loading defines only the two namespaces; `DiagramKitRuntime.install()`
    and `DiagramKitDOM.install()` set globals for libraries that need them.
  - `WebTextMeasurer` measures text with CoreText for that DOM's
    `__measureText(cssFont, text)` host function; `CSSFont` parses CSS font
    shorthands.
  - `WebNotebook` draws the notebook look: it takes the finished SVG of any
    engine and redraws its shapes as if by hand, with the bundled
    [rough.js](https://roughjs.com) 4.6.6 (MIT, licence in
    `Resources/rough.js`). It changes no layout and no text, and equal SVG
    gives equal bytes. Areas stay plain where hatching would harm reading:
    under text as light or as dark as the paper, with more than nine fill colors,
    in contours and maps, and where they are small or hardly differ from the paper.
    Areas side by side are all hatched or all plain. It ships no font: `WebNotebook.fontFamily` names Noteworthy,
    which macOS and iOS include, for hosts that name none.

It stays lean on purpose: no engine, no catalogue, no assets and no binary
dependency. [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit)
ships a prebuilt Rust bridge that SwiftPM downloads for every package in the
graph (and that needs `unzip` on Linux), so the engines that draw through
VectorKit depend on it directly. That keeps DiagramKit buildable on Linux and
WebAssembly for the native engines.

## Status

The engine contract has moved here from Swift-Diagrams. `DiagramKitWeb` has
the shared browser surface since 0.3.0: Swift-Plot runs Observable Plot on it, and
Swift-AntV and Swift-PlantUML can replace their own copies of the same DOM
with it. The scripts are tested in Node (`node --test Tests/JavaScript/*.test.mjs`) and in
JavaScriptCore (`swift test`).

0.2.0 removed the `DiagramKitVector` product and the Swift-VectorKit
dependency of 0.1.0.

## Integration clients

`Integration/` holds isolated packages that use DiagramKit as another package
would. Nothing depends on them.

- `Integration/Contract` imports only DiagramKit and DiagramKitWeb and fails if
  the graph holds any other package.
- `Integration/Styles` resolves font roles with the released Swift-Styles 0.1.x
  (trait `FontResolution`), Swift-Typography and Swift-Fonts, and hands them on
  as a `DiagramStyle`.
- `Integration/Scene` lays out graphs of Swift-Graph-Graphics with fonts of
  Swift-Fonts and writes the SVG, on Linux too. On the Mac it compares the view
  with the PDF that Swift-VectorKit makes from the SVG:
  `swift run scene-proof <examples of Swift-Graph-Graphics> <output folder>`.
- `Integration/Wave2` is the earlier qualification on fixed revisions.

`Integration/verify.sh contract` and `Integration/verify.sh styles` run the
first two; `Integration/check-api.sh` compares the public API with the last
release tag.
