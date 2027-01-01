// Types through the installed bim and checks what arrives. Run it after scripts/install.sh:
//
//     swiftc -parse-as-library -swift-version 5 scripts/smoke.swift -o .build/smoke && .build/smoke
//
// Unit tests stop at InputController. This covers the rest of the way: a native text view and a web
// page, macOS, and the bim process. It opens a window and switches the input source for about
// 20 seconds, then switches back. Input sources given as arguments are timed for comparison, such as
// com.apple.inputmethod.SCIM.Shuangpin.
import AppKit
import Carbon
import WebKit

private let bim = "me.dawnera.inputmethod.bim.Chinese"

@main @MainActor
final class Smoke: NSObject, NSApplicationDelegate {
    private static let keyCodes: [Character: Int] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "=": 24, "-": 27, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "\r": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, " ": 49,
        "\u{8}": 51, "\u{1b}": 53,
    ]
    private static let page = """
        <textarea id=t style='width:95%;height:90%;font-size:20px'></textarea><script>
        const t = document.getElementById('t'), sent = []
        t.addEventListener('keydown', e => {
            if (e.key != 'Enter' || e.isComposing || e.keyCode == 229) return
            e.preventDefault(); sent.push(t.value); t.value = ''
        })</script>
        """

    private let window = NSWindow(
        contentRect: NSRect(x: 300, y: 400, width: 760, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
    private let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 380, height: 300))
    private let web = WKWebView(frame: NSRect(x: 380, y: 0, width: 380, height: 300))
    private var failures = 0
    private var previous = ""
    private var source = bim

    static func main() {
        let smoke = Smoke()
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.delegate = smoke
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        text.font = .systemFont(ofSize: 20)
        window.contentView!.addSubview(text)
        window.contentView!.addSubview(web)
        web.loadHTMLString(Self.page, baseURL: nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        Task {
            previous = currentSource()
            await run()
            select(previous)
            await pause(0.3)
            print(failures == 0 ? "all passed" : "\(failures) failed")
            exit(failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    private func run() async {
        await pause(1)
        window.makeFirstResponder(text)
        guard select(bim) else { return check("bim can be selected", "no", "yes") }
        await pause(1.5)

        for (keys, expected) in [
            ("nihc", "你好"),
            ("ta, ta. ", "他, 他. "),
            ("nih\r", "你h"),
            ("ni\r", "你\n"),
            ("ta Swift ta Node.js ", "他 Swift 他 Node.js "),
            ("tah;\u{8}\u{8}ni", "他你"),
            ("tah;\u{1b}", "他"),
        ] {
            text.string = ""
            await type(keys)
            await pause(0.2)
            check(keys.debugDescription, text.string, expected)
        }

        text.string = ""
        for control in ";', ./[" { await type("v\(control)j") }
        check("every control key extends the code", "\(text.string.count) \(text.string.contains("v"))", "7 false")

        text.string = ""
        await type("h")
        await pause(0.2)
        check("pending letters are not selected", "\(text.selectedRange())", "\(NSRange(location: 1, length: 0))")
        check("no hint without a pause", "\(panelCount())", "0")
        await pause(0.6)
        check("hint after a pause", "\(panelCount())", "1")
        await type("c")
        await pause(0.1)
        check("hint hides with the insertion", "\(panelCount())", "0")

        text.string = ""
        await type("ta")
        await tapShift()
        await type(" git ")
        await tapShift()
        await type("hc")
        check("Shift switches language", text.string, "他 git 好")

        window.makeFirstResponder(web)
        _ = await javaScript("t.focus()")
        await pause(0.5)
        await type("nihc\r")
        await pause(0.4)
        check("Return in a web chat sends once", await javaScript("JSON.stringify(sent) + t.value"), "[\"你好\"]")

        window.makeFirstResponder(text)
        for candidate in [bim] + CommandLine.arguments.dropFirst() where select(candidate) {
            source = candidate
            await pause(1.5)
            text.string = ""
            var times: [Double] = []
            for _ in 0..<5 { times += await type("vegeuurufahfhcys") }
            times.sort()
            print(String(format: "%@: median %.1f ms, p95 %.1f ms", source, times[times.count / 2], times[times.count * 95 / 100]))
            text.unmarkText()
        }
    }

    // MARK: Keys

    /// Returns how long the app waited for each key.
    @discardableResult
    private func type(_ keys: String) async -> [Double] {
        var times: [Double] = []
        for key in keys {
            // Typing elsewhere or with another input method looks just like a broken bim.
            guard NSApp.isActive, window.isKeyWindow, currentSource() == source else {
                print("stopped: focus or input source changed. Leave the Mac alone while this runs.")
                select(previous)
                exit(EXIT_FAILURE)
            }
            let start = DispatchTime.now().uptimeNanoseconds
            window.firstResponder!.keyDown(with: event(Self.keyCodes[Character(key.lowercased())]!, isDown: true, flags: key.isUppercase ? .maskShift : []))
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            await pause(0.05)
        }
        return times
    }

    private func tapShift() async {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: isDown)!
            event.type = .flagsChanged
            event.flags = isDown ? .maskShift : []
            NSApp.sendEvent(NSEvent(cgEvent: event)!)
            await pause(0.05)
        }
    }

    /// Input methods never see events made with `NSEvent.keyEvent`. They need a CGEvent underneath.
    private func event(_ code: Int, isDown: Bool, flags: CGEventFlags) -> NSEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: isDown)!
        event.flags = flags
        return NSEvent(cgEvent: event)!
    }

    // MARK: Observing

    private func check(_ name: String, _ actual: String, _ expected: String) {
        if actual != expected { failures += 1 }
        print(actual == expected ? "ok  " : "FAIL", name, "->", actual.debugDescription)
    }

    private func panelCount() -> Int {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
        return windows.filter { $0[kCGWindowOwnerName as String] as? String == "bim" }.count
    }

    private func javaScript(_ source: String) async -> String {
        do {
            return "\(try await web.evaluateJavaScript(source) ?? "")"
        } catch {
            return "\(error)"
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    private func currentSource() -> String {
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        return Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)).takeUnretainedValue() as String
    }

    @discardableResult
    private func select(_ identifier: String) -> Bool {
        let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false).takeRetainedValue() as! [TISInputSource]
        return sources.first.map { TISSelectInputSource($0) == noErr } ?? false
    }
}
