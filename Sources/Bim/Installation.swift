import AppKit
import Carbon

/// `bim --install`, run from the bundle's final location by scripts/install.sh.
enum Installation {
    static func run() -> Bool {
        let identifier = Bundle.main.bundleIdentifier!
        // A running copy keeps the replaced bundle loaded. macOS starts the new one on demand.
        for application in NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        where application != .current {
            application.terminate()
        }

        let status = TISRegisterInputSource(Bundle.main.bundleURL as CFURL)
        guard status == noErr else {
            print("error: macOS refused to register bim (\(status))")
            return false
        }
        for source in sources(of: identifier) { TISEnableInputSource(source) }
        // The change takes a moment to come back from the system.
        for _ in 0..<30 where !isEnabled(identifier) {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        print(isEnabled(identifier)
            ? "bim is installed and enabled. Choose it from the input menu."
            : "bim is installed. Add it once in System Settings > Keyboard > Text Input > Edit.")
        return true
    }

    private static func sources(of identifier: String) -> [TISInputSource] {
        let filter = [kTISPropertyBundleID as String: identifier] as CFDictionary
        return TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func isEnabled(_ identifier: String) -> Bool {
        let sources = sources(of: identifier)
        return !sources.isEmpty && sources.allSatisfy(isEnabled)
    }

    private static func isEnabled(_ source: TISInputSource) -> Bool {
        guard let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
    }
}
