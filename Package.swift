// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-DiagramKit is the shared infrastructure of the Swift diagram engines.
// It sits below every engine and has no package dependencies of its own:
//
//   Swift-DiagramKit → engines → Swift-Diagrams, Swift-Diagram-Engine
//
// Fonts, colors and design tokens are resolved above it, by the host. What
// reaches an engine is a `DiagramStyle` of plain values (a family name, points,
// sRGB colors), so hosts on any token provider can use the same contract.
//
// - `DiagramKit`: the engine contract: `DiagramEngine`, `DiagramRequest`,
//   `DiagramArtwork`, `DiagramError` and `DiagramRegistry`, plus the shared
//   scene (`DiagramScene`) and its SVG. Swift-Diagrams re-exports it as its
//   `Diagrams` module.
// - `DiagramKitUI`: the SwiftUI view of a scene. Empty off Apple platforms.
// - `DiagramKitWeb`: helpers for engines that run JavaScript in JavaScriptCore
//   or WebKit: `WebDOM` (a deterministic browser surface in three layers:
//   runtime.js, dom.js, canvas.js), `WebTextMeasurer` (CoreText metrics)
//   and `WebNotebook` (the hand-drawn look, with rough.js).
//
// It stays lean on purpose: no engine, no catalogue, no assets, no token
// provider and no binary dependency. Swift-VectorKit ships a prebuilt Rust
// bridge that SwiftPM downloads for every package in the graph, so the engines
// that draw through VectorKit depend on it directly instead of through
// DiagramKit.
let package = Package(
    name: "Swift-DiagramKit",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "DiagramKit", targets: ["DiagramKit"]),
        .library(name: "DiagramKitUI", targets: ["DiagramKitUI"]),
        .library(name: "DiagramKitWeb", targets: ["DiagramKitWeb"]),
    ],
    targets: [
        .target(name: "DiagramKit"),
        .target(name: "DiagramKitUI", dependencies: ["DiagramKit"]),
        .target(name: "DiagramKitWeb", dependencies: ["DiagramKit"], resources: [
            .copy("Resources/runtime.js"), .copy("Resources/dom.js"), .copy("Resources/canvas.js"),
            .copy("Resources/rough.js"), .copy("Resources/notebook.js"),
        ]),
        .testTarget(name: "DiagramKitTests", dependencies: ["DiagramKit"]),
        .testTarget(name: "DiagramKitUITests", dependencies: ["DiagramKitUI"]),
        .testTarget(name: "DiagramKitWebTests", dependencies: ["DiagramKitWeb"]),
    ],
    swiftLanguageModes: [.v6]
)
