import Cocoa
import InputMethodKit
import OSLog

private let extensionLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Extension")

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String else {
            fatalError("InputMethodConnectionName not set in Info.plist")
        }

        server = IMKServer(name: connectionName, bundleIdentifier: Bundle.main.bundleIdentifier)
        extensionLogger.info("IMKServer started")
        BimLog.write("extension IMKServer started bundle=\(Bundle.main.bundleIdentifier ?? "nil") connection=\(connectionName)")
    }
}
