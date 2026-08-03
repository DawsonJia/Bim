import AppKit
import BimEngine
import Carbon

enum CharacterLookupShortcut {
    static let keyCode = Int(kVK_ANSI_B)
    static let modifiers: NSEvent.ModifierFlags = [.control, .shift]

    static func matches(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        let relevantModifiers = modifiers.intersection([.command, .control, .option, .shift])
        return keyCode == Self.keyCode && relevantModifiers == Self.modifiers
    }
}

private final class CharacterLookupPanel: NSPanel {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           CharacterLookupShortcut.matches(
            keyCode: Int(event.keyCode),
            modifiers: event.modifierFlags
           ) {
            close()
            return
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

final class CharacterLookupWindowController: NSWindowController, NSTextFieldDelegate {
    private let table: EncodingTable
    private let inputField = NSTextField()
    private let resultsView = NSTextView()

    init(table: EncodingTable) {
        self.table = table

        let panel = CharacterLookupPanel(
            contentRect: .zero,
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        super.init(window: panel)

        panel.title = "查找 bim 编码"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setContentSize(NSSize(width: 480, height: 340))
        panel.isMovableByWindowBackground = true

        configureContent(of: panel)
        updateResults()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func showAndFocus(onReady: @escaping () -> Void) {
        inputField.stringValue = ""
        updateResults()
        // TODO: Center on the invoking text client's screen when it can provide a caret rect.
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            guard
                let self,
                let window = self.window,
                window.makeFirstResponder(self.inputField)
            else {
                return
            }
            onReady()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        updateResults()
    }

    @objc private func closeLookup() {
        window?.close()
    }

    private func configureContent(of panel: NSPanel) {
        let instruction = NSTextField(
            wrappingLabelWithString: "输入或粘贴一个或多个汉字. bim 会使用上次查字时的中文输入法; 首次有多个可选输入法时, 请从系统输入菜单选择一次."
        )
        instruction.textColor = .secondaryLabelColor

        inputField.placeholderString = "输入要查找的汉字"
        inputField.font = .systemFont(ofSize: 20)
        inputField.delegate = self
        inputField.setAccessibilityLabel("要查找的汉字")

        resultsView.isEditable = false
        resultsView.isSelectable = true
        resultsView.drawsBackground = false
        resultsView.textContainerInset = NSSize(width: 10, height: 10)
        resultsView.isHorizontallyResizable = false
        resultsView.isVerticallyResizable = true
        resultsView.autoresizingMask = [.width]
        resultsView.textContainer?.widthTracksTextView = true

        let resultsScrollView = NSScrollView()
        resultsScrollView.borderType = .bezelBorder
        resultsScrollView.drawsBackground = false
        resultsScrollView.hasVerticalScroller = true
        resultsScrollView.documentView = resultsView

        let spaceLegend = NSTextField(labelWithString: "␠ 表示 Space")
        spaceLegend.font = .systemFont(ofSize: 12)
        spaceLegend.textColor = .secondaryLabelColor

        let returnButton = NSButton(
            title: "返回 bim",
            target: self,
            action: #selector(closeLookup)
        )
        returnButton.bezelStyle = .rounded

        let footer = NSStackView(views: [spaceLegend, NSView(), returnButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 10

        let stack = NSStackView(views: [instruction, inputField, resultsScrollView, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView()
        contentView.addSubview(stack)
        panel.contentView = contentView

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
            instruction.widthAnchor.constraint(equalTo: stack.widthAnchor),
            inputField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            resultsScrollView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            resultsScrollView.heightAnchor.constraint(equalToConstant: 150),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func updateResults() {
        let results = table.encodings(for: inputField.stringValue)
        let text = NSMutableAttributedString()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6

        if results.isEmpty {
            text.append(
                NSAttributedString(
                    string: "编码会显示在这里.",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 15),
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ]
                )
            )
        } else {
            for (index, result) in results.enumerated() {
                if index > 0 {
                    text.append(NSAttributedString(string: "\n"))
                }
                text.append(
                    NSAttributedString(
                        string: result.character,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 22, weight: .medium),
                            .foregroundColor: NSColor.labelColor,
                            .paragraphStyle: paragraph,
                        ]
                    )
                )
                text.append(NSAttributedString(string: "    "))
                text.append(
                    NSAttributedString(
                        string: result.code?.replacingOccurrences(of: " ", with: "␠") ?? "未收录",
                        attributes: [
                            .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .semibold),
                            .foregroundColor: result.code == nil
                                ? NSColor.secondaryLabelColor
                                : NSColor.controlAccentColor,
                            .paragraphStyle: paragraph,
                        ]
                    )
                )
            }
        }

        resultsView.textStorage?.setAttributedString(text)
        resultsView.scrollToBeginningOfDocument(nil)
    }
}
