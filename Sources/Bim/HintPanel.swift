import AppKit
import BimEngine

/// The one floating panel. It never takes focus and never reacts to the mouse.
final class HintPanel {
    enum Content: Equatable {
        case hint(Session.Hint)
        case notice(String)
    }

    private static let gap: CGFloat = 4
    /// Nil while the panel is hidden.
    private(set) var content: Content?
    private let view = HintView()
    private let window: NSPanel

    init() {
        window = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        // The default fades out, which leaves old hints next to new text.
        window.animationBehavior = .none
        // Above Spotlight, full screen apps and everything else that has a text field.
        window.level = NSWindow.Level(Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.masksToBounds = true
        view.autoresizingMask = [.width, .height]
        background.addSubview(view)
        window.contentView = background
    }

    func show(_ content: Content, below caret: NSRect) {
        self.content = content
        view.content = content
        // Some apps cannot tell where their caret is. The mouse is usually close.
        let caret = caret.height > 0 ? caret : NSRect(origin: NSEvent.mouseLocation, size: .zero)
        let screen = NSScreen.screens.first { $0.frame.contains(caret.origin) } ?? NSScreen.main
        window.setFrame(
            Self.frame(for: view.fittingSize, below: caret, in: screen?.visibleFrame ?? .infinite),
            display: true
        )
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        content = nil
        if window.isVisible { window.orderOut(nil) }
    }

    /// Below the caret, or above it when there is no room, and always inside the screen.
    static func frame(for size: NSSize, below caret: NSRect, in screen: NSRect) -> NSRect {
        var origin = NSPoint(x: caret.minX, y: caret.minY - gap - size.height)
        if origin.y < screen.minY { origin.y = caret.maxY + gap }
        origin.x = max(min(origin.x, screen.maxX - size.width), screen.minX)
        origin.y = max(min(origin.y, screen.maxY - size.height), screen.minY)
        return NSRect(origin: origin, size: size)
    }
}

final class HintView: NSView {
    private struct Piece {
        let text: NSAttributedString
        let origin: NSPoint
    }

    var content: HintPanel.Content = .notice("") {
        didSet { if content != oldValue { layOut() } }
    }

    private static let keyboard = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    private static let margin = NSSize(width: 10, height: 6)
    private static let maximumWidth: CGFloat = 640

    private var pieces: [Piece] = []
    private var size = NSSize.zero

    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { size }

    override func draw(_ dirtyRect: NSRect) {
        for piece in pieces { piece.text.draw(at: piece.origin) }
    }

    private func layOut() {
        pieces = []
        switch content {
        case .hint(.completions(let completions)): layOutKeyboard(completions)
        case .hint(.next(let entries)): layOutInLines(entries.map(Self.label))
        case .hint(.lookup(let query, let entries)):
            let visible = query.count > 24 ? "..." + String(query.suffix(24)) : query
            let text = query.isEmpty ? "输入全拼" : visible
            let heading = Self.styled("查编码   \(text)     Esc 退出", .labelColor, 15)
            layOutInLines(entries.map(Self.label), heading: heading)
        case .notice(let text): layOutInLines([Self.styled(text, .labelColor, 17)])
        }
        setAccessibilityLabel(pieces.map(\.text.string).joined(separator: ", "))
        needsDisplay = true
    }

    private static func label(for entry: EncodingTable.Entry) -> NSAttributedString {
        let label = NSMutableAttributedString(attributedString: styled("\(entry.character) ", .labelColor, 17))
        // A space inside a code would be invisible.
        let code = entry.code.replacingOccurrences(of: " ", with: "␣")
        label.append(NSAttributedString(string: code, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.controlAccentColor,
        ]))
        return label
    }

    /// Left to right in even columns, wrapping when a line is full.
    private func layOutInLines(_ items: [NSAttributedString], heading: NSAttributedString? = nil) {
        var top = Self.margin.height
        var width: CGFloat = 0
        if let heading {
            pieces.append(Piece(text: heading, origin: NSPoint(x: Self.margin.width, y: top)))
            width = ceil(heading.size().width)
            top += ceil(heading.size().height) + (items.isEmpty ? 0 : 6)
        }
        let sizes = items.map { $0.size() }
        let cell = NSSize(
            width: ceil(sizes.map(\.width).max() ?? 0) + 14, height: ceil(sizes.map(\.height).max() ?? 0) + 4)
        let columns = max(1, min(items.count, Int((Self.maximumWidth - 2 * Self.margin.width) / cell.width)))
        for (index, item) in items.enumerated() {
            pieces.append(Piece(text: item, origin: NSPoint(
                x: Self.margin.width + CGFloat(index % columns) * cell.width,
                y: top + CGFloat(index / columns) * cell.height
            )))
        }
        let lines = (items.count + columns - 1) / columns
        size = NSSize(
            width: max(width, CGFloat(columns) * cell.width - 14) + Self.margin.width * 2,
            height: top + max(0, CGFloat(lines) * cell.height - 4) + Self.margin.height)
    }

    /// Every character is where the finger goes, so the panel teaches the movement.
    private func layOutKeyboard(_ completions: [Character: Character]) {
        let cell = NSSize(width: 42, height: 24)
        for (row, keys) in Self.keyboard.enumerated() {
            for (column, key) in keys.enumerated() {
                let text = NSMutableAttributedString(
                    attributedString: Self.styled("\(key) ", .controlAccentColor, 12))
                text.append(Self.styled(completions[key].map(String.init) ?? "", .labelColor, 15))
                pieces.append(Piece(text: text, origin: NSPoint(
                    x: Self.margin.width + (CGFloat(column) + CGFloat(row) * 0.4) * cell.width,
                    y: Self.margin.height + CGFloat(row) * cell.height + (cell.height - text.size().height) / 2
                )))
            }
        }
        size = NSSize(
            width: 10 * cell.width + Self.margin.width * 2, height: 3 * cell.height + Self.margin.height * 2)
    }

    private static func styled(_ text: String, _ color: NSColor, _ fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: color])
    }
}
