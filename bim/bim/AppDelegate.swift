import AppKit
import BimEngine
import Carbon
import InputMethodKit
import OSLog
import SwiftUI

private let appLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Lifecycle")

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let encodingTable = EncodingTable.load()

    private var server: IMKServer?
    private var settingsWindowController: NSWindowController?
    private var characterLookupWindowController: CharacterLookupWindowController?
    private var characterLookupSession: CharacterLookupSession?

    var isCharacterLookupActive: Bool {
        NSApp.isActive && characterLookupWindowController?.window?.isKeyWindow == true
    }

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

    @objc func showCharacterLookup() {
        if let controller = characterLookupWindowController,
           controller.window?.isVisible == true {
            controller.close()
            return
        }

        characterLookupSession = CharacterLookupSession.capture()
        let controller = CharacterLookupWindowController(table: Self.encodingTable)
        controller.window?.delegate = self
        characterLookupWindowController = controller

        NSApp.activate(ignoringOtherApps: true)
        controller.showAndFocus { [weak self, weak controller] in
            guard
                let self,
                let controller,
                self.characterLookupWindowController === controller,
                controller.window?.isVisible == true
            else {
                return
            }
            self.characterLookupSession?.activateLookupInputSource()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard
            let window = notification.object as? NSWindow,
            window === characterLookupWindowController?.window
        else {
            return
        }

        let session = characterLookupSession
        session?.rememberLookupInputSource()
        characterLookupSession = nil
        characterLookupWindowController = nil
        DispatchQueue.main.async {
            session?.restore()
        }
    }
}

private struct CharacterLookupSession {
    private static let preferredInputSourceKey = "CharacterLookupInputSourceIdentifier"

    let inputSourceIdentifier: String?
    let lookupInputSourceIdentifier: String?
    let application: NSRunningApplication?

    static func capture() -> CharacterLookupSession {
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let inputSourceIdentifier = identifier(of: source)
        let availableIdentifiers = availableLookupInputSourceIdentifiers()
        let lookupInputSourceIdentifier: String?
        if let inputSourceIdentifier,
           availableIdentifiers.contains(inputSourceIdentifier) {
            lookupInputSourceIdentifier = inputSourceIdentifier
        } else if let rememberedIdentifier = UserDefaults.standard.string(
            forKey: preferredInputSourceKey
        ), availableIdentifiers.contains(rememberedIdentifier) {
            lookupInputSourceIdentifier = rememberedIdentifier
        } else if availableIdentifiers.count == 1 {
            lookupInputSourceIdentifier = availableIdentifiers[0]
        } else {
            lookupInputSourceIdentifier = nil
        }

        return CharacterLookupSession(
            inputSourceIdentifier: inputSourceIdentifier,
            lookupInputSourceIdentifier: lookupInputSourceIdentifier,
            application: NSWorkspace.shared.frontmostApplication
        )
    }

    func activateLookupInputSource() {
        guard let lookupInputSourceIdentifier else {
            appLogger.notice("Lookup opened without an automatic Chinese input source")
            return
        }
        let currentIdentifier = Self.currentInputSourceIdentifier()
        guard lookupInputSourceIdentifier != currentIdentifier else {
            return
        }
        if !Self.selectInputSource(identifier: lookupInputSourceIdentifier) {
            appLogger.error("The preferred Chinese keyboard input source could not be selected")
        }
    }

    func rememberLookupInputSource() {
        if let currentIdentifier = Self.currentInputSourceIdentifier(),
           Self.availableLookupInputSourceIdentifiers().contains(currentIdentifier) {
            UserDefaults.standard.set(
                currentIdentifier,
                forKey: Self.preferredInputSourceKey
            )
        }
    }

    func restore() {
        if let inputSourceIdentifier,
           Self.currentInputSourceIdentifier() != inputSourceIdentifier,
           !Self.selectInputSource(identifier: inputSourceIdentifier) {
            appLogger.error("Failed to restore the previous input source")
        }

        if application?.isTerminated == false {
            _ = application?.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private static func currentInputSourceIdentifier() -> String? {
        identifier(of: TISCopyCurrentKeyboardInputSource().takeRetainedValue())
    }

    private static func availableLookupInputSourceIdentifiers() -> [String] {
        let properties = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource,
        ] as CFDictionary
        let sources = TISCreateInputSourceList(properties, false).takeRetainedValue() as NSArray
        let inputSources = sources.map { $0 as! TISInputSource }
        let bundleIdentifier = Bundle.main.bundleIdentifier
        return inputSources.compactMap { source -> String? in
            guard
                propertyIsTrue(source, key: kTISPropertyInputSourceIsSelectCapable),
                !propertyIsTrue(source, key: kTISPropertyInputSourceIsASCIICapable),
                stringProperty(source, key: kTISPropertyBundleID) != bundleIdentifier,
                let identifier = identifier(of: source)
            else {
                return nil
            }

            let languages = stringArrayProperty(source, key: kTISPropertyInputSourceLanguages)
                .map { $0.lowercased().replacingOccurrences(of: "_", with: "-") }
            guard languages.contains(where: { $0 == "zh" || $0.hasPrefix("zh-") }) else {
                return nil
            }
            return identifier
        }
    }

    private static func selectInputSource(identifier: String) -> Bool {
        let properties = [
            kTISPropertyInputSourceID as String: identifier as CFString,
        ] as CFDictionary
        let sources = TISCreateInputSourceList(properties, false).takeRetainedValue() as NSArray
        guard let source = sources.firstObject.map({ $0 as! TISInputSource }) else {
            return false
        }
        return TISSelectInputSource(source) == noErr
    }

    private static func identifier(of source: TISInputSource) -> String? {
        stringProperty(source, key: kTISPropertyInputSourceID)
    }

    private static func stringProperty(
        _ source: TISInputSource,
        key: CFString
    ) -> String? {
        guard let value = TISGetInputSourceProperty(source, key) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }

    private static func stringArrayProperty(
        _ source: TISInputSource,
        key: CFString
    ) -> [String] {
        guard let value = TISGetInputSourceProperty(source, key) else {
            return []
        }
        let array = Unmanaged<CFArray>.fromOpaque(value).takeUnretainedValue() as NSArray
        return array.compactMap { $0 as? String }
    }

    private static func propertyIsTrue(
        _ source: TISInputSource,
        key: CFString
    ) -> Bool {
        guard let value = TISGetInputSourceProperty(source, key) else {
            return false
        }
        let boolean = Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue()
        return CFBooleanGetValue(boolean)
    }
}
