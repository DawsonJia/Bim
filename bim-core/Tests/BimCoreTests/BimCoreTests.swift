import Testing
@testable import BimEngine

private let productionTable = EncodingTable.load()

@Test("The canonical resource obeys every allocation invariant")
func encodingResourceInvariants() {
    let entries = productionTable.entries
    let characters = entries.map(\.character)
    let codes = entries.map(\.code)
    let twoKeyCount = codes.count { $0.count == 2 }
    let threeKeyCount = codes.count { $0.count == 3 }
    let twoKeyCapacity = 26 * 26
    let threeKeyCapacity = 26 * 5 * 26
    let totalCapacity = twoKeyCapacity + threeKeyCapacity

    #expect(totalCapacity == 4056)
    #expect(entries.count == totalCapacity)
    #expect(Set(characters).count == totalCapacity)
    #expect(Set(codes).count == totalCapacity)
    #expect(characters.allSatisfy(isSingleHan))
    #expect(codes.allSatisfy(isValidCode))
    #expect(twoKeyCount == twoKeyCapacity)
    #expect(threeKeyCount == threeKeyCapacity)

    for entry in entries {
        #expect(productionTable.encoding[entry.character] == entry.code)
        #expect(productionTable.lookup[entry.code] == entry.character)
    }
}

@Test("A valid semantic anchor cannot be reused for an unrelated character")
func semanticAnchorIsReserved() {
    #expect(productionTable.lookup["ha"] == "哈")
    #expect(productionTable.lookup["he"] == "和")
    #expect(productionTable.encoding["合"] == "hi")
}

@Test("The resource stays in source frequency order")
func frequencyOrderIsCanonical() {
    #expect(productionTable.entries.prefix(12).map(\.character) == [
        "的", "一", "是", "不", "人", "在", "有", "了", "中", "大", "国", "和",
    ])

    let rank = Dictionary(
        uniqueKeysWithValues: productionTable.entries.enumerated().map {
            ($0.element.character, $0.offset)
        }
    )
    for candidates in productionTable.candidates2.values {
        let ranks = candidates.compactMap { rank[$0.char] }
        #expect(ranks == ranks.sorted())
    }
    for candidates in productionTable.candidates3.values {
        let ranks = candidates.compactMap { rank[$0.char] }
        #expect(ranks == ranks.sorted())
    }
}

@Test("The CCL top 4056 includes 詹")
func cclFrequencyCoverage() {
    #expect(productionTable.entries.firstIndex { $0.character == "詹" } == 2_594)
    #expect(productionTable.encoding["詹"] == "v n")
}

@Test("u is the primary slot and v the secondary slot for ju, qu, and xu")
func pairedUmlautSlots() {
    #expect(productionTable.lookup["ju"] == "据")
    #expect(productionTable.lookup["jv"] == "具")
    #expect(productionTable.lookup["qu"] == "去")
    #expect(productionTable.lookup["qv"] == "区")
    #expect(productionTable.lookup["xu"] == "需")
    #expect(productionTable.lookup["xv"] == "许")
}

@Test("Candidate hints preserve frequency rather than key order")
func candidateFrequencyOrder() {
    let table = testTable()

    #expect(table.candidates2["a"]?.map(\.char) == ["甲", "乙"])
    #expect(table.candidates3["a'"]?.map(\.char) == ["丙", "丁"])
}

@Test("Character lookup preserves input order and unsupported characters")
func characterLookup() {
    let results = testTable().encodings(for: "甲外丙乙")

    #expect(results.map(\.character) == ["甲", "外", "丙", "乙"])
    #expect(results.map(\.code) == ["az", nil, "a'z", "aa"])
    #expect(testTable().encodings(for: "").isEmpty)
}

@Test("Production candidate hints expose the actual next key")
func productionCandidateKeys() {
    #expect(productionTable.candidates2["d"]?.prefix(5).map { "\($0.secondKey) -> \($0.char)" } == [
        "e -> 的", "a -> 大", "c -> 到", "i -> 地", "v -> 对",
    ])
}

@Test("Two-key and three-key sequences commit and return to initial")
func stateMachineCommits() {
    var engine = InputEngine(table: testTable())

    guard case .candidates2(let twoKeyCandidates) = engine.process(key: "a") else {
        Issue.record("First key did not start two-key composition")
        return
    }
    #expect(twoKeyCandidates.map(\.char) == ["甲", "乙"])
    #expect(engine.pendingKeys == "a")
    guard case .committed("乙") = engine.process(key: "a") else {
        Issue.record("Two-key code did not commit")
        return
    }
    #expect(engine.state == .initial)
    #expect(engine.pendingKeys.isEmpty)

    _ = engine.process(key: "a")
    guard case .candidates3(let threeKeyCandidates) = engine.process(key: "'") else {
        Issue.record("Control key did not start three-key composition")
        return
    }
    #expect(threeKeyCandidates.map(\.char) == ["丙", "丁"])
    #expect(engine.pendingKeys == "a'")
    guard case .committed("丁") = engine.process(key: "a") else {
        Issue.record("Three-key code did not commit")
        return
    }
    #expect(engine.state == .initial)
}

@Test("Only lowercase ASCII and bim controls enter the state machine")
func literalFallbackAlwaysResets() {
    var engine = InputEngine(table: testTable())

    _ = engine.process(key: "a")
    #expect(engine.process(key: "A").literal == "aA")
    #expect(engine.state == .initial)

    _ = engine.process(key: "a")
    #expect(engine.process(key: "é").literal == "aé")
    #expect(engine.state == .initial)

    _ = engine.process(key: "a")
    _ = engine.process(key: "'")
    #expect(engine.process(key: ",").literal == "a',")
    #expect(engine.state == .initial)

    _ = engine.process(key: "d")
    #expect(engine.process(key: "1").literal == "d1")
    #expect(engine.state == .initial)
    _ = engine.process(key: "e")
    #expect(engine.pendingKeys == "e")
}

@Test("Initial controls and missing codes return exact literal text")
func literalControlsAndMissingCodes() {
    var engine = InputEngine(table: testTable())

    #expect(engine.process(key: " ").literal == " ")
    #expect(engine.state == .initial)

    _ = engine.process(key: "a")
    #expect(engine.process(key: "b").literal == "ab")
    #expect(engine.state == .initial)

    _ = engine.process(key: "a")
    _ = engine.process(key: "'")
    #expect(engine.process(key: "b").literal == "a'b")
    #expect(engine.state == .initial)

    _ = engine.process(key: "b")
    #expect(engine.process(key: " ").literal == "b ")
    #expect(engine.state == .initial)
}

@Test("Backspace removes one composition layer without touching committed text")
func stateAwareDeleteBackward() {
    var engine = InputEngine(table: testTable())

    #expect(engine.deleteBackward() == nil)

    _ = engine.process(key: "a")
    guard case .cleared? = engine.deleteBackward() else {
        Issue.record("Deleting the first key did not clear composition")
        return
    }
    #expect(engine.state == .initial)

    _ = engine.process(key: "a")
    _ = engine.process(key: "'")
    guard case .candidates2(let candidates)? = engine.deleteBackward() else {
        Issue.record("Deleting the control did not return to first-key candidates")
        return
    }
    #expect(candidates.map(\.char) == ["甲", "乙"])
    #expect(engine.pendingKeys == "a")

    guard case .cleared? = engine.deleteBackward() else {
        Issue.record("Deleting the remaining first key did not clear composition")
        return
    }
    #expect(engine.state == .initial)
}

private func testTable() -> EncodingTable {
    EncodingTable(entries: [
        EncodingEntry(character: "甲", code: "az"),
        EncodingEntry(character: "乙", code: "aa"),
        EncodingEntry(character: "丙", code: "a'z"),
        EncodingEntry(character: "丁", code: "a'a"),
    ])
}

private func isSingleHan(_ character: String) -> Bool {
    guard character.unicodeScalars.count == 1, let value = character.unicodeScalars.first?.value else {
        return false
    }
    return (0x3400...0x4dbf).contains(value)
        || (0x4e00...0x9fff).contains(value)
        || (0xf900...0xfaff).contains(value)
        || (0x20000...0x323af).contains(value)
}

private func isValidCode(_ code: String) -> Bool {
    let keys = Array(code)
    if keys.count == 2 {
        return keys.allSatisfy(\.isLowercaseASCII)
    }
    return keys.count == 3
        && keys[0].isLowercaseASCII
        && BIM_CONTROLS.contains(keys[1])
        && keys[2].isLowercaseASCII
}

private extension Character {
    var isLowercaseASCII: Bool {
        guard unicodeScalars.count == 1, let value = unicodeScalars.first?.value else {
            return false
        }
        return (UnicodeScalar("a").value...UnicodeScalar("z").value).contains(value)
    }
}

private extension InputResult {
    var literal: String? {
        guard case .literal(let text) = self else { return nil }
        return text
    }
}
