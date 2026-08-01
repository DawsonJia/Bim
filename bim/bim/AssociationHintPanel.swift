import AppKit
import BimEngine
import InputMethodKit

private final class NonactivatingHintWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class AssociationHintPanel {
    private static let horizontalPadding: CGFloat = 12
    private static let verticalPadding: CGFloat = 8
    private static let caretGap: CGFloat = 5
    private static let displayDuration: TimeInterval = 3

    private let window: NonactivatingHintWindow
    private let background: NSVisualEffectView
    private let label: NSTextField
    private var generation: UInt64 = 0

    init() {
        window = NonactivatingHintWindow(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        background = NSVisualEffectView(frame: .zero)
        label = NSTextField(labelWithString: "")

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.becomesKeyOnlyIfNeeded = false
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [
            .transient,
            .moveToActiveSpace,
            .fullScreenAuxiliary,
            .ignoresCycle,
        ]

        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8

        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byClipping
        background.addSubview(label)
        window.contentView = background
    }

    func show(_ predictions: [NextCharacterPrediction], for client: IMKTextInput) {
        guard !predictions.isEmpty else {
            hide()
            return
        }

        var caretRect = NSRect.zero
        _ = client.attributes(forCharacterIndex: 0, lineHeightRectangle: &caretRect)
        guard
            caretRect.isUsableCaretRect,
            let screen = NSScreen.screens.first(where: { $0.frame.intersects(caretRect) })
        else {
            hide()
            return
        }

        label.attributedStringValue = Self.label(for: predictions)
        label.setAccessibilityLabel(
            predictions.map { "\($0.character), 编码 \($0.code)" }.joined(separator: ", ")
        )
        let labelSize = label.intrinsicContentSize
        let contentSize = NSSize(
            width: ceil(labelSize.width + Self.horizontalPadding * 2),
            height: ceil(labelSize.height + Self.verticalPadding * 2)
        )
        background.frame = NSRect(origin: .zero, size: contentSize)
        label.frame = NSRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding,
            width: labelSize.width,
            height: labelSize.height
        )

        let visibleFrame = screen.visibleFrame
        let below = caretRect.minY - Self.caretGap - contentSize.height
        let above = caretRect.maxY + Self.caretGap
        let preferredY = below >= visibleFrame.minY ? below : above
        let origin = NSPoint(
            x: min(
                max(caretRect.minX, visibleFrame.minX),
                visibleFrame.maxX - contentSize.width
            ),
            y: min(
                max(preferredY, visibleFrame.minY),
                visibleFrame.maxY - contentSize.height
            )
        )

        // TODO: Verify placement beside vertical text in a real vertical-layout client.
        window.level = NSWindow.Level(rawValue: Int(client.windowLevel()) + 1)
        window.setFrame(NSRect(origin: origin, size: contentSize), display: true)
        window.orderFrontRegardless()

        generation &+= 1
        let visibleGeneration = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.displayDuration) { [weak self] in
            guard let self, self.generation == visibleGeneration else { return }
            self.hide()
        }
    }

    func hide() {
        generation &+= 1
        window.orderOut(nil)
    }

    private static func label(for predictions: [NextCharacterPrediction]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let characterAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ]
        let codeAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor,
        ]
        let separatorAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]

        for (index, prediction) in predictions.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "   ", attributes: separatorAttributes))
            }
            result.append(
                NSAttributedString(string: prediction.character, attributes: characterAttributes)
            )
            result.append(NSAttributedString(string: " ", attributes: separatorAttributes))
            result.append(NSAttributedString(string: prediction.code, attributes: codeAttributes))
        }
        return result
    }
}

private extension NSRect {
    var isUsableCaretRect: Bool {
        !isEmpty
            && origin.x.isFinite
            && origin.y.isFinite
            && size.width.isFinite
            && size.height.isFinite
    }
}
