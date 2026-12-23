// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// A host that resolves its font roles with Swift-Styles and hands them to DiagramKit (issue #10).
// All of it is outside DiagramKit: this client declares the token and font packages itself, by
// released versions, and requests the trait that gives the `DesignTokens` module its
// `Theme` and `resolveTypography` API. `../verify.sh styles` checks what SwiftPM resolved.
let package = Package(
    name: "DiagramKitStylesClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [
        .package(name: "Swift-DiagramKit", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", .upToNextMinor(from: "0.1.0"),
                 traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", .upToNextMinor(from: "0.3.1")),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", .upToNextMinor(from: "0.3.1")),
    ],
    targets: [
        .testTarget(name: "StylesHandoffTests", dependencies: [
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "DesignTokens", package: "Swift-Styles"),
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "Fonts", package: "Swift-Fonts"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
