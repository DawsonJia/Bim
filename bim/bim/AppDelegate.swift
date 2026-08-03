import AppKit
import InputMethodKit
import OSLog
import SwiftUI

private let appLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Lifecycle")

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?
    private var settingsWindowController: NSWindowController?

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        PersonalizationSettings.registerDefaults()
        _ = PersonalizationStore.shared

        guard
            let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
            let bundleIdentifier = Bundle.main.bundleIdentifier
        else {
            appLogger.fault("Input method configuration is missing")
            NSApp.terminate(nil)
            return
        }

        server = IMKServer(name: connectionName, bundleIdentifier: bundleIdentifier)
        appLogger.info("Input method server started")

        if !ContentView.isInstalled {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        PersonalizationStore.shared.flush()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func showSettings() {
        if settingsWindowController == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ContentView()))
            window.title = "bim 设置"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 600, height: 760))
            window.center()
            settingsWindowController = NSWindowController(window: window)
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }
}
