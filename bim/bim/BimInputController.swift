import Foundation
import InputMethodKit
import BimEngine

private let sharedTable = EncodingTable.load()
private let emptyRange = NSRange(location: NSNotFound, length: 0)

@objc(BimInputController)
class BimInputController: IMKInputController {
    private var engine = InputEngine(table: sharedTable)

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard event.type == .keyDown else { return false }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        guard let chars = event.charactersIgnoringModifiers, let key = chars.lowercased().first else { return false }
        guard let client = self.client() as? IMKTextInput else { return false }

        // ESC: reset state, pass through
        if event.keyCode == 53 {
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            return false
        }

        // Backspace: reset state, let system delete
        if event.keyCode == 51 {
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            return false
        }

        switch engine.process(key: key) {
        case .committed(let char):
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            client.insertText(char, replacementRange: emptyRange)
            return true
        case .punctuation(let p):
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            client.insertText(String(p), replacementRange: emptyRange)
            return true
        case .candidates2:
            client.setMarkedText(String(key), selectionRange: emptyRange, replacementRange: emptyRange)
            return true
        case .candidates3:
            switch engine.state {
            case .afterControl(let key1, let control):
                client.setMarkedText(String(key1) + String(control), selectionRange: emptyRange, replacementRange: emptyRange)
            default:
                client.setMarkedText(String(key), selectionRange: emptyRange, replacementRange: emptyRange)
            }
            return true
        case .invalid:
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            return false
        }
    }

    override func deactivateServer(_ sender: Any!) {
        engine.reset()
        (self.client() as? IMKTextInput)?.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
    }
}
