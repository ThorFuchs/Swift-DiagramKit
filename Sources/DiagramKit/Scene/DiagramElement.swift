// SPDX-License-Identifier: Apache-2.0

/// The identity of something in a diagram, made from the keys of the data, such as `mark` with `2026` and `North`.
///
/// It stays the same when the data is sorted differently or another row is added, so an app can
/// keep it and find its own record with ``keys``.
public struct DiagramElementID: Hashable, Sendable, Codable, CustomStringConvertible {
    public var kind: String
    public var keys: [String]

    public init(_ kind: String, _ keys: String...) { self.init(kind, keys: keys) }

    public init(_ kind: String, keys: [String]) {
        self.kind = kind
        self.keys = keys
    }

    /// The ID in an SVG: letters, digits and `_`, with `-` between the parts. Different IDs give different texts.
    public var description: String { ([kind] + keys).map(Self.escaped).joined(separator: "-") }

    private static func escaped(_ text: String) -> String {
        text.utf8.map { byte in
            switch byte {
            case 48...57, 65...90, 97...122: String(UnicodeScalar(byte))
            default: "_" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
            }
        }.joined()
    }
}

/// Something in a diagram that a reader can point at, select or hear about.
public struct DiagramElement: Hashable, Sendable, Codable, Identifiable {
    /// Where the pointer meets the element.
    public enum HitArea: Hashable, Sendable, Codable {
        /// Everything that is drawn for it.
        case drawn
        /// This outline and nothing else, such as the whole column above a small bar.
        case outline(SceneOutline)
        case none
    }

    public var id: DiagramElementID
    /// What it is: `node`, `edge`, `group`, `mark`, `legend`, `feature`, `day` or another word of the engine.
    public var role: String
    public var label: String
    public var value: String?
    /// What appears next to the pointer, from the definition of the diagram. Without it, ``label`` and ``value`` do.
    public var hint: String?
    /// What assistive technologies add, such as the connections of a node, which others see in the drawing.
    /// It is neither shown nor copied.
    public var details: String?
    /// The data behind it, for the app and for `data-` attributes in an SVG.
    public var data: [String: String]
    /// Such as the group of a node.
    public var parent: DiagramElementID?
    /// The ends of a connection, or the marks of a legend entry. They keep their color while this element is selected.
    public var related: [DiagramElementID]
    public var hitArea: HitArea
    public var isSelectable: Bool

    public init(_ id: DiagramElementID, role: String, label: String, value: String? = nil, hint: String? = nil, details: String? = nil,
                data: [String: String] = [:], parent: DiagramElementID? = nil, related: [DiagramElementID] = [],
                hitArea: HitArea = .drawn, isSelectable: Bool = true) {
        self.id = id
        self.role = role
        self.label = label
        self.value = value
        self.hint = hint
        self.details = details
        self.data = data
        self.parent = parent
        self.related = related
        self.hitArea = hitArea
        self.isSelectable = isSelectable
    }

    /// What a view copies: the label and the value, or nil if both are empty.
    public var copyText: String? {
        let words = [label, value ?? ""].filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: ": ")
    }

    /// The text next to the pointer, or nil for nothing.
    public var pointerText: String? {
        if let hint { return hint.isEmpty ? nil : hint }
        let words = [label, value ?? ""].filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: "\n")
    }
}
