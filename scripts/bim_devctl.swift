import Carbon
import Darwin
import Foundation

private let bundleIdentifier = "me.dawnera.inputmethod.bim"
private let inputModeIdentifier = "\(bundleIdentifier).Chinese"
private let connectionName = "\(bundleIdentifier)_Connection"

@_silgen_name("bootstrap_look_up")
private func bootstrapLookUp(
    _ bootstrap: mach_port_t,
    _ name: UnsafePointer<CChar>,
    _ service: UnsafeMutablePointer<mach_port_t>
) -> kern_return_t

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(EXIT_FAILURE)
}

private func check(_ status: OSStatus, operation: String) {
    guard status == noErr else {
        fail("\(operation) failed with status \(status)")
    }
}

private func inputSources(identifier: String) -> [TISInputSource] {
    let properties = [
        kTISPropertyInputSourceID as String: identifier as CFString,
    ] as CFDictionary
    let sources = TISCreateInputSourceList(properties, true).takeRetainedValue() as NSArray
    return sources.map { $0 as! TISInputSource }
}

private func inputSource(identifier: String) -> TISInputSource? {
    inputSources(identifier: identifier).first
}

private func booleanProperty(_ key: CFString, of source: TISInputSource) -> Bool {
    guard let value = TISGetInputSourceProperty(source, key) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
}

private func stringProperty(_ key: CFString, of source: TISInputSource) -> String {
    guard let value = TISGetInputSourceProperty(source, key) else { return "missing" }
    return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
}

private func describe(_ label: String, source: TISInputSource) {
    let type = stringProperty(kTISPropertyInputSourceType, of: source)
    let enabled = booleanProperty(kTISPropertyInputSourceIsEnabled, of: source)
    let selected = booleanProperty(kTISPropertyInputSourceIsSelected, of: source)
    let enableCapable = booleanProperty(kTISPropertyInputSourceIsEnableCapable, of: source)
    let selectCapable = booleanProperty(kTISPropertyInputSourceIsSelectCapable, of: source)
    print(
        "\(label): type=\(type) enabled=\(enabled) selected=\(selected) "
            + "enableCapable=\(enableCapable) selectCapable=\(selectCapable)"
    )
}

private func enable(_ identifier: String) {
    guard let source = inputSource(identifier: identifier) else {
        fail("input source was not found: \(identifier)")
    }
    check(TISEnableInputSource(source), operation: "enable \(identifier)")
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    fail("usage: bim_devctl <register|select|status|verify|port> [app-path]")
}

switch arguments[1] {
case "register":
    guard arguments.count == 3 else {
        fail("usage: bim_devctl register /path/to/bim.app")
    }
    let appURL = URL(fileURLWithPath: arguments[2], isDirectory: true).standardizedFileURL
    guard FileManager.default.fileExists(atPath: appURL.path) else {
        fail("input method bundle does not exist at \(appURL.path)")
    }
    check(TISRegisterInputSource(appURL as CFURL), operation: "register input source")
    enable(bundleIdentifier)
    enable(inputModeIdentifier)

case "select":
    let identifier = arguments.count == 3 ? arguments[2] : inputModeIdentifier
    guard let mode = inputSource(identifier: identifier) else {
        fail("input mode was not found: \(identifier)")
    }
    check(TISSelectInputSource(mode), operation: "select \(identifier)")

case "status":
    let identifiers = arguments.count > 2
        ? Array(arguments.dropFirst(2))
        : [bundleIdentifier, inputModeIdentifier]
    for identifier in identifiers {
        let sources = inputSources(identifier: identifier)
        guard !sources.isEmpty else {
            fail("input source was not found: \(identifier)")
        }
        for (index, source) in sources.enumerated() {
            describe("\(identifier)[\(index)]", source: source)
        }
    }

case "verify":
    guard
        let parent = inputSource(identifier: bundleIdentifier),
        let mode = inputSource(identifier: inputModeIdentifier),
        booleanProperty(kTISPropertyInputSourceIsEnabled, of: parent),
        booleanProperty(kTISPropertyInputSourceIsEnabled, of: mode)
    else {
        fail("bim is not fully enabled")
    }
    print("enabled")

case "port":
    var service: mach_port_t = 0
    let result = connectionName.withCString {
        bootstrapLookUp(bootstrap_port, $0, &service)
    }
    if service != 0 {
        mach_port_deallocate(mach_task_self_, service)
    }
    guard result == KERN_SUCCESS else {
        fail("input method connection is unavailable: \(result)")
    }
    print("available")

default:
    fail("unknown command: \(arguments[1])")
}
