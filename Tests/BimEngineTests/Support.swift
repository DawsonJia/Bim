@testable import BimEngine
import Foundation

private func resource(_ name: String) -> Data {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try! Data(contentsOf: root.appending(path: "Resources/\(name)"))
}

// The data that ships, so tests describe what a user really gets.
let tableFile = resource("table.txt")
let shippedTable = EncodingTable(file: tableFile)!
let shippedNextCharacters = NextCharacters(file: resource("next.txt"))

/// A text field that applies what the session decides, the way an app does.
struct Typist {
    var session = Session(table: shippedTable, nextCharacters: shippedNextCharacters)
    private(set) var document = ""

    mutating func press(_ key: Session.Key) {
        let response = session.press(key)
        document += response.insertion
        guard !response.isHandled else { return }
        switch key {
        case .character(let character): document.append(character)
        case .delete: _ = document.popLast()
        case .return: document += "\n"
        case .escape, .shortcut, .other: break
        }
    }

    mutating func type(_ keys: String) {
        keys.forEach { press(.character($0)) }
    }

    /// Types characters by their codes.
    mutating func write(_ text: String) {
        text.forEach { type(shippedTable.entry(for: $0)!.code) }
    }

    mutating func toggleLatin() { document += session.toggleLatin() }
    mutating func toggleLookup() { document += session.toggleLookup() }

    static func result(of keys: String, fullWidth: Bool = false) -> String {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = fullWidth
        typist.type(keys)
        return typist.document + typist.session.pending
    }
}
