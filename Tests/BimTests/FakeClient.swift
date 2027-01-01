import AppKit
import InputMethodKit

/// A text field on the other side of InputMethodKit. Counts how often it is asked for something.
final class FakeClient: NSObject, IMKTextInput {
    private(set) var document = ""
    private(set) var marked = ""
    private(set) var calls: [String] = []

    var visibleText: String { document + marked }

    func resetCalls() { calls = [] }

    /// What the app itself does with a key that bim did not handle.
    func type(_ text: String) { document += text }

    func insertText(_ string: Any!, replacementRange: NSRange) {
        calls.append("insertText")
        document += string as! String
        marked = ""
    }

    func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {
        calls.append("setMarkedText")
        marked = (string as! NSAttributedString).string
    }

    func attributes(
        forCharacterIndex index: Int, lineHeightRectangle rectangle: UnsafeMutablePointer<NSRect>!
    ) -> [AnyHashable: Any]! {
        calls.append("attributes")
        rectangle.pointee = NSRect(x: 200, y: 400, width: 1, height: 18)
        return [:]
    }

    func selectedRange() -> NSRange { calls.append("selectedRange"); return NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { calls.append("markedRange"); return NSRange(location: 0, length: 0) }
    func attributedSubstring(from range: NSRange) -> NSAttributedString! { calls.append("substring"); return nil }
    func length() -> Int { calls.append("length"); return 0 }
    func characterIndex(
        for point: NSPoint, tracking: IMKLocationToOffsetMappingMode, inMarkedRange: UnsafeMutablePointer<ObjCBool>!
    ) -> Int { calls.append("characterIndex"); return 0 }
    func validAttributesForMarkedText() -> [Any]! { calls.append("validAttributes"); return [] }
    func overrideKeyboard(withKeyboardNamed name: String!) { calls.append("overrideKeyboard") }
    func selectMode(_ identifier: String!) { calls.append("selectMode") }
    func supportsUnicode() -> Bool { calls.append("supportsUnicode"); return true }
    func bundleIdentifier() -> String! { calls.append("bundleIdentifier"); return "test" }
    func windowLevel() -> CGWindowLevel { calls.append("windowLevel"); return 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { calls.append("supportsProperty"); return false }
    func uniqueClientIdentifierString() -> String! { calls.append("uniqueClientIdentifier"); return "test" }
    func string(from range: NSRange, actualRange: NSRangePointer!) -> String! { calls.append("string"); return nil }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer!) -> NSRect {
        calls.append("firstRect")
        return .zero
    }
}
