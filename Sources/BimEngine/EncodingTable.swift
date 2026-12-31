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
    public static let controls: Set<Character> = [" ", ",", ".", ";", "'"]
    static let letters = (UInt8(ascii: "a")...UInt8(ascii: "z")).map { Character(UnicodeScalar($0)) }
    static let capacity = letters.count * letters.count * (1 + controls.count)

    private var characters: [String: Character] = [:]
    private var codes: [Character: String] = [:]
    private var usuallyReadAs: [Substring: [Entry]] = [:]
    private var alsoReadAs: [Substring: [Entry]] = [:]

    /// Reads Resources/table.txt: character, code and readings, both in order of frequency.
    public init(file: Data) {
        for line in String(decoding: file, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: "\t")
            let entry = Entry(character: Character(String(fields[0])), code: String(fields[1]))
            characters[entry.code] = entry.character
            codes[entry.character] = entry.code
            let readings = fields[2].split(separator: " ")
            usuallyReadAs[readings[0], default: []].append(entry)
            for reading in readings.dropFirst() { alsoReadAs[reading, default: []].append(entry) }
        }
        precondition(
            characters.count == Self.capacity && codes.count == Self.capacity,
            "the table must assign every code to a different character")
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
