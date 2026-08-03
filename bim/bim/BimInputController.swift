import AppKit
import BimEngine
import InputMethodKit
import OSLog

private let insertionRange = NSRange(location: NSNotFound, length: NSNotFound)
private let learningCorrectionWindow = 32
private let associationHintDuration: TimeInterval = 3
private let controllerLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Lifecycle")

@objc(BimInputController)
final class BimInputController: IMKInputController {
    private var engine = InputEngine(table: AppDelegate.encodingTable)
    private var hintPanel: InputHintPanel?
    private var hintGeneration: UInt64 = 0
    private var isSessionActive = false
    private var isLookupClient = false
    private var isObservingPersonalization = false
    private var pendingLearningPrefix = ""
    private var pendingLearningText = ""

    override func recognizedEvents(_ sender: Any!) -> Int {
        let events: NSEvent.EventTypeMask = [.keyDown, .flagsChanged]
        return Int(events.rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        switch event.type {
        case .keyDown:
            return handleKeyDown(
                event.characters,
                keyCode: Int(event.keyCode),
                modifiers: event.modifierFlags,
                client: sender
            )
        case .flagsChanged:
            return false
        default:
            return false
        }
    }

    override func activateServer(_ sender: Any!) {
        finalizePendingLearning()
        isLookupClient = (NSApp.delegate as? AppDelegate)?.isCharacterLookupActive == true
        engine.reset()
        hideHints()
        startObservingPersonalization()
        isSessionActive = true
        controllerLogger.info("Input session activated")
    }

    private func handleKeyDown(
        _ string: String?,
        keyCode: Int,
        modifiers: NSEvent.ModifierFlags,
        client sender: Any?
    ) -> Bool {
        guard let client = sender as? IMKTextInput else {
            controllerLogger.error("Input session has no text client")
            finalizePendingLearning()
            engine.reset()
            hideHints()
            return false
        }

        if CharacterLookupShortcut.matches(keyCode: keyCode, modifiers: modifiers) {
            openCharacterLookup(client: client)
            return true
        }

        hideHints()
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
            hideHints()
            return
        }
        finishComposition(client: client)
    }

    override func cancelComposition() {
        if let client = self.client() {
            cancelComposition(client: client)
        } else {
            engine.reset()
            hideHints()
        }
    }

    override func deactivateServer(_ sender: Any!) {
        isSessionActive = false
        if let client = sender as? IMKTextInput {
            finishComposition(client: client)
        } else {
            finalizePendingLearning()
            engine.reset()
            hideHints()
        }
        controllerLogger.info("Input session deactivated")
    }

    override func inputControllerWillClose() {
        isSessionActive = false
        finalizePendingLearning()
        engine.reset()
        hideHints()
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
        hideHints()
        super.hidePalettes()
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        let lookupItem = NSMenuItem(
            title: "查找 bim 编码...",
            action: #selector(showCharacterLookup),
            keyEquivalent: ""
        )
        lookupItem.target = self
        menu.addItem(lookupItem)
        menu.addItem(.separator())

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

    @objc private func showBimSettings() {
        (NSApp.delegate as? AppDelegate)?.showSettings()
    }

    @objc private func showCharacterLookup() {
        if let client = self.client() {
            openCharacterLookup(client: client)
        } else {
            finalizePendingLearning()
            engine.reset()
            hideHints()
            (NSApp.delegate as? AppDelegate)?.showCharacterLookup()
        }
    }

    @objc private func personalizationDidChange() {
        discardPendingLearning()
        hideHints()
    }

    private func apply(_ result: InputResult, client: IMKTextInput) {
        switch result {
        case .committed(let character):
            commitConvertedCharacter(character, client: client)
        case .literal(let literal):
            finalizePendingLearning()
            commitText(literal, client: client)
        case .candidates2(let candidates):
            let context = precedingHanContext(client: client) ?? ""
            updateComposition(client: client)
            showCandidates(
                candidates.map { (character: $0.char, key: $0.secondKey) },
                after: context,
                client: client
            )
        case .candidates3(let candidates):
            let context = precedingHanContext(client: client) ?? ""
            updateComposition(client: client)
            showCandidates(
                candidates.map { (character: $0.char, key: $0.thirdKey) },
                after: context,
                client: client
            )
        case .cleared:
            hideHints()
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
            hideHints()
            return
        }
        commitText(pending, client: client)
    }

    private func cancelComposition(client: IMKTextInput) {
        engine.reset()
        hideHints()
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
        hideHints()
        let commitGeneration = hintGeneration
        client.insertText(text, replacementRange: replacementRange)
        return commitGeneration
    }

    private func showCandidates(
        _ candidates: [(character: String, key: Character)],
        after context: String,
        client: IMKTextInput
    ) {
        guard !candidates.isEmpty else {
            hideHints()
            return
        }

        let keys = Dictionary(uniqueKeysWithValues: candidates.map {
            ($0.character, $0.key)
        })
        let ranked = PersonalizationStore.shared.predictions(
            after: context,
            table: AppDelegate.encodingTable,
            restrictedTo: Set(keys.keys)
        )
        let hints = ranked.compactMap { prediction in
            keys[prediction.character].map {
                InputHint(character: prediction.character, code: String($0))
            }
        }
        showHints(hints, for: client)
    }

    private func showHints(
        _ hints: [InputHint],
        for client: IMKTextInput,
        hideAfter delay: TimeInterval? = nil
    ) {
        if hintPanel == nil {
            hintPanel = InputHintPanel()
        }
        hintPanel?.show(hints, for: client, hideAfter: delay)
    }

    private func hideHints() {
        hintGeneration &+= 1
        hintPanel?.hide()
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
            commitGeneration: commitGeneration
        )
    }

    private func scheduleAssociationHints(
        after context: String,
        commitGeneration: UInt64
    ) {
        guard
            isSessionActive,
            !isLookupClient,
            hintGeneration == commitGeneration
        else {
            return
        }
        let predictions = PersonalizationStore.shared.predictions(
            after: context,
            table: AppDelegate.encodingTable
        )
        guard !predictions.isEmpty else { return }

        DispatchQueue.main.async { [weak self] in
            guard
                let self,
                self.isSessionActive,
                !self.isLookupClient,
                self.hintGeneration == commitGeneration,
                self.engine.state == .initial,
                PersonalizationSettings.isEnabled,
                let currentClient = self.client()
            else {
                return
            }

            self.showHints(
                predictions.map { InputHint(character: $0.character, code: $0.code) },
                for: currentClient,
                hideAfter: associationHintDuration
            )
        }
    }

    private func recordPendingLearning(_ character: String, after context: String?) {
        guard
            !isLookupClient,
            PersonalizationSettings.isEnabled,
            let context
        else {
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
        guard
            !isLookupClient,
            PersonalizationSettings.isEnabled,
            !pendingLearningText.isEmpty
        else {
            return
        }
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
        String(text.suffix(PersonalLanguageModel.maximumContextLength))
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
        for _ in 0..<PersonalLanguageModel.maximumContextLength where location > 0 {
            let range = NSRange(location: location - 1, length: 1)
            guard let substring = client.attributedSubstring(from: range) else {
                return context.isEmpty ? nil : context
            }
            let character = substring.string
            guard character.utf16.count == 1,
                  AppDelegate.encodingTable.encoding[character] != nil else {
                break
            }
            context = character + context
            location -= 1
        }
        return context
    }

    private func openCharacterLookup(client: IMKTextInput) {
        reconcilePendingLearning(client: client)
        finalizePendingLearning()
        cancelComposition(client: client)
        (NSApp.delegate as? AppDelegate)?.showCharacterLookup()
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
