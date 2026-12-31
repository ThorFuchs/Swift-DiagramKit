// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI) && canImport(CoreText)
import DiagramKit
import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// A diagram with selection, texts at the pointer and a menu for each element.
///
/// ```swift
/// DiagramSceneView(scene, selection: $selected)
///     .onElementTap { element in open(element.id) }
///     .elementMenu { element in Button("Details") { show(element.id) } }
/// ```
///
/// The view keeps the proportions of the scene, fills the width it gets and never grows beyond the natural size.
/// - The text at the pointer is ``DiagramKit/DiagramElement/pointerText``.
/// - With a selection binding, a tap selects the element or, on empty ground, nothing. The left and right arrow keys
///   go through the elements in reading order, Return works like a tap and Escape clears the selection.
/// - The menu of each element can copy its name and value, ``DiagramKit/DiagramElement/copyText``, because the texts are drawn
///   and can't be marked. On the Mac, the Copy command copies the selected element. See ``copyTitle(_:)``.
/// - Assistive technologies get one element for each ``DiagramKit/DiagramElement``.
public struct DiagramSceneView<Menu: View>: View {
    private let scene: DiagramScene
    private let fonts: SceneFonts
    private let highlight: DiagramHighlight
    private let selection: Binding<DiagramElementID?>?
    private var onTap: ((DiagramElement) -> Void)?
    private let menu: ((DiagramElement) -> Menu)?
    private var copy: LocalizedStringKey?
    @State private var pointer: Pointer?

    private struct Pointer: Equatable { var element: DiagramElementID, position: CGPoint }

    private init(scene: DiagramScene, fonts: SceneFonts, highlight: DiagramHighlight, selection: Binding<DiagramElementID?>?,
                 onTap: ((DiagramElement) -> Void)?, menu: ((DiagramElement) -> Menu)?, copy: LocalizedStringKey? = "Copy") {
        self.scene = scene
        self.fonts = fonts
        self.highlight = highlight
        self.selection = selection
        self.onTap = onTap
        self.menu = menu
        self.copy = copy
    }

    /// Calls `action` for a tap or click on an element, and for Return on the selected one.
    public func onElementTap(_ action: @escaping (DiagramElement) -> Void) -> DiagramSceneView {
        var view = self
        view.onTap = action
        return view
    }

    /// The title of the menu entry that copies an element, or nil for no such entry. It is looked up in the
    /// strings of the app; without a translation it is "Copy".
    public func copyTitle(_ title: LocalizedStringKey?) -> DiagramSceneView {
        var view = self
        view.copy = title
        return view
    }

    /// Entries of the app in the context menu of each element, above the one that copies.
    public func elementMenu<Content: View>(@ViewBuilder _ content: @escaping (DiagramElement) -> Content) -> DiagramSceneView<Content> {
        .init(scene: scene, fonts: fonts, highlight: highlight, selection: selection, onTap: onTap, menu: content, copy: copy)
    }

    public var body: some View {
        let hits = SceneHitTester(scene)
        GeometryReader { geometry in
            let scale = scene.size.width > 0 ? geometry.size.width / scene.size.width : 1
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.withCGContext { cg in
                        cg.scaleBy(x: scale, y: scale)
                        ScenePainter(scene, fonts: fonts).draw(in: cg, selection: selection?.wrappedValue, highlight: highlight)
                    }
                }
                if menu != nil || copy != nil { SceneMenus(scene: scene, hits: hits, scale: scale, menu: menu, copy: copy) }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap(hits.element(at: $0.location, scale: scale)) }, isEnabled: selection != nil || onTap != nil)
            .onContinuousHover { phase in
                switch phase {
                case .active(let position): pointer = hits.element(at: position, scale: scale).map { .init(element: $0, position: position) }
                case .ended: pointer = nil
                }
            }
            .overlay(alignment: .topLeading) {
                if let pointer, let text = scene[pointer.element]?.pointerText {
                    PointerText(text: text, position: pointer.position, space: geometry.size)
                }
            }
            .accessibilityRepresentation { SceneAccessibility(scene: scene, hits: hits, scale: scale, selection: selection?.wrappedValue,
                                                              act: selection == nil && onTap == nil ? nil : { tap($0) }) }
        }
        .aspectRatio(CGSize(width: max(scene.size.width, 1), height: max(scene.size.height, 1)), contentMode: .fit)
        .frame(idealWidth: scene.size.width, maxWidth: scene.size.width, idealHeight: scene.size.height, maxHeight: scene.size.height)
        .modifier(SceneKeys(isEnabled: selection != nil, move: move, activate: activate, clear: clear))
        #if os(macOS)
        .onCopyCommand(perform: copyCommand)
        #endif
    }

    #if os(macOS)
    private var copyCommand: (() -> [NSItemProvider])? {
        guard copy != nil, let text = selection?.wrappedValue.flatMap({ scene[$0]?.copyText }) else { return nil }
        return { [NSItemProvider(object: text as NSString)] }
    }
    #endif

    private func tap(_ id: DiagramElementID?) {
        guard let element = id.flatMap({ scene[$0] }) else {
            selection?.wrappedValue = nil
            return
        }
        if element.isSelectable { selection?.wrappedValue = element.id }
        onTap?(element)
    }

    private func move(_ step: Int) {
        let order = scene.elements.filter(\.isSelectable).map(\.id)
        guard let selection, !order.isEmpty else { return }
        guard let current = selection.wrappedValue.flatMap({ order.firstIndex(of: $0) }) else {
            selection.wrappedValue = step > 0 ? order.first : order.last
            return
        }
        if order.indices.contains(current + step) { selection.wrappedValue = order[current + step] }
    }

    private func activate() -> Bool {
        guard let onTap, let element = selection?.wrappedValue.flatMap({ scene[$0] }) else { return false }
        onTap(element)
        return true
    }

    private func clear() -> Bool {
        guard selection?.wrappedValue != nil else { return false }
        selection?.wrappedValue = nil
        return true
    }
}

extension DiagramSceneView where Menu == EmptyView {
    /// - Parameters:
    ///   - selection: The marked element. Without a binding, nothing can be selected.
    ///   - fonts: Where the fonts of the scene come from.
    ///   - style: Decides how the selected element looks, see ``DiagramKit/DiagramStyle/highlight``.
    public init(_ scene: DiagramScene, selection: Binding<DiagramElementID?>? = nil, fonts: SceneFonts = .system, style: DiagramStyle? = nil) {
        var highlight = style?.highlight ?? .init()
        highlight.color = highlight.color ?? style?.accent
        self.init(scene: scene, fonts: fonts, highlight: highlight, selection: selection, onTap: nil, menu: nil)
    }
}

extension SceneHitTester {
    func element(at position: CGPoint, scale: Double) -> DiagramElementID? {
        guard scale > 0 else { return nil }
        return element(at: .init(x: position.x / scale, y: position.y / scale), tolerance: 4 / scale)
    }
}

/// Invisible areas in the shape of the elements, because a context menu belongs to a view.
private struct SceneMenus<Menu: View>: View {
    let scene: DiagramScene
    let hits: SceneHitTester
    let scale: Double
    let menu: ((DiagramElement) -> Menu)?
    let copy: LocalizedStringKey?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(hits.paintOrder, id: \.self) { id in
                if let element = scene[id] {
                    Color.clear
                        .contentShape(ElementArea(hits: hits, element: id, scale: scale))
                        .contextMenu {
                            if let menu {
                                menu(element)
                                Divider()
                            }
                            if let copy, let text = element.copyText {
                                Button(copy, systemImage: "doc.on.doc") { Self.copy(text) }
                            }
                        }
                }
            }
        }
    }
}

extension SceneMenus {
    static func copy(_ text: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

/// The points where the hit test finds the element.
private struct ElementArea: Shape {
    let hits: SceneHitTester
    let element: DiagramElementID
    let scale: Double

    func path(in rect: CGRect) -> Path { Path(hits.area(of: element, tolerance: 4 / max(scale, 0.01))).applying(.init(scaleX: scale, y: scale)) }
}

extension SceneHitTester {
    /// The parts of an element as one area, with lines as wide as the hit test takes them.
    func area(of element: DiagramElementID, tolerance: Double) -> CGPath {
        let area = CGMutablePath()
        for outline in outlines(of: element) {
            let path = CGMutablePath()
            for line in outline.lines { path.addLines(between: line.map { CGPoint(x: $0.x, y: $0.y) }) }
            if outline.isFilled { area.addPath(path) }
            if let reach = outline.reach { area.addPath(path.copy(strokingWithWidth: 2 * (reach + tolerance), lineCap: .round, lineJoin: .round, miterLimit: 4)) }
        }
        return area
    }
}

private struct PointerText: View {
    let text: String
    let position: CGPoint
    let space: CGSize
    @State private var size = CGSize.zero

    var body: some View {
        Text(verbatim: text)
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
            .frame(maxWidth: 260, alignment: .leading)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            // Below and right of the pointer, or on the other side where the diagram ends.
            .offset(x: max(0, min(position.x + 12, space.width - size.width)),
                    y: position.y + 18 + size.height > space.height && position.y > size.height + 8 ? position.y - size.height - 8 : position.y + 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct SceneAccessibility: View {
    let scene: DiagramScene
    let hits: SceneHitTester
    let scale: Double
    let selection: DiagramElementID?
    let act: ((DiagramElementID) -> Void)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(scene.elements.enumerated()), id: \.element.id) { index, element in
                let frame = hits.frame(of: element.id) ?? .init(x: 0, y: 0, width: 1, height: 1)
                Color.clear
                    .frame(width: max(frame.width * scale, 1), height: max(frame.height * scale, 1))
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: element.label))
                    .accessibilityValue(Text(verbatim: [element.value, element.details].compactMap(\.self).joined(separator: ". ")))
                    .accessibilityHint(Text(verbatim: element.hint ?? ""))
                    .accessibilityAddTraits(element.id == selection ? .isSelected : [])
                    .accessibilitySortPriority(Double(scene.elements.count - index))
                    .modifier(Action(perform: act.map { act in { act(element.id) } }))
                    .position(x: frame.center.x * scale, y: frame.center.y * scale)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: [scene.title, scene.summary].filter { !$0.isEmpty }.joined(separator: ". ")))
    }

    private struct Action: ViewModifier {
        let perform: (() -> Void)?

        func body(content: Content) -> some View {
            if let perform { content.accessibilityAddTraits(.isButton).accessibilityAction { perform() } } else { content }
        }
    }
}

private struct SceneKeys: ViewModifier {
    let isEnabled: Bool
    let move: (Int) -> Void
    let activate: () -> Bool
    let clear: () -> Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.focusable().onKeyPress(phases: [.down, .repeat]) { press in
                switch press.key {
                case .rightArrow: move(1); return .handled
                case .leftArrow: move(-1); return .handled
                case .return: return activate() ? .handled : .ignored
                case .escape: return clear() ? .handled : .ignored
                default: return .ignored
                }
            }
        } else {
            content
        }
    }
}
#endif
