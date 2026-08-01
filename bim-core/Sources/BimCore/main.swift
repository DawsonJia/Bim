import BimEngine
import Darwin
import Foundation

private struct SystemCallError: Error, CustomStringConvertible {
    let operation: String
    let code: Int32

    var description: String {
        "\(operation) failed: \(String(cString: strerror(code)))"
    }
}

private func enableRawMode() throws -> termios {
    var original = termios()
    guard tcgetattr(STDIN_FILENO, &original) == 0 else {
        throw SystemCallError(operation: "tcgetattr", code: errno)
    }

    var raw = original
    raw.c_iflag &= ~tcflag_t(IXON)
    raw.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
    withUnsafeMutablePointer(to: &raw.c_cc) { pointer in
        pointer.withMemoryRebound(to: cc_t.self, capacity: Int(NCCS)) { controlCharacters in
            controlCharacters[Int(VMIN)] = 1
            controlCharacters[Int(VTIME)] = 0
        }
    }

    guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 else {
        throw SystemCallError(operation: "tcsetattr(raw)", code: errno)
    }
    return original
}

private func restoreTerminal(_ original: termios) throws {
    var original = original
    guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &original) == 0 else {
        throw SystemCallError(operation: "tcsetattr(restore)", code: errno)
    }
}

private func withRawTerminal(_ body: () throws -> Void) throws {
    let original = try enableRawMode()
    do {
        try body()
    } catch {
        do {
            try restoreTerminal(original)
        } catch let restoreError {
            fputs("bim: \(restoreError)\n", stderr)
        }
        throw error
    }
    try restoreTerminal(original)
}

private func readByte() throws -> UInt8? {
    while true {
        var byte: UInt8 = 0
        let count = read(STDIN_FILENO, &byte, 1)
        if count == 1 {
            return byte
        }
        if count == 0 {
            return nil
        }
        if errno != EINTR {
            throw SystemCallError(operation: "read", code: errno)
        }
    }
}

private func readByte(timeoutMilliseconds: Int32) throws -> UInt8? {
    var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    while true {
        let ready = Darwin.poll(&descriptor, 1, timeoutMilliseconds)
        if ready > 0 {
            return try readByte()
        }
        if ready == 0 {
            return nil
        }
        if errno != EINTR {
            throw SystemCallError(operation: "poll", code: errno)
        }
    }
}

private func readCharacter() throws -> Character? {
    guard let firstByte = try readByte() else { return nil }
    return try decodeCharacter(firstByte: firstByte)
}

private func decodeCharacter(firstByte: UInt8) throws -> Character {
    let byteCount: Int
    switch firstByte {
    case 0x00...0x7f:
        byteCount = 1
    case 0xc2...0xdf:
        byteCount = 2
    case 0xe0...0xef:
        byteCount = 3
    case 0xf0...0xf4:
        byteCount = 4
    default:
        throw SystemCallError(operation: "decode UTF-8 input", code: EILSEQ)
    }

    var bytes = [firstByte]
    while bytes.count < byteCount {
        guard let byte = try readByte() else {
            throw SystemCallError(operation: "decode UTF-8 input", code: EILSEQ)
        }
        bytes.append(byte)
    }

    guard
        let string = String(bytes: bytes, encoding: .utf8),
        string.unicodeScalars.count == 1,
        let scalar = string.unicodeScalars.first
    else {
        throw SystemCallError(operation: "decode UTF-8 input", code: EILSEQ)
    }
    return Character(scalar)
}

private func readCharacter(timeoutMilliseconds: Int32) throws -> Character? {
    guard let firstByte = try readByte(timeoutMilliseconds: timeoutMilliseconds) else { return nil }
    return try decodeCharacter(firstByte: firstByte)
}

private func discardEscapeSequence() throws {
    while let byte = try readByte(timeoutMilliseconds: 30) {
        if (0x40...0x7e).contains(byte) {
            return
        }
    }
}

private func lowercaseASCII(_ character: Character) -> Character {
    guard character.unicodeScalars.count == 1,
          let value = character.unicodeScalars.first?.value,
          (UnicodeScalar("A").value...UnicodeScalar("Z").value).contains(value),
          let lowercase = UnicodeScalar(value + 32)
    else {
        return character
    }
    return Character(lowercase)
}

private func displayText(_ text: String) -> String {
    text.replacingOccurrences(of: "\n", with: "↵")
        .replacingOccurrences(of: "\t", with: "⇥")
}

private func isUnsupportedControl(_ character: Character) -> Bool {
    guard character.unicodeScalars.count == 1, let value = character.unicodeScalars.first?.value else {
        return false
    }
    return value < 0x20 && character != "\n" && character != "\r" && character != "\t"
}

private func printStatus(output: String, hint: String) {
    print("\u{1B}[2A", terminator: "")
    print("\r已输入: \(displayText(output))\u{1B}[K")
    print("候选: \(hint)\u{1B}[K")
    fflush(stdout)
}

private func hint(for result: InputResult) -> String {
    switch result {
    case .candidates2(let candidates):
        candidates.prefix(10).map { "\($0.char)(\($0.secondKey))" }.joined(separator: "  ")
    case .candidates3(let candidates):
        candidates.prefix(10).map { "\($0.char)(\($0.thirdKey))" }.joined(separator: "  ")
    default:
        ""
    }
}

private func run() throws {
    let table = EncodingTable.load()
    var engine = InputEngine(table: table)
    var output = ""

    print("bim CLI - 开始输入 (ESC 重置, Ctrl+C 退出)")
    print("候选: -")

    try withRawTerminal {
        var queuedKey: Character?
        while true {
            let key: Character
            if let queued = queuedKey {
                key = queued
                queuedKey = nil
            } else {
                guard let input = try readCharacter() else { break }
                key = input
            }

            if key == "\u{03}" {
                output += engine.pendingKeys
                engine.reset()
                break
            }
            if key == "\u{1B}" {
                if let continuation = try readCharacter(timeoutMilliseconds: 30) {
                    output += engine.pendingKeys
                    engine.reset()
                    if continuation == "[" || continuation == "O" {
                        try discardEscapeSequence()
                        printStatus(output: output, hint: "已忽略导航键")
                    } else {
                        queuedKey = continuation
                        printStatus(output: output, hint: "已重置")
                    }
                } else {
                    engine.reset()
                    printStatus(output: output, hint: "已重置")
                }
                continue
            }
            if key == "\u{7F}" {
                if let result = engine.deleteBackward() {
                    printStatus(output: output, hint: hint(for: result))
                } else {
                    if !output.isEmpty {
                        output.removeLast()
                    }
                    printStatus(output: output, hint: "")
                }
                continue
            }
            if isUnsupportedControl(key) {
                output += engine.pendingKeys
                engine.reset()
                printStatus(output: output, hint: "已忽略控制键")
                continue
            }

            let result = engine.process(key: lowercaseASCII(key))
            switch result {
            case .committed(let character):
                output += character
            case .literal(let literal):
                output += literal
            case .candidates2, .candidates3, .cleared:
                break
            }
            printStatus(output: output, hint: hint(for: result))
        }
    }

    print("\n\n最终输出: \(output)")
}

do {
    try run()
} catch {
    fputs("bim: \(error)\n", stderr)
    exit(EXIT_FAILURE)
}
