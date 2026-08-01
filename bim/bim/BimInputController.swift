import AppKit
import BimEngine
import Carbon
import InputMethodKit
import OSLog

private let sharedTable = EncodingTable.load()
private let insertionRange = NSRange(location: NSNotFound, length: NSNotFound)
private let controllerLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Lifecycle")
private let macKeyCodes: [Character: Int] = [
    "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
    "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
    "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
    "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
    "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
    "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
    "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
]

@objc(BimInputController)
final class BimInputController: IMKInputController {
    private var engine = InputEngine(table: sharedTable)
    private var candidatePanel: IMKCandidates?
    private var candidateKeys: [String: Character] = [:]

    override func activateServer(_ sender: Any!) {
        engine.reset()
        hideCandidates()
        controllerLogger.info("Input session activated")
    }

    override func inputText(
        _ string: String!,
        key keyCode: Int,
        modifiers flags: Int,
        client sender: Any!
    ) -> Bool {
        guard let client = sender as? IMKTextInput else {
            controllerLogger.error("Input session has no text client")
            engine.reset()
            hideCandidates()
            return false
        }

        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(flags))
        if !modifiers.intersection([.command, .control, .option]).isEmpty {
            finishComposition(client: client)
            return false
        }

        switch keyCode {
        case 51:
            guard let result = engine.deleteBackward() else { return false }
            apply(result, client: client)
            return true
        case 36, 76:
            guard !engine.pendingKeys.isEmpty else { return false }
            finishComposition(client: client)
            return true
        case 53:
            guard !engine.pendingKeys.isEmpty else { return false }
            cancelComposition(client: client)
            return true
        default:
            break
        }

        guard
            let literalInput = string,
            literalInput.count == 1,
            let key = literalInput.lowercased().first,
            key.isBimInputKey
        else {
            finishComposition(client: client)
            return false
        }

        apply(engine.process(key: key), client: client)
        return true
    }

    override func commitComposition(_ sender: Any!) {
        guard let client = sender as? IMKTextInput else {
            engine.reset()
            hideCandidates()
            return
        }
        finishComposition(client: client)
    }

    override func cancelComposition() {
        if let client = self.client() {
            cancelComposition(client: client)
        } else {
            engine.reset()
            hideCandidates()
        }
    }

    override func deactivateServer(_ sender: Any!) {
        if let client = sender as? IMKTextInput {
            finishComposition(client: client)
        } else {
            engine.reset()
            hideCandidates()
        }
        controllerLogger.info("Input session deactivated")
    }

    override func inputControllerWillClose() {
        engine.reset()
        hideCandidates()
        super.inputControllerWillClose()
    }

    override func hidePalettes() {
        hideCandidates()
        super.hidePalettes()
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        let settingsItem = NSMenuItem(
            title: "bim 设置...",
            action: #selector(showBimSettings),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)
        return menu
    }

    override func showPreferences(_ sender: Any!) {
        showBimSettings()
    }

    override func candidateSelected(_ candidateString: NSAttributedString!) {
        guard
            let candidateString,
            let key = candidateKeys[candidateString.string],
            let client = self.client()
        else {
            return
        }

        apply(engine.process(key: key), client: client)
    }

    @objc private func showBimSettings() {
        (NSApp.delegate as? AppDelegate)?.showSettings()
    }

    private func apply(_ result: InputResult, client: IMKTextInput) {
        switch result {
        case .committed(let character):
            commitText(character, client: client)
        case .literal(let literal):
            commitText(literal, client: client)
        case .candidates2(let candidates):
            updateComposition(client: client)
            showCandidates(candidates.map { ("-> \($0.char)", $0.secondKey) })
        case .candidates3(let candidates):
            updateComposition(client: client)
            showCandidates(candidates.map { ("-> \($0.char)", $0.thirdKey) })
        case .cleared:
            hideCandidates()
            clearMarkedText(client: client)
        }
    }

    private func updateComposition(client: IMKTextInput) {
        let pending = engine.pendingKeys
        client.setMarkedText(
            pending,
            selectionRange: NSRange(location: pending.utf16.count, length: 0),
            replacementRange: insertionRange
        )
    }

    private func finishComposition(client: IMKTextInput) {
        let pending = engine.pendingKeys
        guard !pending.isEmpty else {
            engine.reset()
            hideCandidates()
            return
        }
        commitText(pending, client: client)
    }

    private func cancelComposition(client: IMKTextInput) {
        engine.reset()
        hideCandidates()
        clearMarkedText(client: client)
    }

    private func clearMarkedText(client: IMKTextInput) {
        client.setMarkedText(
            "",
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: insertionRange
        )
    }

    private func commitText(_ text: String, client: IMKTextInput) {
        let markedRange = client.markedRange()
        let replacementRange = markedRange.location == NSNotFound || markedRange.length == NSNotFound
            ? insertionRange
            : markedRange
        engine.reset()
        hideCandidates()
        client.insertText(text, replacementRange: replacementRange)
    }

    private func showCandidates(_ candidates: [(label: String, key: Character)]) {
        guard !candidates.isEmpty else {
            hideCandidates()
            return
        }

        candidateKeys = Dictionary(uniqueKeysWithValues: candidates)
        let selectionKeys = candidates.compactMap { candidate in
            macKeyCodes[candidate.key].map { NSNumber(value: $0) }
        }
        precondition(selectionKeys.count == candidates.count, "Candidate key must be an ASCII letter")

        if candidatePanel == nil {
            let panel = IMKCandidates(
                server: server(),
                panelType: IMKCandidatePanelType(kIMKScrollingGridCandidatePanel)
            )
            panel?.setAttributes([IMKCandidatesSendServerKeyEventFirst: true])
            panel?.setDismissesAutomatically(false)
            candidatePanel = panel
        }

        candidatePanel?.setCandidateData(candidates.map(\.label))
        candidatePanel?.setSelectionKeys(selectionKeys)
        candidatePanel?.show(IMKCandidatesLocationHint(kIMKLocateCandidatesBelowHint))
    }

    private func hideCandidates() {
        candidatePanel?.hide()
        candidateKeys.removeAll(keepingCapacity: true)
    }
}

private extension Character {
    var isBimInputKey: Bool {
        guard unicodeScalars.count == 1, let value = unicodeScalars.first?.value else {
            return false
        }
        return (UnicodeScalar("a").value...UnicodeScalar("z").value).contains(value)
            || BIM_CONTROLS.contains(self)
    }
}
