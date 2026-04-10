import Foundation

// MARK: - 编码表

public struct EncodingTable: Sendable {
    public let lookup: [String: String]
    public let candidates2: [String: [(char: String, secondKey: String)]]
    public let candidates3: [String: [(char: String, thirdKey: String)]]

    public static func load() -> EncodingTable {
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
                let k1 = String(chars[0])
                let ctrl = String(chars[1])
                let k3 = String(chars[2])
                candidates3[k1 + ctrl, default: []].append((char: char, thirdKey: k3))
            }
        }

        for key in candidates2.keys { candidates2[key]?.sort { $0.secondKey < $1.secondKey } }
        for key in candidates3.keys { candidates3[key]?.sort { $0.thirdKey < $1.thirdKey } }

        return EncodingTable(lookup: lookup, candidates2: candidates2, candidates3: candidates3)
    }
}

// MARK: - 状态机

public enum InputState: Sendable {
    case initial
    case afterFirstKey(key1: Character)
    case afterControl(key1: Character, control: Character)
}

public enum InputResult: Sendable {
    case committed(String)
    case punctuation(Character)
    case candidates2([(char: String, secondKey: String)])
    case candidates3([(char: String, thirdKey: String)])
    case invalid
}

public let BIM_CONTROLS: Set<Character> = [" ", ",", ".", ";", "'"]

public struct InputEngine: Sendable {
    public let table: EncodingTable
    public private(set) var state: InputState = .initial

    public init(table: EncodingTable) {
        self.table = table
    }

    public mutating func process(key: Character) -> InputResult {
        switch state {
        case .initial:
            if key.isLetter {
                state = .afterFirstKey(key1: key)
                return .candidates2(table.candidates2[String(key)] ?? [])
            } else if BIM_CONTROLS.contains(key) {
                return .punctuation(key)
            }
            return .invalid

        case .afterFirstKey(let key1):
            if key.isLetter {
                state = .initial
                if let char = table.lookup[String(key1) + String(key)] { return .committed(char) }
                return .invalid
            } else if BIM_CONTROLS.contains(key) {
                state = .afterControl(key1: key1, control: key)
                return .candidates3(table.candidates3[String(key1) + String(key)] ?? [])
            }
            return .invalid

        case .afterControl(let key1, let control):
            if key.isLetter {
                state = .initial
                if let char = table.lookup[String(key1) + String(control) + String(key)] { return .committed(char) }
                return .invalid
            }
            return .invalid
        }
    }

    public mutating func reset() {
        state = .initial
    }
}
