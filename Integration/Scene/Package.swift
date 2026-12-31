// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Proves the scene from end to end: a graph measured with a font of the catalogue, its SVG, the view and the PDF.
// TODO: released versions instead of revisions, once Swift-Typography and Swift-Graph-Graphics have them.
let package = Package(
    name: "DiagramKitSceneClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-DiagramKit", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Graph-Graphics.git", revision: "8973697e8701ef0110b3b899e07dbbed8113668a", traits: ["DiagramScene"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "899d5706e8a00537cfb0dbff116a3286b1c22dfc"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", from: "0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.4.0"),
    ],
    targets: [
        .executableTarget(name: "scene-proof", dependencies: [
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "DiagramKitUI", package: "Swift-DiagramKit"),
            .product(name: "GraphGraphicsCore", package: "Swift-Graph-Graphics"),
            .product(name: "GraphGraphicsScene", package: "Swift-Graph-Graphics"),
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "FontPackSans", package: "Swift-Fonts"),
            .product(name: "FontPackLanguage", package: "Swift-Fonts"),
            .product(name: "VectorKit", package: "Swift-VectorKit", condition: .when(platforms: [.macOS])),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
