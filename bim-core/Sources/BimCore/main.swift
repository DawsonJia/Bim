import Foundation
import BimEngine

// 禁用终端回显，逐字符读取
func enableRawMode() -> termios {
    var raw = termios()
    tcgetattr(STDIN_FILENO, &raw)
    var t = raw
    t.c_lflag &= ~tcflag_t(ICANON | ECHO)
    t.c_cc.4 = 1   // VMIN
    t.c_cc.5 = 0   // VTIME
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
    return raw
}

func restoreTerminal(_ original: termios) {
    var t = original
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
}

func readChar() -> Character? {
    var buf: UInt8 = 0
    return read(STDIN_FILENO, &buf, 1) == 1 ? Character(UnicodeScalar(buf)) : nil
}

func printStatus(output: String, hint: String) {
    print("\u{1B}[2A", terminator: "")
    print("\r已输入: \(output)\u{1B}[K")
    print("候选: \(hint)\u{1B}[K")
    fflush(stdout)
}

let table = EncodingTable.load()
var engine = InputEngine(table: table)
var output = ""

print("bim CLI — 开始输入（ESC 重置，Ctrl+C 退出）")
print("候选: —")

let originalTermios = enableRawMode()

while true {
    guard let key = readChar() else { break }
    if key == "\u{03}" { break }
    if key == "\u{1B}" { engine.reset(); printStatus(output: output, hint: "已重置"); continue }
    if key == "\u{7F}" {
        engine.reset()
        if !output.isEmpty { output.removeLast() }
        printStatus(output: output, hint: "")
        continue
    }

    switch engine.process(key: key) {
    case .committed(let char):
        output += char; printStatus(output: output, hint: "")
    case .punctuation(let p):
        output += String(p); printStatus(output: output, hint: "")
    case .candidates2(let c):
        printStatus(output: output, hint: c.prefix(10).map { "\($0.char)(\($0.secondKey))" }.joined(separator: "  "))
    case .candidates3(let c):
        printStatus(output: output, hint: c.prefix(10).map { "\($0.char)(\($0.thirdKey))" }.joined(separator: "  "))
    case .invalid:
        break
    }
}

restoreTerminal(originalTermios)
print("\n\n最终输出: \(output)")
