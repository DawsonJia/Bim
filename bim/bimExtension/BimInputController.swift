import Foundation
import InputMethodKit
import OSLog
import BimEngine

private let sharedTable = EncodingTable.load()
private let emptyRange = NSRange(location: NSNotFound, length: 0)
private let logger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "IMK")

@objc(BimInputController)
final class BimInputController: IMKInputController {
    private var engine = InputEngine(table: sharedTable)

    override func activateServer(_ sender: Any!) {
        logger.info("activateServer")
        BimLog.write("activateServer")
    }

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        process(string: string, keyCode: UInt16(keyCode), modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)))
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        process(string: event.charactersIgnoringModifiers, keyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    private func process(string: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard modifiers.intersection([.command, .control, .option]).isEmpty else { return false }
        guard let chars = string, let key = chars.lowercased().first else { return false }
        guard let client = self.client() as? IMKTextInput else {
            logger.error("missing client")
            BimLog.write("missing client")
            return false
        }

        if keyCode == 53 {
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            logger.debug("escape reset")
            BimLog.write("escape reset")
            return false
        }

        if keyCode == 51 {
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            logger.debug("backspace reset")
            BimLog.write("backspace reset")
            return false
        }

        switch engine.process(key: key) {
        case .committed(let char):
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            client.insertText(char, replacementRange: emptyRange)
            logger.debug("commit \(char, privacy: .public)")
            BimLog.write("commit \(char)")
            return true
        case .punctuation(let p):
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            client.insertText(String(p), replacementRange: emptyRange)
            logger.debug("punctuation \(String(p), privacy: .public)")
            BimLog.write("punctuation \(String(p))")
            return true
        case .candidates2:
            client.setMarkedText(String(key), selectionRange: emptyRange, replacementRange: emptyRange)
            logger.debug("candidates2 \(String(key), privacy: .public)")
            BimLog.write("candidates2 \(String(key))")
            return true
        case .candidates3:
            switch engine.state {
            case .afterControl(let key1, let control):
                client.setMarkedText(String(key1) + String(control), selectionRange: emptyRange, replacementRange: emptyRange)
                logger.debug("candidates3 \(String(key1) + String(control), privacy: .public)")
                BimLog.write("candidates3 \(String(key1) + String(control))")
            default:
                client.setMarkedText(String(key), selectionRange: emptyRange, replacementRange: emptyRange)
                BimLog.write("candidates3 default \(String(key))")
            }
            return true
        case .invalid:
            engine.reset()
            client.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
            logger.debug("invalid \(String(key), privacy: .public)")
            BimLog.write("invalid \(String(key))")
            return false
        }
    }

    override func deactivateServer(_ sender: Any!) {
        engine.reset()
        (self.client() as? IMKTextInput)?.setMarkedText("", selectionRange: emptyRange, replacementRange: emptyRange)
        logger.info("deactivateServer")
        BimLog.write("deactivateServer")
    }
}
