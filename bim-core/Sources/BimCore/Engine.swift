import Foundation

// MARK: - 编码表

struct EncodingTable {
    let lookup: [String: String]
    // 首键 → [(char, 第二键)]，用于2键候选提示
    let candidates2: [String: [(char: String, secondKey: String)]]
    // (首键, 控制符) → [(char, 第三键)]，用于3键候选提示
    let candidates3: [String: [(char: String, thirdKey: String)]]

    static func load() -> EncodingTable {
        guard let url = Bundle.module.url(forResource: "encoding_table", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lookup = json["lookup"] as? [String: String]
        else {
            fatalError("Failed to load encoding_table.json")
        }

        var candidates2: [String: [(char: String, secondKey: String)]] = [:]
        var candidates3: [String: [(char: String, thirdKey: String)]] = [:]

        for (keys, char) in lookup {
            let chars = Array(keys)
            if chars.count == 2 {
                let k1 = String(chars[0])
                let k2 = String(chars[1])
                candidates2[k1, default: []].append((char: char, secondKey: k2))
            } else if chars.count == 3 {
                // 3键：k1 + control + k3
                let k1 = String(chars[0])
                let ctrl = String(chars[1])
                let k3 = String(chars[2])
                let index = k1 + ctrl
                candidates3[index, default: []].append((char: char, thirdKey: k3))
            }
        }

        for key in candidates2.keys { candidates2[key]?.sort { $0.secondKey < $1.secondKey } }
        for key in candidates3.keys { candidates3[key]?.sort { $0.thirdKey < $1.thirdKey } }

        return EncodingTable(lookup: lookup, candidates2: candidates2, candidates3: candidates3)
    }
}

// MARK: - 状态机

enum InputState {
    case initial
    case afterFirstKey(key1: Character)
    case afterControl(key1: Character, control: Character)
}

enum InputResult {
    case committed(String)
    case punctuation(Character)
    case candidates2([(char: String, secondKey: String)])
    case candidates3([(char: String, thirdKey: String)])
    case invalid
}

let BIM_CONTROLS: Set<Character> = [" ", ",", ".", ";", "'"]

struct BimEngine {
    let table: EncodingTable
    private(set) var state: InputState = .initial

    mutating func process(key: Character) -> InputResult {
        switch state {

        case .initial:
            if key.isLetter {
                state = .afterFirstKey(key1: key)
                let cands = table.candidates2[String(key)] ?? []
                return .candidates2(cands)
            } else if BIM_CONTROLS.contains(key) {
                return .punctuation(key)
            }
            return .invalid

        case .afterFirstKey(let key1):
            if key.isLetter {
                let keys = String(key1) + String(key)
                state = .initial
                if let char = table.lookup[keys] {
                    return .committed(char)
                }
                return .invalid
            } else if BIM_CONTROLS.contains(key) {
                state = .afterControl(key1: key1, control: key)
                let index = String(key1) + String(key)
                let cands = table.candidates3[index] ?? []
                return .candidates3(cands)
            }
            return .invalid

        case .afterControl(let key1, let control):
            if key.isLetter {
                let keys = String(key1) + String(control) + String(key)
                state = .initial
                if let char = table.lookup[keys] {
                    return .committed(char)
                }
                return .invalid
            }
            return .invalid
        }
    }

    mutating func reset() {
        state = .initial
    }
}
