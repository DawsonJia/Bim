import Foundation
import Testing
@testable import BimEngine

private let productionPrior = PredictionPriorTable.load()
private let predictionProductionTable = EncodingTable.load()

@Test("The bundled prediction prior is sparse, encodable, and useful at cold start")
func predictionPriorResourceInvariants() {
    let contexts = productionPrior.contexts

    #expect(contexts.count == 25_533)
    #expect(contexts.values.reduce(0) { $0 + $1.count } == 387_989)
    #expect(contexts.keys.allSatisfy { (1...2).contains($0.count) })
    #expect(contexts.values.allSatisfy { !$0.isEmpty })
    #expect(contexts.values.flatMap { $0 }.allSatisfy {
        predictionProductionTable.encoding[$0.character] != nil && $0.weight > 0
    })

    #expect(contexts["我"]?.first?.character == "们")
    #expect(contexts["我们"]?.first?.character == "可")
    #expect(contexts["输入"]?.first?.character == "法")
    #expect(contexts["你好"]?.prefix(2).map(\.character) == ["啊", "吗"])
    #expect(contexts["晚风"] == nil)

    let predictions = PersonalLanguageModel().predictions(
        after: "我们",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        limit: 10
    )
    #expect(predictions.count == 10)
    #expect(predictions.allSatisfy { predictionProductionTable.encoding[$0.character] == $0.code })

    let initialHints = PersonalLanguageModel().predictions(
        after: "你",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        limit: 10
    )
    #expect(initialHints.prefix(5).map { "\($0.character) \($0.code)" } == [
        "的 de", "们 mf", "可 ke", "就 jq", "会 hv",
    ])

    let missingExactContext = PersonalLanguageModel().predictions(
        after: "晚风",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        limit: 10
    )
    #expect(missingExactContext.isEmpty)
    #expect(PersonalLanguageModel().predictions(
        after: "风",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        limit: 1
    ).first?.character == "险")

    #expect(contexts["我"]?.first { $0.character == "爱" }?.weight == 7_525)

    let firstKeyCandidates = predictionProductionTable.candidates2["a"] ?? []
    let firstKeyDomain = Set(firstKeyCandidates.map(\.char))
    let contextualHints = PersonalLanguageModel().predictions(
        after: "我",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        restrictedTo: firstKeyDomain,
        limit: 10
    )
    #expect(contextualHints.count == 10)
    #expect(contextualHints.prefix(4).map { "\($0.code) \($0.character)" } == [
        "ak 知", "ai 爱", "az 连", "aa 啊",
    ])

    let fallbackHints = PersonalLanguageModel().predictions(
        after: "龘",
        prior: productionPrior,
        encodingTable: predictionProductionTable,
        restrictedTo: firstKeyDomain,
        limit: 5
    )
    #expect(fallbackHints.map { "\($0.code) \($0.character)" } == [
        "ad 力", "af 量", "ag 利", "aj 政", "ak 知",
    ])
    #expect(PersonalLanguageModel().predictions(
        after: "龘",
        prior: productionPrior,
        encodingTable: predictionProductionTable
    ).isEmpty)
}

@Test("Personal evidence overtakes the injected cold-start prior")
func personalEvidenceOvertakesPrior() {
    let table = predictionTestTable()
    let prior = PredictionPriorTable(contexts: [
        "我": [
            .init(character: "要", weight: 100),
            .init(character: "们", weight: 1),
        ],
    ])
    var model = PersonalLanguageModel(configuration: .init(
        decayFactor: 0.99,
        priorStrength: 4
    ))

    #expect(model.predictions(after: "我", prior: prior, encodingTable: table).first?.character == "要")

    for _ in 0..<24 {
        model.learn(finalizedText: "们", after: "我")
    }

    let prediction = model.predictions(after: "我", prior: prior, encodingTable: table).first
    #expect(prediction?.character == "们")
    #expect(prediction?.code == "ab")
    #expect(prediction?.score ?? 0 > 0)
}

@Test("A generated context-to-candidates JSON file decodes directly as a prior")
func generatedPriorDecodes() throws {
    let json = #"{"contexts":{"我":[{"character":"们","weight":120},{"character":"要","weight":30}]}}"#
    let prior = try JSONDecoder().decode(
        PredictionPriorTable.self,
        from: Data(json.utf8)
    )
    let roundTrip = try JSONDecoder().decode(
        PredictionPriorTable.self,
        from: JSONEncoder().encode(prior)
    )

    let predictions = PersonalLanguageModel().predictions(
        after: "我",
        prior: prior,
        encodingTable: predictionTestTable()
    )

    #expect(predictions.map(\.character) == ["们", "要"])
    #expect(roundTrip.contexts == prior.contexts)
}

@Test("The longest reliable context does not mix in a shorter suffix")
func longestReliableContextWins() {
    let table = predictionTestTable()
    let prior = PredictionPriorTable(contexts: [
        "们": [.init(character: "要", weight: 1)],
        "我们": [.init(character: "好", weight: 1)],
    ])
    let model = PersonalLanguageModel()

    let predictions = model.predictions(
        after: "今天,我们",
        prior: prior,
        encodingTable: table
    )

    #expect(predictions.map(\.character) == ["好"])
    #expect(model.predictions(after: "们", prior: prior, encodingTable: table)
        .map(\.character) == ["要"])
    #expect(model.predictions(after: "我们,", prior: prior, encodingTable: table).isEmpty)
}

@Test("Two-character text never falls back to a one-character continuation")
func twoCharacterContextDoesNotFallBackToOneCharacter() {
    let table = predictionTestTable()
    let prior = PredictionPriorTable(contexts: [
        "们": [.init(character: "要", weight: 1)],
    ])
    var model = PersonalLanguageModel()

    #expect(model.predictions(after: "我们", prior: prior, encodingTable: table).isEmpty)

    model.learn(finalizedText: "要", after: "们")
    #expect(model.predictions(after: "我们", prior: prior, encodingTable: table).isEmpty)

    model.learn(finalizedText: "好", after: "我们")
    #expect(model.predictions(after: "我们", prior: prior, encodingTable: table)
        .map(\.character) == ["好"])
}

@Test("Personal learning keeps up to four characters of context")
func personalLearningUsesFourCharacterContext() {
    let table = predictionTestTable()
    var model = PersonalLanguageModel()

    model.learn(finalizedText: "好", after: "今天我们")

    #expect(model.snapshot.contexts.contains { $0.value == "今天我们" })
    #expect(model.predictions(after: "今天我们", encodingTable: table)
        .map(\.character) == ["好"])
    #expect(model.predictions(after: "昨天我们", encodingTable: table)
        .map(\.character) == ["好"])
}

@Test("Repeated new behavior replaces an old habit")
func recentBehaviorReplacesOldHabit() {
    let table = predictionTestTable()
    var model = PersonalLanguageModel(configuration: .init(decayFactor: 0.9))

    for _ in 0..<40 {
        model.learn(finalizedText: "们", after: "我")
    }
    #expect(model.predictions(after: "我", encodingTable: table).first?.character == "们")

    for _ in 0..<40 {
        model.learn(finalizedText: "要", after: "我")
    }
    #expect(model.predictions(after: "我", encodingTable: table).first?.character == "要")
}

@Test("Sparse storage enforces context and successor limits")
func storageIsBounded() {
    let table = predictionTestTable()
    var model = PersonalLanguageModel(configuration: .init(
        maximumContexts: 2,
        maximumSuccessorsPerContext: 2,
        decayFactor: 0.5
    ))

    model.learn(finalizedText: "甲", after: "我")
    model.learn(finalizedText: "乙", after: "你")
    model.learn(finalizedText: "丙", after: "他")

    #expect(model.contextCount == 2)
    #expect(model.predictions(after: "我", encodingTable: table).isEmpty)

    model.learn(finalizedText: "丁", after: "他")
    model.learn(finalizedText: "好", after: "他")

    #expect(model.transitionCount <= 4)
    #expect(model.snapshot.contexts.allSatisfy { $0.successors.count <= 2 })
    #expect(model.predictions(after: "他", encodingTable: table).map(\.character) == ["好", "丁"])
}

@Test("Non-Han text creates boundaries instead of learned transitions")
func nonHanTextIsNotLearned() {
    let table = predictionTestTable()
    var model = PersonalLanguageModel()

    model.learn(finalizedText: "我A们,你1好")
    #expect(model.isEmpty)

    model.learn(finalizedText: "我们A好")
    #expect(model.predictions(after: "我", encodingTable: table).first?.character == "们")
    #expect(model.predictions(after: "们", encodingTable: table).isEmpty)
}

@Test("Codable snapshots round-trip without storing configuration or raw sentences")
func snapshotRoundTrip() throws {
    let table = predictionTestTable()
    let configuration = PersonalLanguageModel.Configuration(decayFactor: 0.9)
    var original = PersonalLanguageModel(configuration: configuration)
    original.learn(finalizedText: "我们好")

    let data = try JSONEncoder().encode(original.snapshot)
    let snapshot = try JSONDecoder().decode(PersonalLanguageModel.Snapshot.self, from: data)
    let restored = PersonalLanguageModel(configuration: configuration, snapshot: snapshot)

    #expect(restored.snapshot == original.snapshot)
    #expect(
        restored.predictions(after: "我们", encodingTable: table)
            == original.predictions(after: "我们", encodingTable: table)
    )
    #expect(!String(decoding: data, as: UTF8.self).contains("我们好"))
}

@Test("Decay bounds weights and a saturated snapshot clock is rebased")
func weightsAndClockStayBounded() {
    let table = predictionTestTable()
    let configuration = PersonalLanguageModel.Configuration(decayFactor: 0.9)
    let saturated = PersonalLanguageModel.Snapshot(
        contexts: [
            .init(
                value: "我",
                successors: [.init(character: "们", weight: .greatestFiniteMagnitude)],
                lastUsed: .max
            ),
        ],
        clock: .max
    )
    var model = PersonalLanguageModel(configuration: configuration, snapshot: saturated)

    for _ in 0..<10_000 {
        model.learn(finalizedText: "们", after: "我")
    }

    let snapshot = model.snapshot
    let weight = snapshot.contexts.first?.successors.first?.weight ?? .infinity
    #expect(weight.isFinite)
    #expect(weight <= 10.000_001)
    #expect(snapshot.clock < .max)
    #expect(model.predictions(after: "我", encodingTable: table).first?.character == "们")
}

private func predictionTestTable() -> EncodingTable {
    EncodingTable(entries: [
        .init(character: "我", code: "aa"),
        .init(character: "们", code: "ab"),
        .init(character: "要", code: "ac"),
        .init(character: "好", code: "ad"),
        .init(character: "你", code: "ae"),
        .init(character: "他", code: "af"),
        .init(character: "甲", code: "ag"),
        .init(character: "乙", code: "ah"),
        .init(character: "丙", code: "ai"),
        .init(character: "丁", code: "aj"),
    ])
}
