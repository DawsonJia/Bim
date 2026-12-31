@testable import BimEngine
import Foundation
import Testing

@Suite struct EncodingTableTests {
    private let rows = String(decoding: tableFile, as: UTF8.self).split(separator: "\n")
        .map { $0.split(separator: "\t").map(String.init) }

    @Test func everyCodeOfTheGrammarHasItsOwnCharacter() {
        var codes: Set<String> = []
        for first in EncodingTable.letters {
            for last in EncodingTable.letters {
                codes.insert("\(first)\(last)")
                for control in EncodingTable.controls { codes.insert("\(first)\(control)\(last)") }
            }
        }
        #expect(codes.count == 4056)
        #expect(Set(rows.map { $0[1] }) == codes)
        #expect(Set(rows.map { $0[0] }).count == 4056)
        #expect(codes.allSatisfy { shippedTable.entry(for: shippedTable.character(for: $0)!)?.code == $0 })
    }

    @Test(arguments: [
        "你\tn1\tni", "你\tNi\tni", "你\tn/i\tni", "你\tn\tni", "你\tn;;i\tni",
        "你\tde\tni", "的\tni\tni", "你我\tni\tni", "你\tni\t", "你\tni", "",
    ])
    func rejectsInvalidRowsEvenWhenTheTableLooksFull(replacement: String) {
        let text = String(decoding: tableFile, as: UTF8.self)
            .replacingOccurrences(of: "你\tni\tni\n", with: replacement + "\n")
        #expect(EncodingTable(file: Data(text.utf8)) == nil)
    }

    @Test func rejectsAnExtraDuplicateRow() {
        #expect(EncodingTable(file: tableFile + Data("你\tni\tni\n".utf8)) == nil)
    }

    @Test(arguments: [false, true])
    func everyCodeCommitsOnItsLastKey(fullWidth: Bool) {
        var session = Session(table: shippedTable, nextCharacters: shippedNextCharacters)
        session.usesFullWidthPunctuation = fullWidth
        for row in rows {
            let code = row[1]
            for (index, key) in code.enumerated() {
                let response = session.press(.character(key))
                let expected = index + 1 == code.count ? row[0] : ""
                guard response.isHandled, response.insertion == expected else {
                    Issue.record("Unexpected response for \(code) at key \(index + 1): \(response)")
                    return
                }
            }
        }
        #expect(session.pending.isEmpty)
    }

    @Test func aTwoKeyCodeThatSpellsASyllableIsReadThatWay() {
        for (code, reading) in [
            ("de", "de"), ("ha", "ha"), ("he", "he"), ("vj", "zhan"), ("uh", "shang"), ("ah", "ang"), ("er", "er"),
            ("ju", "ju"), ("jv", "ju"), ("qu", "qu"), ("qv", "qu"), ("xu", "xu"), ("xv", "xu"),
        ] {
            let row = rows.first { $0[1] == code }!
            #expect(row[2].split(separator: " ").first.map(String.init) == reading, "\(code) is \(row[0])")
        }
    }

    @Test func aSyllableGoesToItsMostFrequentCharacter() {
        #expect(shippedTable.character(for: "ta") == "他")
        #expect(shippedTable.character(for: "ui") == "是")
        #expect(shippedTable.character(for: "vj") == "站")
    }

    @Test func onlySyllablesKeepTwoKeysFromMoreFrequentCharacters() {
        let firstLong = rows.firstIndex { $0[1].count == 3 }!
        #expect(firstLong > 400)
        for row in rows[firstLong...] where row[1].count == 2 {
            let reading = row[2].split(separator: " ")[0]
            let rivals = rows[..<firstLong].filter { $0[2].split(separator: " ")[0] == reading }
            #expect(rivals.isEmpty, "\(row[0]) should not have two keys")
        }
    }

    @Test func looksUpEveryHomophoneByPinyin() {
        let zhan = shippedTable.entries(readAs: "zhan")
        #expect(zhan.first?.character == "站")
        #expect(zhan.contains { $0.character == "詹" && $0.code == shippedTable.entry(for: "詹")?.code })
        #expect(shippedTable.entries(readAs: "hang").contains { $0.character == "行" })
        #expect(shippedTable.entries(readAs: "xing").contains { $0.character == "行" })
        #expect(shippedTable.entries(readAs: "zh").isEmpty)
        let yi = shippedTable.entries(readAs: "yi").map(\.character)
        #expect(yi.firstIndex(of: "蛇")! > yi.firstIndex(of: "漪")!)
    }
}
