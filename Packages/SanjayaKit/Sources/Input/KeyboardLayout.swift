import CoreGraphics

/// USB HID keyboard usages that the code names. The rest only appear in the layout.
public enum Usage {
    public static let capsLock: UInt16 = 0x39
    /// Not on the HID keyboard page. See docs/PROTOCOL.md.
    public static let fn: UInt16 = 0xFF00
    static let modifiers: Set<UInt16> = Set(0xE0...0xE7).union([fn])
    /// Keys that repeat when held: backspace, forward delete and the arrows.
    static let repeating: Set<UInt16> = [0x2A, 0x4C, 0x4F, 0x50, 0x51, 0x52]
}

public struct Key: Hashable, Sendable {
    public enum Action: Hashable, Sendable {
        case type(UInt16)
        case click
        case rightClick
        /// Changes between the letters and the other keys, where there is no room for all of them.
        case flip
    }

    public let action: Action
    public let label: String
    /// What shift gives, drawn above the label.
    public let upper: String?
    public let width: CGFloat

    init(_ usage: UInt16, _ label: String, _ upper: String? = nil, width: CGFloat = 1) {
        self.init(.type(usage), label, upper, width: width)
    }

    init(_ action: Action, _ label: String, _ upper: String? = nil, width: CGFloat = 1) {
        self.action = action
        self.label = label
        self.upper = upper
        self.width = width
    }

    public var usage: UInt16? {
        if case .type(let usage) = action { usage } else { nil }
    }

    public var isModifier: Bool { usage.map(Usage.modifiers.contains) ?? false }
    var repeats: Bool { usage.map(Usage.repeating.contains) ?? false }
}

/// A US Mac keyboard with two mouse buttons under it, fitted to any size. Where that would make the keys too narrow for a
/// thumb it is laid out like a phone's keyboard, with what a Mac needs in a row above it and the rarer keys on a second page.
public struct KeyboardLayout: Sendable {
    public struct Placed: Sendable {
        public let key: Key
        public let frame: CGRect
        /// Where a finger means this key. Larger than the key at the ends of a short row, so there are no dead spots.
        public let touch: CGRect
    }

    static let narrow: CGFloat = 560

    public let size: CGSize
    public let keys: [Placed]
    public let isCompact: Bool

    public init(size: CGSize, isFlipped: Bool = false) {
        let isCompact = size.width > 0 && size.width < Self.narrow
        let rows = !isCompact ? Self.rows : isFlipped ? Self.otherRows : Self.letterRows
        let rowHeights: [CGFloat] = rows.indices.map { $0 == 0 || (!isCompact && $0 == rows.count - 1) ? 0.75 : 1 }
        let unit = size.height / rowHeights.reduce(0, +)
        var placed: [Placed] = []
        var y: CGFloat = 0
        for (row, height) in zip(rows, rowHeights) {
            let total = row.reduce(0) { $0 + $1.width }
            // On a phone every letter is as wide as the others, so a shorter row sits in the middle.
            let across = isCompact ? max(total, Self.compactWidth) : total
            var x = (across - total) / 2 / across * size.width
            for (index, key) in row.enumerated() {
                let width = key.width / across * size.width
                let frame = CGRect(x: x, y: y, width: width, height: height * unit)
                let left = index == 0 ? 0 : frame.minX, right = index == row.count - 1 ? size.width : frame.maxX
                placed.append(Placed(key: key, frame: frame, touch: CGRect(x: left, y: y, width: right - left, height: frame.height)))
                x += width
            }
            y += height * unit
        }
        keys = placed
        self.isCompact = isCompact
        self.size = size
    }

    public func key(at point: CGPoint) -> Key? { keys.first { $0.touch.contains(point) }?.key }

    private static func letters(_ text: String) -> [Key] {
        text.map { Key(0x04 + UInt16($0.asciiValue! - 97), $0.uppercased()) }
    }

    private static let compactWidth: CGFloat = 10
    private static let macRow = [
        Key(0x29, "esc"), Key(0x2B, "⇥"), Key(0xE0, "⌃"), Key(0xE2, "⌥"), Key(0xE3, "⌘", width: 1.25), Key(0x50, "←"), Key(0x52, "↑"),
        Key(0x51, "↓"), Key(0x4F, "→"),
    ]
    private static let digits = [
        Key(0x1E, "1", "!"), Key(0x1F, "2", "@"), Key(0x20, "3", "#"), Key(0x21, "4", "$"), Key(0x22, "5", "%"), Key(0x23, "6", "^"),
        Key(0x24, "7", "&"), Key(0x25, "8", "*"), Key(0x26, "9", "("), Key(0x27, "0", ")"),
    ]
    private static func lastRow(_ flip: String) -> [Key] {
        [
            Key(.flip, flip, width: 1.5), Key(0x36, ",", "<"), Key(0x2C, "", width: 4.5), Key(0x37, ".", ">"),
            Key(0x28, "return", width: 2),
        ]
    }
    private static let letterRows: [[Key]] = [
        macRow, digits, letters("qwertyuiop"), letters("asdfghjkl"),
        [Key(0xE1, "⇧", width: 1.5)] + letters("zxcvbnm") + [Key(0x2A, "⌫", width: 1.5)],
        lastRow("#+="),
    ]
    private static let otherRows: [[Key]] = [
        macRow, digits,
        [
            Key(0x2D, "-", "_"), Key(0x2E, "=", "+"), Key(0x2F, "[", "{"), Key(0x30, "]", "}"), Key(0x31, "\\", "|"), Key(0x33, ";", ":"),
            Key(0x34, "'", "\""), Key(0x38, "/", "?"), Key(0x35, "`", "~"), Key(0x4C, "⌦"),
        ],
        (1...10).map { Key(0x39 + UInt16($0), "F\($0)") },
        [
            Key(0xE1, "⇧", width: 1.5), Key(Usage.capsLock, "⇪"), Key(0x44, "F11"), Key(0x45, "F12"), Key(0x4A, "↖"), Key(0x4D, "↘"),
            Key(0x4B, "⇞"), Key(0x4E, "⇟"), Key(0x2A, "⌫", width: 1.5),
        ],
        lastRow("ABC"),
    ]

    private static let rows: [[Key]] = [
        [Key(0x29, "esc", width: 1.5)] + (1...12).map { Key(0x39 + UInt16($0), "F\($0)") } + [Key(0x4C, "⌦", width: 1.5)],
        [
            Key(0x35, "`", "~"), Key(0x1E, "1", "!"), Key(0x1F, "2", "@"), Key(0x20, "3", "#"), Key(0x21, "4", "$"),
            Key(0x22, "5", "%"), Key(0x23, "6", "^"), Key(0x24, "7", "&"), Key(0x25, "8", "*"), Key(0x26, "9", "("),
            Key(0x27, "0", ")"), Key(0x2D, "-", "_"), Key(0x2E, "=", "+"), Key(0x2A, "⌫", width: 1.5),
        ],
        [Key(0x2B, "⇥", width: 1.5)] + letters("qwertyuiop")
            + [Key(0x2F, "[", "{"), Key(0x30, "]", "}"), Key(0x31, "\\", "|")],
        [Key(Usage.capsLock, "⇪", width: 1.75)] + letters("asdfghjkl")
            + [Key(0x33, ";", ":"), Key(0x34, "'", "\""), Key(0x28, "return", width: 1.75)],
        [Key(0xE1, "⇧", width: 2.25)] + letters("zxcvbnm")
            + [Key(0x36, ",", "<"), Key(0x37, ".", ">"), Key(0x38, "/", "?"), Key(0xE5, "⇧", width: 2.25)],
        [
            Key(Usage.fn, "fn"), Key(0xE0, "⌃"), Key(0xE2, "⌥"), Key(0xE3, "⌘", width: 1.25), Key(0x2C, "", width: 5),
            Key(0xE7, "⌘", width: 1.25), Key(0xE6, "⌥"), Key(0x50, "←"), Key(0x52, "↑"), Key(0x51, "↓"), Key(0x4F, "→"),
        ],
        [Key(.click, "click", width: 3), Key(.rightClick, "right click", width: 2)],
    ]
}
