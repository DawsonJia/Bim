import AppKit
import Carbon
import Foundation
import Testing
@testable import bim

@Suite(.serialized) struct InputControllerTests {
    private let client = FakeClient()
    private let controller: InputController

    init() {
        Preferences.shared = Self.preferences()
        InputController.panel.hide()
        InputController.hesitation = 0.05
        controller = InputController(server: nil, delegate: nil, client: nil)
        controller.activateServer(client)
    }

    static func preferences(defaults: UserDefaults = UserDefaults(suiteName: "bim-tests-\(UUID())")!) -> Preferences {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Preferences(resources: root.appending(path: "Resources"), defaults: defaults)
    }

    // MARK: Typing

    @Test func theLastLetterInsertsTheCharacter() {
        type("n")
        #expect(client.marked == "n")
        #expect(client.document == "")
        type("i")
        #expect(client.marked == "")
        #expect(client.document == "你")
    }

    @Test func unhandledKeysReachTheAppAfterTheText() {
        type("nihc, OK h1")
        #expect(client.document == "你好, OK h1")
    }

    @Test func returnKeepsAnIncompleteCodeAndOtherwiseBelongsToTheApp() {
        type("nih")
        #expect(press("\r", code: kVK_Return))
        #expect(client.document == "你h")
        #expect(press("\r", code: kVK_Return) == false)
    }

    @Test func arrowsAndShortcutsBelongToTheApp() {
        type("h")
        #expect(press("\u{F702}", code: kVK_LeftArrow) == false)
        type("h")
        #expect(press("v", code: kVK_ANSI_V, flags: .command) == false)
        #expect(client.document == "hh")
    }

    @Test func onlyKeysThatMoveTheCaretForgetAnOpenQuotation() {
        Preferences.shared.usesFullWidthPunctuation = true
        controller.activateServer(client)
        for (code, flags, closes) in [
            (kVK_ANSI_S, .maskCommand, true), (kVK_ANSI_V, .maskCommand, true), (kVK_Delete, .maskAlternate, true),
            (kVK_ANSI_K, .maskControl, true), (kVK_ANSI_D, .maskControl, true),
            (kVK_LeftArrow, [], false), (kVK_LeftArrow, .maskCommand, false), (kVK_Return, .maskCommand, false),
            (kVK_ANSI_A, .maskControl, false), (kVK_ANSI_B, .maskControl, false), (kVK_ANSI_E, .maskControl, false),
            (kVK_ANSI_F, .maskControl, false), (kVK_ANSI_N, .maskControl, false), (kVK_ANSI_P, .maskControl, false),
            (kVK_ANSI_A, [.maskControl, .maskShift], false), (kVK_ANSI_A, .maskCommand, false),
        ] as [(Int, CGEventFlags, Bool)] {
            controller.commitComposition(client)
            type("\"ta")
            #expect(controller.handle(systemKeyDown(code, flags), client: client) == false)
            type("\"")
            #expect(client.document.last == (closes ? "”" : "“"), "\(code) \(flags)")
        }
    }

    @Test func savingAndCopyingLetBackspaceReopenAQuotation() {
        Preferences.shared.usesFullWidthPunctuation = true
        controller.activateServer(client)
        for code in [kVK_ANSI_S, kVK_ANSI_C] {
            controller.commitComposition(client)
            type("\"ta\"")
            #expect(controller.handle(systemKeyDown(code, .maskCommand), client: client) == false)
            #expect(press("\u{7f}", code: kVK_Delete) == false)
            type("hc\"")
            #expect(client.document.hasSuffix("好”"))
        }
    }

    @Test func clickingElsewhereEndsTheCode() {
        type("h;")
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        #expect(controller.handle(click, client: client) == false)
        #expect(client.document == "h;")
        #expect(client.marked == "")
        #expect(NSEvent.EventTypeMask(rawValue: UInt64(controller.recognizedEvents(client))).contains(.leftMouseDown))
    }

    @Test func leavingTheFieldEndsTheCode() {
        type("h")
        controller.deactivateServer(client)
        #expect(client.document == "h")
        controller.commitComposition(client)
        #expect(client.document == "h")
    }

    @Test func cancellingDiscardsTheCodeAndTheMarkedTextCache() {
        type("h")
        controller.cancelComposition()
        client.resetCalls()
        type("h")
        #expect(client.calls == ["setMarkedText"])
        type("c")
        #expect(client.document == "好")
    }

    @Test func cancellingAlsoEndsLookup() {
        #expect(press("\u{2}", code: kVK_ANSI_B, flags: [.control, .shift]))
        type("zh")
        controller.cancelComposition()
        type("ni")
        #expect(client.visibleText == "你")
    }

    // MARK: Latency

    @Test func aKeyOnlyMakesTheCallsThatChangeTheText() {
        for key in "womfjbtmquiifj, v;jv jv'j Swift ta" {
            client.resetCalls()
            type(String(key))
            #expect(client.calls.count <= 1, "\(key): \(client.calls)")
            #expect(Set(client.calls).isSubset(of: ["insertText", "setMarkedText"]))
        }
    }

    @Test func aKeyThatChangesNothingCostsNothing() {
        client.resetCalls()
        type(" ,. 123")
        #expect(client.calls.isEmpty)
    }

    // MARK: Hints

    @Test func typingWithoutAPauseShowsNothing() async throws {
        InputController.hesitation = 0.4
        client.resetCalls()
        for key in "womfv;jquiifj" {
            type(String(key))
            try await Task.sleep(for: .milliseconds(20))
            #expect(InputController.panel.content == nil)
        }
        #expect(!client.calls.contains("attributes"))
    }

    @Test func aPauseShowsTheKeysAndTheyFollowTheCode() async throws {
        type("v")
        try await Task.sleep(for: .milliseconds(200))
        guard case .hint(.completions(let two)) = InputController.panel.content else { Issue.record("no hint"); return }
        #expect(two["j"] == "站")
        InputController.hesitation = 10
        type(";")
        try await Task.sleep(for: .milliseconds(50))
        guard case .hint(.completions(let three)) = InputController.panel.content else { Issue.record("no hint"); return }
        #expect(three["j"] != "站")
        type("j")
        try await Task.sleep(for: .milliseconds(50))
        #expect(InputController.panel.content == nil)
    }

    @Test func aPauseAfterACharacterShowsWhatMayFollow() async throws {
        type("ui")
        try await Task.sleep(for: .milliseconds(200))
        guard case .hint(.next(let entries)) = InputController.panel.content else { Issue.record("no hint"); return }
        #expect(entries.count == 10)
        controller.deactivateServer(client)
        #expect(InputController.panel.content == nil)
    }

    @Test func hintsCanBeTurnedOff() async throws {
        Preferences.shared.showsHints = false
        type("uiu")
        try await Task.sleep(for: .milliseconds(200))
        #expect(InputController.panel.content == nil)
    }

    @Test func hidingCancelsAnEnqueuedRefresh() async throws {
        type("n")
        controller.hidePalettes()
        try await Task.sleep(for: .milliseconds(150))
        #expect(InputController.panel.content == nil)
        #expect(!client.calls.contains("attributes"))
        type("i")
        #expect(client.document == "你")
    }

    @Test func closingCancelsADelayedHint() async throws {
        InputController.hesitation = 0.1
        type("n")
        try await Task.sleep(for: .milliseconds(30))
        controller.inputControllerWillClose()
        try await Task.sleep(for: .milliseconds(160))
        #expect(InputController.panel.content == nil)
        #expect(!client.calls.contains("attributes"))
    }

    @Test func endingAnOldSessionCannotHideTheCurrentLookup() async throws {
        let next = InputController(server: nil, delegate: nil, client: nil)!
        let other = FakeClient()
        next.activateServer(other)
        let shortcut = keyDown("\u{2}", code: kVK_ANSI_B, flags: [.control, .shift])
        #expect(next.handle(shortcut, client: other))
        try await Task.sleep(for: .milliseconds(50))
        #expect(InputController.panel.content == .hint(.lookup("", [])))
        controller.deactivateServer(client)
        #expect(InputController.panel.content == .hint(.lookup("", [])))
        next.deactivateServer(other)
    }

    @Test func lookingUpACodeLeavesTheDocumentAlone() async throws {
        Preferences.shared.showsHints = false
        client.type("甲原文乙")
        client.resetCalls()
        #expect(press("\u{2}", code: kVK_ANSI_B, flags: [.control, .shift]))
        try await Task.sleep(for: .milliseconds(50))
        #expect(InputController.panel.content == .hint(.lookup("", [])))
        type("zhx")
        #expect(press("\u{8}", code: kVK_Delete))
        try await Task.sleep(for: .milliseconds(50))
        #expect(InputController.panel.content == .hint(.lookup("zh", [])))
        type("an")
        #expect(client.marked.isEmpty)
        try await Task.sleep(for: .milliseconds(50))
        guard case .hint(.lookup("zhan", let entries)) = InputController.panel.content else {
            Issue.record("no codes")
            return
        }
        #expect(entries.first?.character == "站")
        #expect(press("\u{1b}", code: kVK_Escape))
        try await Task.sleep(for: .milliseconds(50))
        #expect(InputController.panel.content == nil)
        #expect(client.visibleText == "甲原文乙")
        // Even a temporary marked string would replace a selection in the host.
        #expect(client.calls.allSatisfy { $0 == "attributes" })
    }

    @Test func changingPunctuationEndsLookup() {
        #expect(press("\u{2}", code: kVK_ANSI_B, flags: [.control, .shift]))
        type("zhan")
        #expect(press(".", code: kVK_ANSI_Period, flags: .control))
        type("ni.")
        #expect(client.visibleText == "你。")
    }

    // MARK: Shift

    @Test func tappingShiftSwitchesLanguage() {
        type("ni")
        tapShift(for: 0.1)
        type(" git push ")
        tapShift(for: 0.1)
        type("hc")
        #expect(client.document == "你 git push 好")
    }

    @Test func holdingShiftOrTypingWithItDoesNotSwitch() {
        tapShift(for: 1)
        #expect(!Preferences.shared.isLatin)
        shift(down: true, at: 10)
        _ = press("A", code: kVK_ANSI_A, flags: .shift)
        shift(down: false, at: 10.1)
        #expect(!Preferences.shared.isLatin)
    }

    @Test func englishModeFollowsTheUserToTheNextField() {
        tapShift(for: 0.1)
        controller.deactivateServer(client)
        let next = InputController(server: nil, delegate: nil, client: nil)!
        next.activateServer(client)
        #expect(next.handle(keyDown("a", code: 0, flags: []), client: client) == false)
    }

    // MARK: Preferences

    @Test func choicesSurviveARestart() {
        let defaults = UserDefaults(suiteName: "bim-tests-\(UUID())")!
        Preferences.shared = Self.preferences(defaults: defaults)
        controller.activateServer(client)
        #expect(press(".", code: kVK_ANSI_Period, flags: .control))
        type("ni.")
        #expect(client.document == "你。")
        Preferences.shared.showsHints = false

        let restarted = Self.preferences(defaults: defaults)
        #expect(restarted.usesFullWidthPunctuation)
        #expect(!restarted.showsHints)
    }

    // MARK: Helpers

    private func type(_ text: String) {
        for character in text where !press(String(character), code: 0) { client.type(String(character)) }
    }

    @discardableResult
    private func press(_ characters: String, code: Int, flags: NSEvent.ModifierFlags = []) -> Bool {
        controller.handle(keyDown(characters, code: code, flags: flags), client: client)
    }

    private func keyDown(_ characters: String, code: Int, flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }

    /// What macOS itself makes of a key, including what Control and Option do to its characters.
    private func systemKeyDown(_ code: Int, _ flags: CGEventFlags) -> NSEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
        event.flags = flags
        return NSEvent(cgEvent: event)!
    }

    private func tapShift(for duration: TimeInterval) {
        shift(down: true, at: 100)
        shift(down: false, at: 100 + duration)
    }

    private func shift(down: Bool, at time: TimeInterval) {
        let event = NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: down ? .shift : [], timestamp: time, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_Shift))!
        _ = controller.handle(event, client: client)
    }
}
