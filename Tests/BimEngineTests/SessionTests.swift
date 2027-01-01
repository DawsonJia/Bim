@testable import BimEngine
import Testing

@Suite struct SessionTests {
    // MARK: Codes

    @Test func theLastLetterInsertsTheCharacter() {
        var typist = Typist()
        typist.type("d")
        #expect(typist.session.pending == "d")
        #expect(typist.document == "")
        typist.type("e")
        #expect(typist.session.pending == "")
        #expect(typist.document == "的")
    }

    @Test func aControlKeyExtendsTheCodeByOneLetter() {
        for control in EncodingTable.controls {
            var typist = Typist()
            typist.type("v\(control)")
            #expect(typist.session.pending == "v\(control)")
            #expect(typist.document == "")
            typist.type("j")
            #expect(typist.session.pending == "")
            #expect(typist.document == shippedTable.character(for: "v\(control)j").map(String.init))
        }
    }

    @Test func codesNeedNothingBetweenThem() {
        var typist = Typist()
        typist.write("我们今天去吃饭, 詹先生也去".filter { $0 > "\u{3400}" })
        #expect(typist.document == "我们今天去吃饭詹先生也去")
    }

    @Test func controlKeysAreOrdinaryKeysBetweenCodes() {
        #expect(Typist.result(of: "ta, ta. ta;ta'ta/ta[ta ") == "他, 他. 他;他'他/他[他 ")
        var typist = Typist()
        #expect(typist.session.press(.character(" ")) == Session.Response(isHandled: false))
    }

    @Test func anInterruptedCodeStaysAsTyped() {
        #expect(Typist.result(of: "h1") == "h1")
        #expect(Typist.result(of: "h;;") == "h;;")
        #expect(Typist.result(of: "h;3ta") == "h;3他")
        var typist = Typist()
        typist.type("h;")
        #expect(typist.session.press(.other) == Session.Response(insertion: "h;", isHandled: false))
        typist.type("h")
        #expect(typist.session.finish() == "h")
    }

    @Test func returnKeepsTheLettersAndIsUsedUp() {
        var typist = Typist()
        typist.type("ok"); typist.type("h")
        #expect(typist.session.press(.return) == Session.Response(insertion: "h", isHandled: true))
        #expect(typist.session.press(.return) == Session.Response(isHandled: false))
    }

    @Test func deleteTakesBackOneKeyThenReachesTheApp() {
        var typist = Typist()
        typist.type("tah;")
        typist.press(.delete)
        #expect(typist.session.pending == "h")
        typist.press(.delete)
        #expect(typist.session.pending == "")
        #expect(typist.document == "他")
        typist.press(.delete)
        #expect(typist.document == "")
    }

    @Test func escapeDropsAnIncompleteCode() {
        var typist = Typist()
        typist.type("h;")
        typist.press(.escape)
        #expect(typist.document + typist.session.pending == "")
        #expect(typist.session.press(.escape) == Session.Response(isHandled: false))
    }

    // MARK: Hints

    @Test func hintsShowWhatEachLastLetterCompletes() {
        var typist = Typist()
        typist.type("t")
        guard case .completions(let two) = typist.session.hint else { Issue.record("no hint"); return }
        #expect(two.count == 26)
        #expect(two["a"] == "他")
        typist.type(";")
        guard case .completions(let three) = typist.session.hint else { Issue.record("no hint"); return }
        #expect(three.count == 26)
        #expect(three["a"] == shippedTable.character(for: "t;a"))
    }

    @Test func hintsShowTheCodesOfLikelyNextCharacters() {
        var typist = Typist()
        #expect(typist.session.hint == nil)
        typist.write("吃")
        #expect(next(typist).contains(shippedTable.entry(for: "饭")!))
        typist.write("什")
        #expect(next(typist).first?.character == "么")
    }

    @Test func nextCharactersFollowTheTextOnlyWhileItIsKnown() {
        var typist = Typist()
        typist.write("什么")
        let afterBoth = next(typist)
        typist.press(.delete)
        #expect(next(typist).first?.character == "么")
        typist.write("么")
        #expect(next(typist) == afterBoth)
        typist.press(.other)
        #expect(typist.session.hint == nil)
        typist.write("什")
        typist.type(",")
        #expect(typist.session.hint == nil)
        typist.write("什")
        _ = typist.session.finish()
        #expect(typist.session.hint == nil)
    }

    private func next(_ typist: Typist) -> [EncodingTable.Entry] {
        if case .next(let entries) = typist.session.hint { entries } else { [] }
    }

    // MARK: Looking up codes

    @Test func lookingUpShowsCodesAndInsertsNothing() {
        var typist = Typist()
        typist.write("你")
        typist.toggleLookup()
        #expect(typist.session.hint == .lookup("", []))
        typist.type("zhan")
        #expect(typist.session.pending.isEmpty)
        #expect(typist.session.hint == .lookup("zhan", shippedTable.entries(readAs: "zhan")))
        typist.press(.delete)
        typist.press(.delete)
        #expect(typist.session.hint == .lookup("zh", []))
        typist.press(.escape)
        #expect(!typist.session.isLookingUp)
        typist.write("詹")
        #expect(typist.document == "你詹")
    }

    @Test(arguments: [Session.Key.return, .escape, .character(" "), .character("1"), .delete])
    func anyKeyButALetterEndsTheLookup(key: Session.Key) {
        var typist = Typist()
        typist.toggleLookup()
        typist.type("a")
        if key == .delete { typist.press(.delete) }
        typist.press(key)
        #expect(!typist.session.isLookingUp)
        #expect(typist.document + typist.session.pending == "")
    }

    @Test func theShortcutEndsTheLookupToo() {
        var typist = Typist()
        typist.type("h")
        typist.toggleLookup()
        #expect(typist.document == "h")
        typist.type("zhan")
        typist.toggleLookup()
        #expect(!typist.session.isLookingUp)
        #expect(typist.document + typist.session.pending == "h")
    }

    @Test func leavingTheFieldEndsTheLookupWithoutATrace() {
        var typist = Typist()
        typist.toggleLookup()
        typist.type("zhan")
        #expect(typist.session.finish() == "")
        #expect(!typist.session.isLookingUp)
        typist.toggleLookup()
        typist.type("zhan")
        #expect(typist.session.press(.other) == Session.Response(isHandled: false))
    }

    // MARK: Punctuation and digits

    @Test func halfWidthPunctuationIsLeftToTheApp() {
        #expect(Typist.result(of: "ta, ta.") == "他, 他.")
        var session = Typist().session
        #expect(session.press(.character(",")) == Session.Response(isHandled: false))
    }

    @Test func fullWidthPunctuation() {
        #expect(Typist.result(of: "ta,ta.\"ta\"\"ta\"", fullWidth: true) == "他，他。“他”“他”")
        #expect(Typist.result(of: "h,,", fullWidth: true) == "h,，")
        #expect(Typist.result(of: "ta[l/uta]", fullWidth: true) == "他【璐他】")
    }

    @Test func numbersKeepTheirPunctuation() {
        #expect(Typist.result(of: "3.14, 12:30.", fullWidth: true) == "3.14, 12:30.")
    }

    @Test(arguments: ["\"", "'"])
    func backspaceRestoresBothSidesOfAQuote(quote: String) {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type(quote)
        typist.press(.delete)
        typist.type(quote + "ta" + quote)
        typist.press(.delete)
        typist.type(quote)
        #expect(typist.document == (quote == "\"" ? "“他”" : "‘他’"))
    }

    @Test func editingACodeDoesNotChangeThePrecedingDigit() {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("3h;")
        typist.press(.delete)
        typist.press(.delete)
        typist.type(".14h")
        typist.press(.escape)
        typist.type(", 12h;")
        typist.press(.return)
        typist.type(":")
        #expect(typist.document == "3.14, 12h;：")
    }

    @Test func backspaceRestoresTheDigitBeforeADeletedCharacter() {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("129")
        typist.press(.delete)
        typist.type(":30ta")
        typist.press(.delete)
        typist.type(".")
        #expect(typist.document == "12:30.")
    }

    @Test(arguments: 0...6)
    func correctingWordsInsideAQuotationKeepsItOpen(deletions: Int) {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("\"")
        typist.write("我们今天去吃")
        for _ in 0..<deletions { typist.press(.delete) }
        typist.write("好")
        typist.type("\"")
        #expect(typist.document == "“" + "我们今天去吃".dropLast(deletions) + "好”")
    }

    @Test func aShortcutKeepsTheQuotationOpenButNotTheDigit() {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("\"ta3")
        typist.press(.shortcut(mayEdit: true))
        typist.press(.delete)
        typist.press(.delete)
        typist.type(".\"")
        #expect(typist.document == "“。”")
        typist.type("\"ta3")
        typist.press(.shortcut(mayEdit: true))
        typist.type(".")
        typist.press(.escape)
        typist.type("\"")
        #expect(typist.document == "“。”“他3。”")
    }

    @Test(arguments: [Session.Key.shortcut(mayEdit: false), .escape])
    func aKeyThatLeavesTheTextAloneLetsBackspaceReopenAQuotation(key: Session.Key) {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("\"ta\"")
        typist.press(key)
        typist.press(.delete)
        typist.type("hc\"")
        #expect(typist.document == "“他好”")
    }

    @Test(arguments: [Session.Key.other, .return])
    func movingTheCaretForgetsTheQuotation(key: Session.Key) {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("\"ta")
        typist.press(key)
        typist.type("\"")
        #expect(typist.document.last == "“")
    }

    @Test func aShortcutEndsWhatIsPendingAndReachesTheApp() {
        var typist = Typist()
        typist.type("h")
        #expect(typist.session.press(.shortcut(mayEdit: true)) == Session.Response(insertion: "h", isHandled: false))
        typist.toggleLookup()
        typist.type("zhan")
        #expect(typist.session.press(.shortcut(mayEdit: true)) == Session.Response(isHandled: false))
        #expect(!typist.session.isLookingUp)
    }

    @Test func punctuationTracksDocumentCharactersAcrossTwoBackspaces() {
        var typist = Typist()
        typist.session.usesFullWidthPunctuation = true
        typist.type("3ta\"")
        typist.press(.delete)
        typist.press(.delete)
        typist.type(".14\"")
        #expect(typist.document == "3.14“")
        typist.press(.other)
        typist.type(".\"")
        #expect(typist.document == "3.14“。“")
    }

    // MARK: English

    @Test func aCapitalLetterStartsAnEnglishWord() {
        #expect(Typist.result(of: "ta Swift ta") == "他 Swift 他")
        #expect(Typist.result(of: "Node.js ta") == "Node.js 他")
        #expect(Typist.result(of: "OK,ta", fullWidth: true) == "OK，他")
    }

    @Test func deletingTheWholeEnglishWordReturnsToChinese() {
        var typist = Typist()
        typist.type("Sw")
        typist.press(.delete)
        typist.type("o")
        #expect(typist.document == "So")
        typist.press(.delete)
        typist.press(.delete)
        typist.type("ni")
        #expect(typist.document == "你")
        typist.press(.delete)
        typist.toggleLatin()
        typist.type("Ok")
        for _ in 0..<2 { typist.press(.delete) }
        typist.type("ni")
        #expect(typist.document == "ni")
    }

    @Test func togglingKeepsWhatIsPending() {
        var typist = Typist()
        typist.type("tah")
        typist.toggleLatin()
        #expect(typist.session.isLatin)
        typist.type(" git commit; ")
        #expect(typist.document == "他h git commit; ")
        typist.toggleLatin()
        typist.type("ta")
        #expect(typist.document == "他h git commit; 他")
    }

    @Test func togglingInsideAnEnglishWordReturnsToChinese() {
        var typist = Typist()
        typist.type("OK")
        typist.toggleLatin()
        typist.type("de")
        #expect(typist.document == "OK的")
    }

    @Test func leavingTheFieldEndsAnEnglishWordButNotEnglishMode() {
        var session = Typist().session
        _ = session.press(.character("O"))
        _ = session.finish()
        #expect(!session.isLatin)
        _ = session.toggleLatin()
        _ = session.finish()
        #expect(session.isLatin)
    }
}
