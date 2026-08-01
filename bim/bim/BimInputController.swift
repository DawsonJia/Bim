import AppKit
import BimEngine
import Carbon
import InputMethodKit
import OSLog

private let sharedTable = EncodingTable.load()
private let insertionRange = NSRange(location: NSNotFound, length: NSNotFound)
private let learningCorrectionWindow = 32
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
    private var associationPanel: AssociationHintPanel?
    private var associationGeneration: UInt64 = 0
    private var isSessionActive = false
    private var isObservingPersonalization = false
    private var pendingLearningPrefix = ""
    private var pendingLearningText = ""

    override func activateServer(_ sender: Any!) {
        finalizePendingLearning()
        engine.reset()
        hideAllTransientUI()
        startObservingPersonalization()
        isSessionActive = true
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
            finalizePendingLearning()
            engine.reset()
            hideAllTransientUI()
            return false
        }

        hideAssociationHints()
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(flags))
        if !modifiers.intersection([.command, .control, .option]).isEmpty {
            discardPendingLearning()
            finishComposition(client: client)
            return false
        }
        if keyCode != 51 {
            reconcilePendingLearning(client: client)
        }

        switch keyCode {
        case 51:
            guard let result = engine.deleteBackward() else {
                prepareForHostBackspace(client: client)
                return false
            }
            apply(result, client: client)
            return true
        case 36, 76:
            guard !engine.pendingKeys.isEmpty else {
                finalizePendingLearning()
                return false
            }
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
            finalizePendingLearning()
            engine.reset()
            hideAllTransientUI()
            return
        }
        finishComposition(client: client)
    }

    override func cancelComposition() {
        if let client = self.client() {
            cancelComposition(client: client)
        } else {
            engine.reset()
            hideAllTransientUI()
        }
    }

    override func deactivateServer(_ sender: Any!) {
        isSessionActive = false
        if let client = sender as? IMKTextInput {
            finishComposition(client: client)
        } else {
            finalizePendingLearning()
            engine.reset()
            hideAllTransientUI()
        }
        controllerLogger.info("Input session deactivated")
    }

    override func inputControllerWillClose() {
        isSessionActive = false
        finalizePendingLearning()
        engine.reset()
        hideAllTransientUI()
        if isObservingPersonalization {
            NotificationCenter.default.removeObserver(
                self,
                name: PersonalizationSettings.didChange,
                object: nil
            )
            isObservingPersonalization = false
        }
        super.inputControllerWillClose()
    }

    override func hidePalettes() {
        hideAllTransientUI()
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

    @objc private func personalizationDidChange() {
        discardPendingLearning()
        hideAssociationHints()
    }

    private func apply(_ result: InputResult, client: IMKTextInput) {
        switch result {
        case .committed(let character):
            commitConvertedCharacter(character, client: client)
        case .literal(let literal):
            finalizePendingLearning()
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
        finalizePendingLearning()
        guard !pending.isEmpty else {
            engine.reset()
            hideAllTransientUI()
            return
        }
        commitText(pending, client: client)
    }

    private func cancelComposition(client: IMKTextInput) {
        engine.reset()
        hideAllTransientUI()
        clearMarkedText(client: client)
    }

    private func clearMarkedText(client: IMKTextInput) {
        client.setMarkedText(
            "",
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: insertionRange
        )
    }

    @discardableResult
    private func commitText(_ text: String, client: IMKTextInput) -> UInt64 {
        let markedRange = client.markedRange()
        let replacementRange = markedRange.location == NSNotFound || markedRange.length == NSNotFound
            ? insertionRange
            : markedRange
        engine.reset()
        hideAllTransientUI()
        let commitGeneration = associationGeneration
        client.insertText(text, replacementRange: replacementRange)
        return commitGeneration
    }

    private func showCandidates(_ candidates: [(label: String, key: Character)]) {
        hideAssociationHints()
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

    private func hideAssociationHints() {
        associationGeneration &+= 1
        associationPanel?.hide()
    }

    private func hideAllTransientUI() {
        hideCandidates()
        hideAssociationHints()
    }

    private func startObservingPersonalization() {
        guard !isObservingPersonalization else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(personalizationDidChange),
            name: PersonalizationSettings.didChange,
            object: nil
        )
        isObservingPersonalization = true
    }

    private func commitConvertedCharacter(_ character: String, client: IMKTextInput) {
        let precedingContext = precedingHanContext(client: client)
        recordPendingLearning(character, after: precedingContext)
        let predictionContext = trailingContext((precedingContext ?? "") + character)

        let commitGeneration = commitText(character, client: client)
        scheduleAssociationHints(
            after: predictionContext,
            client: client,
            commitGeneration: commitGeneration
        )
    }

    private func scheduleAssociationHints(
        after context: String,
        client: IMKTextInput,
        commitGeneration: UInt64
    ) {
        guard isSessionActive, associationGeneration == commitGeneration else { return }
        let predictions = PersonalizationStore.shared.predictions(after: context, table: sharedTable)
        guard !predictions.isEmpty else { return }

        let clientIdentifier = client.uniqueClientIdentifierString()
        DispatchQueue.main.async { [weak self] in
            guard
                let self,
                self.isSessionActive,
                self.associationGeneration == commitGeneration,
                self.engine.state == .initial,
                PersonalizationSettings.isEnabled,
                let currentClient = self.client(),
                currentClient.uniqueClientIdentifierString() == clientIdentifier
            else {
                return
            }
            if let currentContext = self.precedingHanContext(client: currentClient),
               currentContext != context {
                return
            }

            if self.associationPanel == nil {
                self.associationPanel = AssociationHintPanel()
            }
            self.associationPanel?.show(predictions, for: currentClient)
        }
    }

    private func recordPendingLearning(_ character: String, after context: String?) {
        guard PersonalizationSettings.isEnabled, let context else {
            discardPendingLearning()
            return
        }

        if !pendingLearningText.isEmpty && context != expectedLearningContext {
            discardPendingLearning()
        }
        if pendingLearningText.isEmpty {
            pendingLearningPrefix = context
        }
        pendingLearningText += character

        let overflow = pendingLearningText.count - learningCorrectionWindow
        guard overflow > 0 else { return }

        let finalized = String(pendingLearningText.prefix(overflow))
        PersonalizationStore.shared.learn(
            finalizedText: finalized,
            after: pendingLearningPrefix
        )
        pendingLearningPrefix = trailingContext(pendingLearningPrefix + finalized)
        pendingLearningText.removeFirst(overflow)

        // TODO: Reconcile corrections older than this bounded window if clients expose reliable edits.
    }

    private func prepareForHostBackspace(client: IMKTextInput) {
        guard !pendingLearningText.isEmpty else { return }
        let selection = client.selectedRange()
        guard
            selection.isAvailableDocumentRange,
            selection.length == 0,
            precedingHanContext(client: client) == expectedLearningContext
        else {
            discardPendingLearning()
            return
        }

        pendingLearningText.removeLast()
        if pendingLearningText.isEmpty {
            pendingLearningPrefix = ""
        }
    }

    private func reconcilePendingLearning(client: IMKTextInput) {
        guard engine.state == .initial, !pendingLearningText.isEmpty else { return }
        let selection = client.selectedRange()
        if selection.isAvailableDocumentRange && selection.length > 0 {
            discardPendingLearning()
            return
        }
        if precedingHanContext(client: client) != expectedLearningContext {
            discardPendingLearning()
        }
    }

    private func finalizePendingLearning() {
        defer { discardPendingLearning() }
        guard PersonalizationSettings.isEnabled, !pendingLearningText.isEmpty else { return }
        PersonalizationStore.shared.learn(
            finalizedText: pendingLearningText,
            after: pendingLearningPrefix
        )
    }

    private func discardPendingLearning() {
        pendingLearningPrefix = ""
        pendingLearningText = ""
    }

    private var expectedLearningContext: String {
        trailingContext(pendingLearningPrefix + pendingLearningText)
    }

    private func trailingContext(_ text: String) -> String {
        String(text.suffix(2))
    }

    private func precedingHanContext(client: IMKTextInput) -> String? {
        let markedRange = client.markedRange()
        let selectedRange = client.selectedRange()
        let insertionLocation: Int
        if markedRange.isAvailableDocumentRange {
            insertionLocation = markedRange.location
        } else if selectedRange.isAvailableDocumentRange {
            insertionLocation = selectedRange.location
        } else {
            return nil
        }

        var location = insertionLocation
        var context = ""
        for _ in 0..<2 where location > 0 {
            let range = NSRange(location: location - 1, length: 1)
            guard let substring = client.attributedSubstring(from: range) else {
                return context.isEmpty ? nil : context
            }
            let character = substring.string
            guard character.utf16.count == 1, sharedTable.encoding[character] != nil else {
                break
            }
            context = character + context
            location -= 1
        }
        return context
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

private extension NSRange {
    var isAvailableDocumentRange: Bool {
        location != NSNotFound && length != NSNotFound
    }
}
