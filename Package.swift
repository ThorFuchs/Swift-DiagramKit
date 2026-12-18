// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-DiagramKit is the shared infrastructure of the Swift diagram engines.
// It sits below every engine and above the design foundation:
//
//   Swift-Fonts → Swift-Typography ─┐
//                 Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
//
// - `DiagramKit`: the engine contract: `DiagramEngine`, `DiagramRequest`,
//   `DiagramArtwork`, `DiagramError` and `DiagramRegistry`, plus the shared
//   scene and export as they move here. Swift-Diagrams re-exports it as its
//   `Diagrams` module.
// - `DiagramKitWeb`: helpers for engines that run JavaScript in JavaScriptCore
//   or WebKit: `WebDOM` (a deterministic browser surface in three layers:
//   runtime.js, dom.js, canvas.js) and `WebTextMeasurer` (CoreText metrics).
//
// It stays lean on purpose: no engine, no catalogue, no assets, and no binary
// dependency. Swift-VectorKit ships a prebuilt Rust bridge that SwiftPM
// downloads for every package in the graph, so the engines that draw through
// VectorKit depend on it directly instead of through DiagramKit.
let package = Package(
    name: "Swift-DiagramKit",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "DiagramKit", targets: ["DiagramKit"]),
        .library(name: "DiagramKitWeb", targets: ["DiagramKitWeb"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", from: "0.1.0"),
    ],
    targets: [
        .target(name: "DiagramKit", dependencies: [
            .product(name: "DesignTokens", package: "Swift-DesignTokens"),
        ]),
        .target(name: "DiagramKitWeb", dependencies: ["DiagramKit"], resources: [
            .copy("Resources/runtime.js"), .copy("Resources/dom.js"), .copy("Resources/canvas.js"),
        ]),
        .testTarget(name: "DiagramKitTests", dependencies: ["DiagramKit"]),
        .testTarget(name: "DiagramKitWebTests", dependencies: ["DiagramKitWeb"]),
    ],
    swiftLanguageModes: [.v6]
)
