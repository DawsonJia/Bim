import Foundation

/// The fixed one-to-one mapping between characters and codes.
///
/// A code is letter + letter or letter + control key + letter. Every such code is assigned, so the
/// last letter always completes a character and nothing needs to be confirmed.
public struct EncodingTable: Sendable {
    public struct Entry: Equatable, Sendable {
        public let character: Character
        public let code: String
    }

    /// They only add capacity. Which one a character got says nothing about it.
    public static let controls: Set<Character> = [" ", ",", ".", ";", "'", "/", "["]
    static let letters = (UInt8(ascii: "a")...UInt8(ascii: "z")).map { Character(UnicodeScalar($0)) }
    static let capacity = letters.count * letters.count * (1 + controls.count)

    private var characters: [String: Character] = [:]
    private var codes: [Character: String] = [:]
    private var usuallyReadAs: [Substring: [Entry]] = [:]
    private var alsoReadAs: [Substring: [Entry]] = [:]

    /// Reads Resources/table.txt: character, code and readings, both in order of frequency.
    public init?(file: Data) {
        for line in String(decoding: file, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, fields[0].unicodeScalars.count == 1,
                  let scalar = fields[0].unicodeScalars.first, scalar.properties.isUnifiedIdeograph,
                  Self.isCode(fields[1]) else { return nil }
            let readings = fields[2].split(separator: " ")
            guard let first = readings.first,
                  readings.allSatisfy({ $0.allSatisfy(\.isCodeLetter) }) else { return nil }

            let entry = Entry(character: Character(scalar), code: String(fields[1]))
            guard characters[entry.code] == nil, codes[entry.character] == nil else { return nil }
            characters[entry.code] = entry.character
            codes[entry.character] = entry.code
            usuallyReadAs[first, default: []].append(entry)
            for reading in readings.dropFirst() { alsoReadAs[reading, default: []].append(entry) }
        }
        // Each code is valid and unique, so a full table covers every possible keystroke sequence.
        guard characters.count == Self.capacity else { return nil }
    }

    private static func isCode(_ code: Substring) -> Bool {
        let keys = Array(code)
        guard keys.count == 2 || (keys.count == 3 && controls.contains(keys[1])) else { return false }
        return keys[0].isCodeLetter && keys[keys.count - 1].isCodeLetter
    }

    /// Nil while the code is incomplete.
    func character(for code: String) -> Character? {
        characters[code]
    }

    public func entry(for character: Character) -> Entry? {
        codes[character].map { Entry(character: character, code: $0) }
    }

    /// Last letter -> the character it completes.
    func completions(of code: String) -> [Character: Character] {
        var completions: [Character: Character] = [:]
        for letter in Self.letters { completions[letter] = characters[code + String(letter)] }
        return completions
    }

    /// Everything read this way in plain pinyin, most frequent first, rare readings last.
    func entries(readAs pinyin: String) -> [Entry] {
        usuallyReadAs[Substring(pinyin), default: []] + alsoReadAs[Substring(pinyin), default: []]
    }
}

extension Character {
    var isCodeLetter: Bool {
        asciiValue.map { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) } ?? false
    }
}
