// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// A client that uses only Swift-DiagramKit (issue #10). It uses the public API of both
// products, and `../verify.sh contract` fails if its graph holds any package but DiagramKit.
// `RegistryTests` is a symbolic link to the client tests of ../Wave2.
let package = Package(
    name: "DiagramKitContractClient",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    dependencies: [.package(name: "Swift-DiagramKit", path: "../..")],
    targets: [
        .testTarget(name: "RegistryTests", dependencies: [
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .testTarget(name: "WebResourceTests", dependencies: [
            .product(name: "DiagramKitWeb", package: "Swift-DiagramKit"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
