// swift-tools-version: 6.4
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
//   or WebKit.
// - `DiagramKitVector`: the link to Swift-VectorKit (SVG to vector PDF). Its
//   Rust bridge has no visionOS build, so the link is macOS and iOS only.
//
// It stays lean on purpose: no engine, no catalogue, no assets.
let package = Package(
    name: "Swift-DiagramKit",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "DiagramKit", targets: ["DiagramKit"]),
        .library(name: "DiagramKitWeb", targets: ["DiagramKitWeb"]),
        .library(name: "DiagramKitVector", targets: ["DiagramKitVector"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", from: "0.1.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.2.0"),
    ],
    targets: [
        .target(name: "DiagramKit", dependencies: [
            .product(name: "DesignTokens", package: "Swift-DesignTokens"),
        ]),
        .target(name: "DiagramKitWeb", dependencies: ["DiagramKit"]),
        .target(name: "DiagramKitVector", dependencies: [
            "DiagramKit",
            .product(name: "VectorKit", package: "Swift-VectorKit", condition: .when(platforms: [.macOS, .iOS])),
        ]),
        .testTarget(name: "DiagramKitTests", dependencies: ["DiagramKit"]),
    ],
    swiftLanguageModes: [.v6]
)
