import Foundation

public struct EncodingEntry: Codable, Hashable, Sendable {
    public let character: String
    public let code: String

    public init(character: String, code: String) {
        self.character = character
        self.code = code
    }
}

public struct EncodingTable: Sendable {
    public let entries: [EncodingEntry]
    public let encoding: [String: String]
    public let lookup: [String: String]
    public let frequencyRank: [String: Int]
    public let candidates2: [String: [(char: String, secondKey: Character)]]
    public let candidates3: [String: [(char: String, thirdKey: Character)]]

    public init(entries: [EncodingEntry]) {
        var encoding: [String: String] = [:]
        var lookup: [String: String] = [:]
        var candidates2: [String: [(char: String, secondKey: Character)]] = [:]
        var candidates3: [String: [(char: String, thirdKey: Character)]] = [:]

        for entry in entries {
            precondition(encoding.updateValue(entry.code, forKey: entry.character) == nil,
                         "Duplicate encoding character: \(entry.character)")
            precondition(lookup.updateValue(entry.character, forKey: entry.code) == nil,
                         "Duplicate encoding code: \(entry.code)")

            let keys = Array(entry.code)
            if keys.count == 2 {
                candidates2[String(keys[0]), default: []].append(
                    (char: entry.character, secondKey: keys[1])
                )
            } else if keys.count == 3 {
                candidates3[String(keys[0...1]), default: []].append(
                    (char: entry.character, thirdKey: keys[2])
                )
            } else {
                preconditionFailure("Invalid encoding code: \(entry.code)")
            }
        }

        self.entries = entries
        self.encoding = encoding
        self.lookup = lookup
        self.frequencyRank = Dictionary(
            uniqueKeysWithValues: entries.enumerated().map { ($0.element.character, $0.offset) }
        )
        self.candidates2 = candidates2
        self.candidates3 = candidates3
    }

    public func encodings(for text: String) -> [(character: String, code: String?)] {
        text.map { element in
            let character = String(element)
            return (character: character, code: encoding[character])
        }
    }

    public static func load() -> EncodingTable {
        guard let url = Bundle.module.url(forResource: "encoding_table", withExtension: "json") else {
            fatalError("Missing encoding_table.json")
        }

        do {
            let data = try Data(contentsOf: url)
            return EncodingTable(entries: try JSONDecoder().decode([EncodingEntry].self, from: data))
        } catch {
            fatalError("Failed to load encoding_table.json: \(error)")
        }
    }
}

public enum InputState: Equatable, Sendable {
    case initial
    case afterFirstKey(key1: Character)
    case afterControl(key1: Character, control: Character)
}

public enum InputResult: Sendable {
    case committed(String)
    case literal(String)
    case candidates2([(char: String, secondKey: Character)])
    case candidates3([(char: String, thirdKey: Character)])
    case cleared
}

public let BIM_CONTROLS: Set<Character> = [" ", ",", ".", ";", "'"]

public struct InputEngine: Sendable {
    public let table: EncodingTable
    public private(set) var state: InputState = .initial

    public var pendingKeys: String {
        switch state {
        case .initial:
            ""
        case .afterFirstKey(let key1):
            String(key1)
        case .afterControl(let key1, let control):
            String([key1, control])
        }
    }

    public init(table: EncodingTable) {
        self.table = table
    }

    public mutating func process(key: Character) -> InputResult {
        guard key.isLowercaseASCII || BIM_CONTROLS.contains(key) else {
            return finish(with: key)
        }

        switch state {
        case .initial:
            if key.isLowercaseASCII {
                state = .afterFirstKey(key1: key)
                return .candidates2(table.candidates2[String(key)] ?? [])
            }
            return .literal(String(key))

        case .afterFirstKey(let key1):
            if key.isLowercaseASCII {
                return finish(with: key, committed: table.lookup[String([key1, key])])
            }

            let prefix = String([key1, key])
            guard let candidates = table.candidates3[prefix], !candidates.isEmpty else {
                return finish(with: key)
            }
            state = .afterControl(key1: key1, control: key)
            return .candidates3(candidates)

        case .afterControl(let key1, let control):
            let character = key.isLowercaseASCII ? table.lookup[String([key1, control, key])] : nil
            return finish(with: key, committed: character)
        }
    }

    public mutating func deleteBackward() -> InputResult? {
        switch state {
        case .initial:
            return nil
        case .afterFirstKey:
            state = .initial
            return .cleared
        case .afterControl(let key1, _):
            state = .afterFirstKey(key1: key1)
            return .candidates2(table.candidates2[String(key1)] ?? [])
        }
    }

    public mutating func reset() {
        state = .initial
    }

    private mutating func finish(with key: Character, committed character: String? = nil) -> InputResult {
        let literal = pendingKeys + String(key)
        reset()
        return character.map(InputResult.committed) ?? .literal(literal)
    }
}

private extension Character {
    var isLowercaseASCII: Bool {
        guard unicodeScalars.count == 1, let value = unicodeScalars.first?.value else {
            return false
        }
        return (UnicodeScalar("a").value...UnicodeScalar("z").value).contains(value)
    }
}
