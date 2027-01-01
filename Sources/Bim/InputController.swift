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
    private static weak var active: InputController?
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
    /// The next refresh, delayed hint or dismissal. A new event supersedes all three.
    private var panelWork: DispatchWorkItem?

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
        guard event.type == .keyDown else {
            commitComposition(client)
            return false
        }
        if event.isShortcut(kVK_ANSI_Period, .control) {
            changePunctuation(in: client)
            return true
        }
        if event.isShortcut(kVK_ANSI_B, [.control, .shift]) {
            changeLookup(in: client)
            return true
        }
        let response = session.press(event.sessionKey)
        update(client, inserting: response.insertion)
        refreshPanelSoon(client)
        return response.isHandled
    }

    override func activateServer(_ sender: Any!) {
        if Self.active !== self {
            Self.active?.hidePanel()
            Self.active = self
        }
        session.usesFullWidthPunctuation = Preferences.shared.usesFullWidthPunctuation
        session.isLatin = Preferences.shared.isLatin
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        if Self.active === self { Self.active = nil }
    }

    override func commitComposition(_ sender: Any!) {
        endComposition(sender, commit: true)
    }

    override func cancelComposition() {
        endComposition(client(), commit: false)
    }

    override func inputControllerWillClose() {
        // The client may already be gone. Never schedule another call into it.
        endComposition(nil, commit: false)
        if Self.active === self { Self.active = nil }
        super.inputControllerWillClose()
    }

    private func endComposition(_ sender: Any?, commit: Bool) {
        shiftPressedAt = nil
        let text = session.finish()
        hidePanel()
        if let client = sender as? any IMKTextInput { update(client, inserting: commit ? text : "") }
        markedText = ""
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
        if let client = client() { changeLookup(in: client) }
    }

    private func changeLookup(in client: any IMKTextInput) {
        update(client, inserting: session.toggleLookup())
        refreshPanelSoon(client)
    }

    @objc private func togglePunctuation() {
        if let client = client() { changePunctuation(in: client) }
    }

    private func changePunctuation(in client: any IMKTextInput) {
        if session.isLookingUp { _ = session.toggleLookup() }
        Preferences.shared.usesFullWidthPunctuation.toggle()
        session.usesFullWidthPunctuation = Preferences.shared.usesFullWidthPunctuation
        refreshPanelSoon(client, notice: session.usesFullWidthPunctuation ? "，。" : ",.")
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
        refreshPanelSoon(client, notice: session.isLatin ? "英" : "中")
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
    private func refreshPanelSoon(_ client: any IMKTextInput, notice: String? = nil) {
        after(0) { controller in
            if let notice {
                controller.show(.notice(notice), in: client)
                controller.after(Self.noticeDuration) { $0.refreshPanel(client) }
            } else {
                controller.refreshPanel(client)
            }
        }
    }

    /// Shows what the current state calls for, whatever happened since this was scheduled.
    private func refreshPanel(_ client: any IMKTextInput) {
        guard let hint = session.hint else { return hidePanel() }
        switch hint {
        case .lookup:
            show(.hint(hint), in: client)
        case .completions where Preferences.shared.showsHints:
            if case .hint(.completions) = Self.panel.content {
                // Someone who is already looking at the keys should not see the old ones.
                show(.hint(hint), in: client)
            } else {
                hidePanel()
                after(Self.hesitation) { $0.show(.hint(hint), in: client) }
            }
        case .next where Preferences.shared.showsHints:
            hidePanel()
            after(Self.hesitation) { controller in
                controller.show(.hint(hint), in: client)
                controller.after(Self.nextCharactersDuration) { $0.hidePanel() }
            }
        default:
            hidePanel()
        }
    }

    private func after(_ delay: TimeInterval, _ action: @escaping (InputController) -> Void) {
        panelWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, Self.active === self else { return }
            panelWork = nil
            action(self)
        }
        panelWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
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
        panelWork?.cancel()
        panelWork = nil
        caret = nil
        if Self.active === self { Self.panel.hide() }
    }
}

private extension NSEvent {
    func isShortcut(_ code: Int, _ modifiers: ModifierFlags) -> Bool {
        Int(keyCode) == code && modifierFlags.intersection([.shift, .control, .option, .command]) == modifiers
    }

    var sessionKey: Session.Key {
        let held = modifierFlags.intersection([.control, .option, .command])
        let isShortcut = !held.isEmpty
        switch Int(keyCode) {
        case kVK_Delete: return isShortcut ? .shortcut(mayEdit: true) : .delete
        case kVK_Escape: return isShortcut ? .shortcut(mayEdit: false) : .escape
        case kVK_Return, kVK_ANSI_KeypadEnter: return isShortcut ? .other : .return
        default: break
        }
        guard
            // Control turns letters into control characters.
            let characters = isShortcut ? charactersIgnoringModifiers : characters,
            characters.count == 1, let character = characters.first,
            let scalar = character.unicodeScalars.first,
            // Control characters, and the private range AppKit uses for arrows and function keys.
            scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value)
        else {
            return .other
        }
        guard isShortcut else { return .character(character) }
        let letter = character.lowercased()
        // Every macOS text field moves the caret with these, and Command-A selects everything.
        if held.contains(.control) && "abefnpv".contains(letter) || held == .command && letter == "a" { return .other }
        return .shortcut(mayEdit: held != .command || !"cs".contains(letter))
    }
}
