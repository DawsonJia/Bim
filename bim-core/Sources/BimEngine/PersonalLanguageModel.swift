import Foundation

public struct PredictionPriorTable: Codable, Sendable {
    public struct Candidate: Codable, Equatable, Sendable {
        public let character: String
        public let weight: Double

        public init(character: String, weight: Double) {
            self.character = character
            self.weight = weight
        }
    }

    public static let empty = PredictionPriorTable()

    public let contexts: [String: [Candidate]]

    public init(contexts: [String: [Candidate]] = [:]) {
        self.contexts = Self.normalized(contexts)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(contexts: try container.decode([String: [Candidate]].self, forKey: .contexts))
    }

    public static func load() -> PredictionPriorTable {
        guard let url = Bundle.module.url(forResource: "prediction_priors", withExtension: "json") else {
            fatalError("Missing prediction_priors.json")
        }

        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(PredictionPriorTable.self, from: data)
        } catch {
            fatalError("Failed to load prediction_priors.json: \(error)")
        }
    }

    private enum CodingKeys: String, CodingKey {
        case contexts
    }

    private static func normalized(_ contexts: [String: [Candidate]]) -> [String: [Candidate]] {
        var result: [String: [Candidate]] = [:]
        for (context, candidates) in contexts where context.isHanContext {
            var weights: [String: Double] = [:]
            for candidate in candidates
            where candidate.character.isSingleHan && candidate.weight.isFinite && candidate.weight > 0 {
                weights[candidate.character, default: 0] += candidate.weight
            }
            if !weights.isEmpty {
                result[context] = weights.map(Candidate.init(character:weight:)).sorted {
                    $0.weight == $1.weight
                        ? $0.character < $1.character
                        : $0.weight > $1.weight
                }
            }
        }
        return result
    }
}

public struct NextCharacterPrediction: Equatable, Sendable {
    public let character: String
    public let code: String
    public let score: Double

    public init(character: String, code: String, score: Double) {
        self.character = character
        self.code = code
        self.score = score
    }
}

public struct PersonalLanguageModel: Sendable {
    public static let maximumContextLength = 4

    public struct Configuration: Equatable, Sendable {
        public let maximumContexts: Int
        public let maximumSuccessorsPerContext: Int
        public let decayFactor: Double
        public let pruningThreshold: Double
        public let priorStrength: Double

        public init(
            maximumContexts: Int = 4_096,
            maximumSuccessorsPerContext: Int = 16,
            decayFactor: Double = 0.995,
            pruningThreshold: Double = 0.001,
            priorStrength: Double = 8
        ) {
            precondition(maximumContexts > 0)
            precondition(maximumSuccessorsPerContext > 0)
            precondition(decayFactor.isFinite && decayFactor > 0 && decayFactor < 1)
            precondition(pruningThreshold.isFinite && pruningThreshold >= 0 && pruningThreshold < 1)
            precondition(priorStrength.isFinite && priorStrength > 0)

            self.maximumContexts = maximumContexts
            self.maximumSuccessorsPerContext = maximumSuccessorsPerContext
            self.decayFactor = decayFactor
            self.pruningThreshold = pruningThreshold
            self.priorStrength = priorStrength
        }
    }

    public struct Snapshot: Codable, Equatable, Sendable {
        public struct Context: Codable, Equatable, Sendable {
            public struct Successor: Codable, Equatable, Sendable {
                public let character: String
                public let weight: Double

                public init(character: String, weight: Double) {
                    self.character = character
                    self.weight = weight
                }
            }

            public let value: String
            public let successors: [Successor]
            public let lastUsed: UInt64

            public init(value: String, successors: [Successor], lastUsed: UInt64) {
                self.value = value
                self.successors = successors
                self.lastUsed = lastUsed
            }
        }

        public let contexts: [Context]
        public let clock: UInt64

        public init(contexts: [Context] = [], clock: UInt64 = 0) {
            self.contexts = contexts
            self.clock = clock
        }

        public var transitionCount: Int {
            contexts.reduce(0) { $0 + $1.successors.count }
        }
    }

    private struct Statistics: Sendable {
        var successors: [String: Double]
        var lastUsed: UInt64
    }

    public let configuration: Configuration
    private var statistics: [String: Statistics]
    private var clock: UInt64

    public init(configuration: Configuration = Configuration(), snapshot: Snapshot = Snapshot()) {
        self.configuration = configuration

        var statistics: [String: Statistics] = [:]
        let maximumWeight = 1 / (1 - configuration.decayFactor)
        for context in snapshot.contexts where context.value.isHanContext {
            var successors: [String: Double] = [:]
            for successor in context.successors
            where successor.character.isSingleHan && successor.weight.isFinite && successor.weight > 0 {
                successors[successor.character] = min(
                    successors[successor.character, default: 0] + successor.weight,
                    maximumWeight
                )
            }
            successors.keepHighest(configuration.maximumSuccessorsPerContext)
            if !successors.isEmpty {
                statistics[context.value] = Statistics(
                    successors: successors,
                    lastUsed: context.lastUsed
                )
            }
        }
        statistics = Self.mostRecent(
            statistics,
            limit: configuration.maximumContexts
        )

        self.statistics = statistics
        self.clock = max(snapshot.clock, statistics.values.map(\.lastUsed).max() ?? 0)
    }

    public var isEmpty: Bool {
        statistics.isEmpty
    }

    public var contextCount: Int {
        statistics.count
    }

    public var transitionCount: Int {
        statistics.values.reduce(0) { $0 + $1.successors.count }
    }

    public var snapshot: Snapshot {
        Snapshot(
            contexts: statistics.map { context, statistics in
                Snapshot.Context(
                    value: context,
                    successors: statistics.successors.map {
                        Snapshot.Context.Successor(character: $0.key, weight: $0.value)
                    }.sorted {
                        $0.character < $1.character
                    },
                    lastUsed: statistics.lastUsed
                )
            }.sorted {
                $0.value < $1.value
            },
            clock: clock
        )
    }

    public mutating func removeAll() {
        statistics.removeAll(keepingCapacity: true)
        clock = 0
    }

    /// Learns only transitions ending in `finalizedText`. Call this after edits are resolved.
    /// `precedingText` supplies already-finalized Han context without relearning it.
    public mutating func learn(finalizedText: String, after precedingText: String = "") {
        var history = precedingText.trailingHanCharacters
        for character in finalizedText.map(String.init) {
            guard character.isSingleHan else {
                history.removeAll(keepingCapacity: true)
                continue
            }

            for context in history.suffixContexts {
                record(
                    context: context,
                    successor: character
                )
            }
            history.append(character)
            if history.count > Self.maximumContextLength {
                history.removeFirst()
            }
        }
    }

    public func predictions(
        after text: String,
        prior: PredictionPriorTable = .empty,
        encodingTable: EncodingTable,
        restrictedTo allowedCharacters: Set<String>? = nil,
        limit: Int = 5
    ) -> [NextCharacterPrediction] {
        guard limit > 0 else { return [] }

        let history = text.trailingHanCharacters
        var scores: [String: Double] = [:]
        let minimumContextLength = history.count > 1 ? 2 : 1
        for context in history.suffixContexts.reversed()
        where context.count >= minimumContextLength {
            let personal = encodableWeights(statistics[context]?.successors ?? [:], in: encodingTable)
            let baseline = encodableDistribution(prior.contexts[context] ?? [], in: encodingTable)
            let personalTotal = personal.values.reduce(0, +)
            let priorEvidence = baseline.isEmpty ? 0 : configuration.priorStrength
            let totalEvidence = personalTotal + priorEvidence
            guard totalEvidence > 0 else { continue }

            for character in Set(personal.keys).union(baseline.keys) {
                let evidence = personal[character, default: 0]
                    + priorEvidence * baseline[character, default: 0]
                scores[character] = evidence / totalEvidence
            }
            break
        }

        let characters = allowedCharacters ?? Set(scores.keys)
        let predictions: [NextCharacterPrediction] = characters.compactMap { character in
            guard let code = encodingTable.encoding[character] else { return nil }
            return NextCharacterPrediction(
                character: character,
                code: code,
                score: scores[character, default: 0]
            )
        }
        return predictions.sorted {
            if $0.score != $1.score {
                return $0.score > $1.score
            }
            return encodingTable.frequencyRank[$0.character, default: .max]
                < encodingTable.frequencyRank[$1.character, default: .max]
        }.prefix(limit).map { $0 }
    }

    private mutating func record(context: String, successor: String) {
        advanceClock()
        if statistics[context] == nil {
            if statistics.count == configuration.maximumContexts {
                removeLeastRecentContext()
            }
            statistics[context] = Statistics(successors: [:], lastUsed: clock)
        }

        var contextStatistics = statistics[context]!
        contextStatistics.successors = contextStatistics.successors.compactMapValues { weight in
            let decayed = weight * configuration.decayFactor
            return decayed >= configuration.pruningThreshold ? decayed : nil
        }
        let maximumWeight = 1 / (1 - configuration.decayFactor)
        contextStatistics.successors[successor] = min(
            contextStatistics.successors[successor, default: 0] + 1,
            maximumWeight
        )
        contextStatistics.successors.keepHighest(configuration.maximumSuccessorsPerContext)
        contextStatistics.lastUsed = clock
        statistics[context] = contextStatistics
    }

    private mutating func advanceClock() {
        if clock == .max {
            let orderedContexts = statistics.keys.sorted {
                let left = statistics[$0]!.lastUsed
                let right = statistics[$1]!.lastUsed
                return left == right ? $0 < $1 : left < right
            }
            for (index, context) in orderedContexts.enumerated() {
                statistics[context]!.lastUsed = UInt64(index)
            }
            clock = UInt64(orderedContexts.count)
        }
        clock += 1
    }

    private static func mostRecent(
        _ statistics: [String: Statistics],
        limit: Int
    ) -> [String: Statistics] {
        guard statistics.count > limit else { return statistics }
        let ordered = statistics.sorted { left, right in
            if left.value.lastUsed == right.value.lastUsed {
                return left.key < right.key
            }
            return left.value.lastUsed > right.value.lastUsed
        }
        return Dictionary(uniqueKeysWithValues: ordered.prefix(limit).map { ($0.key, $0.value) })
    }

    private mutating func removeLeastRecentContext() {
        let ordered = statistics.sorted { left, right in
            if left.value.lastUsed == right.value.lastUsed {
                return left.key > right.key
            }
            return left.value.lastUsed < right.value.lastUsed
        }
        if let context = ordered.first?.key {
            statistics.removeValue(forKey: context)
        }
    }
}

private func encodableWeights(
    _ weights: [String: Double],
    in encodingTable: EncodingTable
) -> [String: Double] {
    weights.filter { encodingTable.encoding[$0.key] != nil }
}

private func encodableDistribution(
    _ candidates: [PredictionPriorTable.Candidate],
    in encodingTable: EncodingTable
) -> [String: Double] {
    let weights = Dictionary(uniqueKeysWithValues: candidates.compactMap { candidate in
        encodingTable.encoding[candidate.character].map { _ in
            (candidate.character, candidate.weight)
        }
    })
    guard let scale = weights.values.max(), scale > 0 else { return [:] }
    let scaled = weights.mapValues { $0 / scale }
    let total = scaled.values.reduce(0, +)
    return scaled.mapValues { $0 / total }
}

private extension Dictionary where Key == String, Value == Double {
    mutating func keepHighest(_ limit: Int) {
        guard count > limit else { return }
        let retained = sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(limit)
        self = Dictionary(uniqueKeysWithValues: retained.map { ($0.key, $0.value) })
    }
}

private extension String {
    var isSingleHan: Bool {
        guard unicodeScalars.count == 1, let value = unicodeScalars.first?.value else {
            return false
        }
        return (0x3400...0x4dbf).contains(value)
            || (0x4e00...0x9fff).contains(value)
            || (0xf900...0xfaff).contains(value)
            || (0x20000...0x323af).contains(value)
    }

    var isHanContext: Bool {
        let characters = map(String.init)
        return (1...PersonalLanguageModel.maximumContextLength).contains(characters.count)
            && characters.allSatisfy(\.isSingleHan)
    }

    var trailingHanCharacters: [String] {
        var result: [String] = []
        for character in reversed().map(String.init) {
            guard
                character.isSingleHan,
                result.count < PersonalLanguageModel.maximumContextLength
            else {
                break
            }
            result.append(character)
        }
        return result.reversed()
    }
}

private extension Array where Element == String {
    var suffixContexts: [String] {
        indices.map { suffix($0 + 1).joined() }
    }
}
