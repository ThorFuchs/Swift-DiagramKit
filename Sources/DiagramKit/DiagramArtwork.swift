// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#endif
import Foundation

/// A drawn diagram: one PDF page with a transparent background, the SVG
/// where the engine makes one, and its size in points.
///
/// Artwork is an immutable value; it can be cached, persisted (`Codable`)
/// and sent across actors.
public struct DiagramArtwork: Equatable, Sendable, Codable {
    /// The language the diagram was written in.
    public let language: DiagramLanguage
    /// One vector PDF page, with searchable text where the engine draws text.
    public let pdf: Data
    /// The engine's SVG, or nil if the engine makes none.
    ///
    /// The SVG contains only drawing elements, but it isn't a sanitization
    /// boundary: sanitize it before placing it in a web page you serve.
    public let svg: String?
    /// The width in points.
    public let width: Double
    /// The height in points.
    public let height: Double
    /// The distance from the top to the baseline, in points; the height for
    /// diagrams without a text baseline.
    public let baseline: Double
    /// The engine and the version of its output, such as
    /// `mermaid-12.3.0+swift-mermaid.3`. Artwork with equal requests and equal
    /// engine versions is identical.
    public let engineVersion: String
    /// The drawing with its elements, for a view with selection, or nil if the engine makes none.
    public var scene: DiagramScene?

    public init(language: DiagramLanguage, pdf: Data, svg: String?, width: Double, height: Double,
                baseline: Double? = nil, engineVersion: String) {
        self.language = language
        self.pdf = pdf
        self.svg = svg
        self.width = width
        self.height = height
        self.baseline = baseline ?? height
        self.engineVersion = engineVersion
    }

    /// The size in points.
    public var size: CGSize { CGSize(width: width, height: height) }

    /// The largest bitmap ``png(scale:)`` creates, in pixels.
    public static let maximumPixelCount = 64_000_000

    #if canImport(CoreGraphics)
    /// Rasterizes the PDF into a PNG image with a transparent background.
    ///
    /// The image is sRGB, ``size`` times `scale` pixels rounded up, with
    /// resolution metadata of `72 × scale` pixels per inch, so apps that
    /// honor it place it at ``size`` in points.
    /// - Throws: ``DiagramError/invalidOptions(_:)`` if `scale` isn't finite and
    ///   positive or the image would exceed ``maximumPixelCount``, and
    ///   ``DiagramError/engine(_:)`` if drawing or encoding fails.
    public func png(scale: Double = 2) throws(DiagramError) -> Data {
        guard scale.isFinite, scale > 0 else { throw .invalidOptions("scale must be finite and positive") }
        let pixelWidth = (width * scale).rounded(.up), pixelHeight = (height * scale).rounded(.up)
        guard pixelWidth >= 1, pixelHeight >= 1, pixelWidth * pixelHeight <= Double(Self.maximumPixelCount) else {
            throw .invalidOptions("the image would exceed \(Self.maximumPixelCount) pixels")
        }
        guard let provider = CGDataProvider(data: pdf as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { throw .engine("the PDF has no page") }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(pixelWidth), height: Int(pixelHeight), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw .engine("unable to create a bitmap") }
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.interpolationQuality = .high
        // PDF and bitmap contexts share a bottom-left origin; keep the top edge aligned.
        context.translateBy(x: 0, y: pixelHeight - height * scale)
        context.scaleBy(x: width * scale / box.width, y: height * scale / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw .engine("unable to encode PNG") }
        let dpi = 72 * scale
        CGImageDestinationAddImage(destination, image,
                                   [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw .engine("unable to encode PNG") }
        return data as Data
    }
    #endif
}
