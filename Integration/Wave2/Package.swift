// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
import Foundation

// Wave 2 consumer qualification of DiagramKit (issue #8, Swift-Typography#22).
// An isolated client: nothing depends on it, and it leaves the published
// manifest of Swift-DiagramKit (../../Package.swift) and its ranges unchanged.
// `verify.sh` resolves it fresh and records what SwiftPM actually resolved.
//
//   WAVE2_VARIANT=baseline   DiagramKit from this checkout on the ranges its
//                            manifest declares (whatever resolves today).
//   WAVE2_VARIANT=candidate  (default) the same checkout with root revision pins
//                            for the Wave 2 candidate tuple. Root pins override
//                            the ranges that packages declare for each other.
//
// DiagramKit itself has had no package dependencies since issue #10, so the
// baseline graph now holds DiagramKit alone; the records in results/ are from
// before that, when it declared DesignTokens `from: "0.1.0"`.
//
// `Wave2ClientTests` imports only DiagramKit. `Wave2HandoffTests` (candidate
// only) shows that a role resolved by DesignTokens reaches DiagramKit as its
// display name and its points, unchanged.
let candidate = ProcessInfo.processInfo.environment["WAVE2_VARIANT"] != "baseline"

var dependencies: [Package.Dependency] = [
    .package(name: "Swift-DiagramKit", path: "../.."),
]
var targets: [Target] = [
    .testTarget(name: "Wave2ClientTests", dependencies: [
        .product(name: "DiagramKit", package: "Swift-DiagramKit"),
    ]),
]
if candidate {
    dependencies += [
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "4173189ef95056d3b37779f17cb385736a3fc991"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "119a54f6582539db2d00733ba2d2c924aabbff6d"),
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", exact: "0.1.1"),
        .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", revision: "219b5643d31b863bd5968ae2c147f9481a11013c"),
    ]
    targets.append(.testTarget(name: "Wave2HandoffTests", dependencies: [
        .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        .product(name: "DesignTokens", package: "Swift-DesignTokens"),
        .product(name: "Typography", package: "Swift-Typography"),
    ]))
}

let package = Package(
    name: "Wave2DiagramKitClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v6]
)
