// SPDX-License-Identifier: Apache-2.0
@_exported import DiagramKit
#if canImport(VectorKit)
import VectorKit
#endif

/// The link between DiagramKit and Swift-VectorKit, which turns an engine's
/// SVG into one vector PDF page.
///
/// The SVG-to-artwork step that the VectorKit engines each carry today moves
/// here. VectorKit's Rust bridge has no visionOS build; there the engines keep
/// their WebKit PDF path.
public enum DiagramKitVector {
    /// Whether VectorKit is linked on this platform.
    public static var isAvailable: Bool {
        #if canImport(VectorKit)
        true
        #else
        false
        #endif
    }
}
