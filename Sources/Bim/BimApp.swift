import AppKit
import InputMethodKit

@main
final class BimApp: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    static func main() {
        if CommandLine.arguments.dropFirst().first == "--install" {
            exit(Installation.run() ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        Preferences.shared = Preferences(resources: Bundle.main.resourceURL!, defaults: .standard)

        let delegate = BimApp()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        server = IMKServer(
            name: Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
            bundleIdentifier: Bundle.main.bundleIdentifier
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        SettingsWindow.show()
        return true
    }
}
