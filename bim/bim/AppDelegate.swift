import Cocoa
import InputMethodKit
import OSLog

private let appLogger = Logger(subsystem: "me.dawnera.inputmethod.bim", category: "Container")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String else {
            appLogger.error("missing InputMethodConnectionName")
            BimLog.write("container missing InputMethodConnectionName")
            return
        }

        server = IMKServer(name: connectionName, bundleIdentifier: Bundle.main.bundleIdentifier)
        appLogger.info("container IMKServer started")
        BimLog.write("container IMKServer started bundle=\(Bundle.main.bundleIdentifier ?? "nil") connection=\(connectionName)")
    }
}
