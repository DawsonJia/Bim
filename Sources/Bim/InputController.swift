import AppKit
import BimEngine
import Carbon
import InputMethodKit

/// Connects one text field to a `Session`.
///
/// The app waits for bim on every key, and bim waits for the app on every call to the client. So a
/// key only makes the calls that change the text, and bim never reads the document.
@objc(BimInputController)
final class InputController: IMKInputController {
    static let panel = HintPanel()
    /// Whoever types without a pause knows the code and never sees a hint.
    static var hesitation: TimeInterval = 0.4
    private static let nextCharactersDuration: TimeInterval = 3
    private static let noticeDuration: TimeInterval = 0.8
    private static let tapDuration: TimeInterval = 0.4
    private static let wherever = NSRange(location: NSNotFound, length: NSNotFound)

    private var session = Session(table: Preferences.shared.table, nextCharacters: Preferences.shared.nextCharacters)
    /// What the client currently shows as uncommitted text.
    private var markedText = ""
    /// Where the current code starts on screen.
    private var caret: NSRect?
    private var shiftPressedAt: TimeInterval?
    /// Shown instead of a hint for a moment, or until the next key.
    private var notice: String?
    private var panelTimer: Timer?
    private var isPanelRefreshScheduled = false

    // MARK: Events

    override func recognizedEvents(_ sender: Any!) -> Int {
        // Asking for more than key presses turns off InputMethodKit's own handling of clicks.
        let events: NSEvent.EventTypeMask = [
            .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
        return Int(events.rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, let client = sender as? any IMKTextInput else { return false }
        if event.type == .flagsChanged {
            if isShiftTap(event) { toggleLatin(client) }
            return false
        }

        shiftPressedAt = nil
        notice = nil
        guard event.type == .keyDown else {
            update(client, inserting: session.finish())
            return false
        }
        if event.isShortcut(kVK_ANSI_Period, .control) {
            togglePunctuation()
            return true
        }
        if event.isShortcut(kVK_ANSI_B, [.control, .shift]) {
            update(client, inserting: session.toggleLookup())
            return true
        }
        let response = session.press(event.sessionKey)
        update(client, inserting: response.insertion)
        return response.isHandled
    }

    override func activateServer(_ sender: Any!) {
        session.usesFullWidthPunctuation = Preferences.shared.usesFullWidthPunctuation
        session.isLatin = Preferences.shared.isLatin
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
    }

    override func commitComposition(_ sender: Any!) {
        shiftPressedAt = nil
        notice = nil
        let text = session.finish()
        if let client = sender as? any IMKTextInput { update(client, inserting: text) }
        hidePanel()
    }

    override func hidePalettes() {
        hidePanel()
    }

    // MARK: Menu

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        menu.addItem(withTitle: "查编码 (Control-Shift-B)", action: #selector(toggleLookup), keyEquivalent: "")
        menu.addItem(withTitle: "中文标点 (Control-句号)", action: #selector(togglePunctuation), keyEquivalent: "")
            .state = Preferences.shared.usesFullWidthPunctuation ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "bim 设置...", action: #selector(showPreferences), keyEquivalent: "")
        for item in menu.items { item.target = self }
        return menu
    }

    @objc private func toggleLookup() {
        if let client = client() { update(client, inserting: session.toggleLookup()) }
    }

    @objc private func togglePunctuation() {
        Preferences.shared.usesFullWidthPunctuation.toggle()
        session.usesFullWidthPunctuation = Preferences.shared.usesFullWidthPunctuation
        if let client = client() {
            showNotice(session.usesFullWidthPunctuation ? "，。" : ",.", in: client)
        }
    }

    override func showPreferences(_ sender: Any!) {
        SettingsWindow.show()
    }

    // MARK: Chinese and English

    /// Shift pressed and released quickly with nothing in between.
    private func isShiftTap(_ event: NSEvent) -> Bool {
        let isShift = [kVK_Shift, kVK_RightShift].contains(Int(event.keyCode))
        let held = event.modifierFlags.intersection([.shift, .control, .option, .command])
        defer { shiftPressedAt = isShift && held == .shift ? event.timestamp : nil }
        guard isShift, held.isEmpty, let shiftPressedAt else { return false }
        return event.timestamp - shiftPressedAt < Self.tapDuration
    }

    private func toggleLatin(_ client: any IMKTextInput) {
        update(client, inserting: session.toggleLatin())
        Preferences.shared.isLatin = session.isLatin
        showNotice(session.isLatin ? "英" : "中", in: client)
    }

    // MARK: Client

    private func update(_ client: any IMKTextInput, inserting insertion: String) {
        if !insertion.isEmpty {
            // This also replaces the marked text.
            client.insertText(insertion, replacementRange: Self.wherever)
            markedText = ""
            caret = nil
        }
        let text = session.pending
        if text != markedText {
            client.setMarkedText(
                pendingStyle(text),
                selectionRange: NSRange(location: text.utf16.count, length: 0),
                replacementRange: Self.wherever
            )
            markedText = text
        }
        refreshPanelSoon(client)
    }

    /// InputMethodKit marks a plain string as selected, and some apps then draw it as a selection.
    private func pendingStyle(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: NSColor.controlAccentColor,
            .markedClauseSegment: 0,
        ])
    }

    // MARK: Panel

    /// The panel follows once the app has its answer.
    private func refreshPanelSoon(_ client: any IMKTextInput) {
        guard !isPanelRefreshScheduled else { return }
        isPanelRefreshScheduled = true
        DispatchQueue.main.async { [self] in
            isPanelRefreshScheduled = false
            refreshPanel(client)
        }
    }

    /// Shows what the current state calls for, whatever happened since this was scheduled.
    private func refreshPanel(_ client: any IMKTextInput) {
        panelTimer?.invalidate()
        if let notice {
            show(.notice(notice), in: client)
            after(Self.noticeDuration) { controller in
                controller.notice = nil
                controller.refreshPanel(client)
            }
            return
        }
        switch session.hint {
        case .lookup(let entries):
            show(entries.isEmpty ? .notice("查编码: 输入全拼, Esc 退出") : .entries(entries), in: client)
        case .completions(let completions) where Preferences.shared.showsHints:
            if case .completions = Self.panel.content {
                // Someone who is already looking at the keys should not see the old ones.
                show(.completions(completions), in: client)
            } else {
                hidePanel()
                after(Self.hesitation) { $0.show(.completions(completions), in: client) }
            }
        case .next(let entries) where Preferences.shared.showsHints:
            hidePanel()
            after(Self.hesitation) { controller in
                controller.show(.entries(entries), in: client)
                controller.after(Self.nextCharactersDuration) { $0.hidePanel() }
            }
        default:
            hidePanel()
        }
    }

    private func showNotice(_ text: String, in client: any IMKTextInput) {
        notice = text
        refreshPanelSoon(client)
    }

    private func after(_ delay: TimeInterval, _ action: @escaping (InputController) -> Void) {
        panelTimer = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }

    private func show(_ content: HintPanel.Content, in client: any IMKTextInput) {
        if caret == nil {
            var rectangle = NSRect.zero
            client.attributes(forCharacterIndex: 0, lineHeightRectangle: &rectangle)
            caret = rectangle
        }
        Self.panel.show(content, below: caret!)
    }

    private func hidePanel() {
        panelTimer?.invalidate()
        caret = nil
        Self.panel.hide()
    }
}

private extension NSEvent {
    func isShortcut(_ code: Int, _ modifiers: ModifierFlags) -> Bool {
        Int(keyCode) == code && modifierFlags.intersection([.shift, .control, .option, .command]) == modifiers
    }

    var sessionKey: Session.Key {
        guard modifierFlags.isDisjoint(with: [.control, .option, .command]) else { return .other }
        switch Int(keyCode) {
        case kVK_Delete: return .delete
        case kVK_Escape: return .escape
        case kVK_Return, kVK_ANSI_KeypadEnter: return .return
        default: break
        }
        guard
            let characters, characters.count == 1, let character = characters.first,
            let scalar = character.unicodeScalars.first,
            // Control characters, and the private range AppKit uses for arrows and function keys.
            scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value)
        else {
            return .other
        }
        return .character(character)
    }
}
