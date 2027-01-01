// SPDX-License-Identifier: Apache-2.0
import DiagramKit
import DiagramKitUI
import Testing
#if canImport(CoreText)
import CoreText
import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

private let red = DiagramColor(red: 255, green: 0, blue: 0), blue = DiagramColor(red: 0, green: 0, blue: 255), green = DiagramColor(red: 0, green: 255, blue: 0)
private let a = DiagramElementID("mark", "a"), b = DiagramElementID("mark", "b")

private func scene() -> DiagramScene {
    func bar(_ x: Double, _ id: DiagramElementID) -> SceneNode { .shape(.init(.rect(.init(x: x, y: 20, width: 40, height: 60)), fill: .color(red), element: id)) }
    return .init(size: .init(width: 120, height: 100), background: .init(red: 255, green: 255, blue: 255), title: "Bars", nodes: [bar(10, a), bar(70, b)],
                 elements: [.init(a, role: "mark", label: "A"), .init(b, role: "mark", label: "B", hint: "Hint of B")])
}

/// Red, green, blue and alpha of the pixel at a point of the scene.
private func pixel(_ image: CGImage, _ x: Double, _ y: Double, scale: Double = 2) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: -(x * scale).rounded(.down), y: -(Double(image.height) - 1 - (y * scale).rounded(.down)), width: Double(image.width), height: Double(image.height)))
    return bytes
}

@Test func theSceneIsPaintedTheRightWayUp() throws {
    let image = try #require(ScenePainter(scene()).image())
    #expect(image.width == 240 && image.height == 200)
    var broken = scene()
    broken.size = .init(width: 119.6, height: 99.6)
    #expect(pixel(try #require(ScenePainter(broken).image()), 119.5, 99.5) == [255, 255, 255, 255])
    #expect(pixel(image, 30, 50) == [255, 0, 0, 255] && pixel(image, 30, 90) == [255, 255, 255, 255] && pixel(image, 60, 50) == [255, 255, 255, 255])
}

@Test func aSelectionMarksOneElementAndFadesTheOthers() throws {
    let image = try #require(ScenePainter(scene()).image(selection: a, highlight: .init(color: blue, width: 4, othersOpacity: 0.5)))
    #expect(pixel(image, 30, 50) == [255, 0, 0, 255] && pixel(image, 11, 50) == [0, 0, 255, 255])
    let faded = pixel(image, 90, 50)
    #expect(faded[0] == 255 && abs(Int(faded[1]) - 128) <= 2 && faded[1] == faded[2])
}

@Test func aSelectedLineTakesItsArrowheadAlong() throws {
    let edge = DiagramElementID("edge", "1"), ink = DiagramColor(red: 0, green: 0, blue: 0)
    let scene = DiagramScene(size: .init(width: 60, height: 20), nodes: [
        .shape(.init(.path([.move(.init(x: 5, y: 10)), .line(.init(x: 40, y: 10))]), stroke: .init(ink, width: 2), element: edge)),
        .shape(.init(.path([.move(.init(x: 55, y: 10)), .line(.init(x: 40, y: 3)), .line(.init(x: 40, y: 17)), .close]), fill: .color(ink), element: edge)),
    ], elements: [.init(edge, role: "edge", label: "")])
    let image = try #require(ScenePainter(scene).image(selection: edge, highlight: .init(color: blue, width: 2)))
    #expect(pixel(image, 20, 10) == [0, 0, 255, 255] && pixel(image, 20, 11.5) == [0, 0, 255, 255] && pixel(image, 44, 10) == [0, 0, 255, 255])
}

@Test func patternsStartAtTheOrigin() throws {
    var scene = DiagramScene(size: .init(width: 40, height: 20), nodes: [.shape(.init(.rect(.init(x: 13, y: 0, width: 27, height: 20)), fill: .pattern("stripes")))])
    scene.resources.tiles["stripes"] = .init(size: .init(width: 10, height: 10), shapes: [
        .init(.rect(.init(x: 0, y: 0, width: 10, height: 10)), fill: .color(red)), .init(.rect(.init(x: 0, y: 0, width: 5, height: 10)), fill: .color(blue)),
    ])
    let image = try #require(ScenePainter(scene).image())
    #expect(pixel(image, 14, 5) == [0, 0, 255, 255] && pixel(image, 17, 5) == [255, 0, 0, 255] && pixel(image, 22, 15) == [0, 0, 255, 255] && pixel(image, 5, 5)[3] == 0)
}

@Test func textIsPlacedByItsAnchorAndTurned() throws {
    func ink(_ change: (inout SceneText) -> Void) throws -> CGRect {
        var text = SceneText("HHHH", at: .init(x: 100, y: 100), font: "f", size: 20, width: 60, color: red)
        change(&text)
        let scene = DiagramScene(size: .init(width: 200, height: 200), nodes: [.text(text)], resources: .init(fonts: ["f": .init(family: "Helvetica")]))
        let image = try #require(ScenePainter(scene).image(scale: 1))
        var box = CGRect.null
        for y in 0..<200 { for x in 0..<200 where pixel(image, Double(x), Double(y), scale: 1)[3] > 100 { box = box.union(CGRect(x: x, y: y, width: 1, height: 1)) } }
        return box
    }
    let left = try ink { _ in }, center = try ink { $0.anchor = .center }, right = try ink { $0.anchor = .right }, turned = try ink { $0.rotation = 90 }
    #expect(left.minX >= 100 && abs(left.maxY - 100) <= 1 && right.maxX <= 100 && abs(center.midX - 100) <= 2)
    // Clockwise: the line runs down.
    #expect(turned.minY >= 100 && turned.minX >= 99 && turned.height > turned.width)
}

@Test func aFallbackDrawsWhatTheFontLacks() throws {
    final class Asked: @unchecked Sendable { var families: [String] = [] }
    let asked = Asked()
    let fonts = SceneFonts { font, size in asked.families.append(font.family ?? ""); return nil }
    func image(_ string: String, _ font: SceneFont, _ fonts: SceneFonts) throws -> Data {
        let text = SceneText(string, at: .init(x: 10, y: 60), font: "f", size: 40, width: 80, color: red)
        let scene = DiagramScene(size: .init(width: 200, height: 80), nodes: [.text(text)], resources: .init(fonts: ["f": font]))
        return try #require(ScenePainter(scene, fonts: fonts).image(scale: 1)?.dataProvider?.data) as Data
    }
    // Courier has no Hebrew. The list names two fonts that have it and draw it differently.
    let one = try image("שלום", .init(family: "Courier", fallbacks: ["Times New Roman", "Arial Hebrew"]), fonts)
    let other = try image("שלום", .init(family: "Courier", fallbacks: ["Arial Hebrew", "Times New Roman"]), .system)
    #expect(try one == image("שלום", .init(family: "Times New Roman"), .system))
    #expect(try other == image("שלום", .init(family: "Arial Hebrew"), .system) && one != other)
    #expect(asked.families == ["Courier", "Times New Roman"])
    asked.families = []
    _ = try image("Label", .init(family: "Helvetica", fallbacks: ["Times New Roman"]), fonts)
    #expect(asked.families == ["Helvetica"])
}

@Test func theLoaderDecidesAboutTheFontAndIsAskedOnce() {
    final class Count: @unchecked Sendable { var value = 0 }
    let count = Count()
    let fonts = SceneFonts { font, size in
        count.value += 1
        return font.family == "Mine" ? CTFontCreateWithName("Courier" as CFString, size, nil) : nil
    }
    for _ in 0..<3 { #expect(CTFontCopyFamilyName(fonts.font(.init(family: "Mine"), size: 12)) as String == "Courier") }
    #expect(count.value == 1)
    #expect(CTFontCopyFamilyName(fonts.font(.init(family: "Helvetica"), size: 12)) as String == "Helvetica")
    let bold = fonts.font(.init(weight: 700), size: 12)
    #expect(CTFontGetSymbolicTraits(bold).contains(.traitBold))
}

@MainActor @Test func theViewDrawsWhatThePainterDraws() throws {
    let renderer = ImageRenderer(content: DiagramSceneView(scene(), selection: .constant(a)))
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    #expect(image.width == 240 && image.height == 200)
    #expect(pixel(image, 30, 50) == [255, 0, 0, 255])
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
/// Tests never run in the active app, and its first click would only activate the window.
private final class HostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The view in a window, driven by the events that a mouse makes.
@MainActor private struct Stage {
    let window: NSWindow
    let host: NSView

    init(_ view: some View) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: .init(x: 200, y: 200, width: 120, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        host = HostingView(rootView: view.frame(width: 120, height: 100))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        settle()
    }

    func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3)) }

    func event(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: .init(x: x, y: 100 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    func click(_ x: Double, _ y: Double) throws {
        window.sendEvent(try event(.leftMouseDown, x, y))
        window.sendEvent(try event(.leftMouseUp, x, y))
        settle()
    }

    /// Moves the pointer into the view, without the real pointer: the window doesn't pass such events on, so the view gets them directly.
    func hover(_ x: Double, _ y: Double) throws {
        host.updateTrackingAreas()
        let area = try #require(host.trackingAreas.first), move = try event(.mouseMoved, x, y)
        host.mouseEntered(with: try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: move.locationInWindow, modifierFlags: [], timestamp: move.timestamp,
                                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                                    trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()), userData: nil)))
        host.mouseMoved(with: move)
        settle()
    }

    /// The context menu at a point.
    func menu(_ x: Double, _ y: Double) throws -> NSMenu? {
        let press = try event(.rightMouseDown, x, y)
        guard let target = host.hitTest(.init(x: x, y: host.isFlipped ? y : 100 - y)), let menu = target.menu(for: press) else { return nil }
        menu.delegate?.menuNeedsUpdate?(menu)
        return menu
    }
}

@MainActor @Test func aClickSelectsAndReportsTheElement() throws {
    final class State { var selection: DiagramElementID?, taps: [DiagramElementID] = [] }
    let state = State()
    let stage = Stage(DiagramSceneView(scene(), selection: .init { state.selection } set: { state.selection = $0 })
        .onElementTap { state.taps.append($0.id) }
        .elementMenu { Button("About \($0.label)") {} })
    try stage.click(90, 50)
    #expect(state.selection == b && state.taps == [b])
    try stage.click(60, 10)
    #expect(state.selection == nil && state.taps == [b])
}

@MainActor @Test func everyElementHasItsOwnMenu() throws {
    let stage = Stage(DiagramSceneView(scene()).elementMenu { Button("About \($0.label)") {} })
    func titles(_ x: Double, _ y: Double) throws -> [String] { try stage.menu(x, y)?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }
    #expect(try titles(30, 50) == ["About A", "Copy"])
    #expect(try titles(90, 50) == ["About B", "Copy"])
    #expect(try titles(60, 10) == [])
}

@MainActor @Test func theMenuCopiesTheElement() throws {
    let before = NSPasteboard.general.string(forType: .string)
    defer {
        NSPasteboard.general.clearContents()
        if let before { NSPasteboard.general.setString(before, forType: .string) }
    }
    let menu = try #require(try Stage(DiagramSceneView(scene()).copyTitle("Take")).menu(90, 50))
    let index = try #require(menu.items.firstIndex { $0.title == "Take" })
    menu.performActionForItem(at: index)
    #expect(NSPasteboard.general.string(forType: .string) == "B")
    #expect(try Stage(DiagramSceneView(scene()).copyTitle(nil)).menu(90, 50)?.items.isEmpty ?? true)
}

@MainActor @Test func theHintOfAnElementAppearsAtThePointer() throws {
    func shows(_ hint: String?) throws -> Bool {
        var scene = scene()
        scene.elements[1].hint = hint
        let stage = Stage(DiagramSceneView(scene))
        func picture() throws -> Data {
            let map = try #require(stage.host.bitmapImageRepForCachingDisplay(in: stage.host.bounds))
            stage.host.cacheDisplay(in: stage.host.bounds, to: map)
            return try #require(map.tiffRepresentation)
        }
        let before = try picture()
        try stage.hover(90, 30)
        return try picture() != before
    }
    #expect(try shows("Hint of B"))
    #expect(try !shows(""))
}
#endif
#endif
