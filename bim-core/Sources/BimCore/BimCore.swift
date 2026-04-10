import Foundation

// 禁用终端回显，逐字符读取
func enableRawMode() -> termios {
    var raw = termios()
    tcgetattr(STDIN_FILENO, &raw)
    var t = raw
    t.c_lflag &= ~tcflag_t(ICANON | ECHO)
    t.c_cc.4 = 1   // VMIN = 1
    t.c_cc.5 = 0   // VTIME = 0
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
    return raw
}

func restoreTerminal(_ original: termios) {
    var t = original
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
}

func readChar() -> Character? {
    var buf: UInt8 = 0
    let n = read(STDIN_FILENO, &buf, 1)
    guard n == 1 else { return nil }
    return Character(UnicodeScalar(buf))
}

// MARK: - Main

@main
struct Main {
    static func main() {
        let table = EncodingTable.load()
        var engine = BimEngine(table: table)
        var output = ""

        print("bim CLI — 开始输入（ESC 重置，Ctrl+C 退出）")
        print("候选: —")

        let originalTermios = enableRawMode()

        while true {
            guard let key = readChar() else { break }

            // Ctrl+C
            if key == "\u{03}" { break }

            // ESC：重置状态
            if key == "\u{1B}" {
                engine.reset()
                printStatus(output: output, hint: "已重置")
                continue
            }

            // Backspace
            if key == "\u{7F}" {
                engine.reset()
                if !output.isEmpty { output.removeLast() }
                printStatus(output: output, hint: "")
                continue
            }

            let result = engine.process(key: key)

            switch result {
            case .committed(let char):
                output += char
                printStatus(output: output, hint: "")

            case .punctuation(let p):
                output += String(p)
                printStatus(output: output, hint: "")

            case .candidates2(let cands):
                let hint = cands.prefix(10).map { "\($0.char)(\($0.secondKey))" }.joined(separator: "  ")
                printStatus(output: output, hint: hint)

            case .candidates3(let cands):
                let hint = cands.prefix(10).map { "\($0.char)(\($0.thirdKey))" }.joined(separator: "  ")
                printStatus(output: output, hint: hint)

            case .invalid:
                break
            }
        }

        restoreTerminal(originalTermios)
        print("\n\n最终输出: \(output)")
    }
}

func printStatus(output: String, hint: String) {
    // 上移2行覆盖
    print("\u{1B}[2A", terminator: "")
    print("\r已输入: \(output)\u{1B}[K")
    print("候选: \(hint)\u{1B}[K")
    fflush(stdout)
}
