import BimEngine
import Foundation
import OSLog

enum PersonalizationSettings {
    static let enabledKey = "personalizedPredictionsEnabled"
    static let predictionLimitKey = "predictionLimit"
    static let defaultPredictionLimit = 10
    static let predictionLimitRange = 1...10
    static let didChange = Notification.Name("BimPersonalizationDidChange")

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    static var predictionLimit: Int {
        let storedValue = UserDefaults.standard.integer(forKey: predictionLimitKey)
        return min(max(storedValue, predictionLimitRange.lowerBound), predictionLimitRange.upperBound)
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            enabledKey: true,
            predictionLimitKey: defaultPredictionLimit,
        ])
    }

    static func notifyChange() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

final class PersonalizationStore: NSObject {
    static let shared = PersonalizationStore()

    nonisolated private static let logger = Logger(
        subsystem: "me.dawnera.inputmethod.bim",
        category: "Personalization"
    )

    nonisolated private struct PersistedModel: Codable, Sendable {
        let version: Int
        let snapshot: PersonalLanguageModel.Snapshot
    }

    nonisolated private enum PersistenceError: Error {
        case unsupportedVersion
    }

    nonisolated private static let currentVersion = 1
    private static let saveDelay: TimeInterval = 1.5

    private let prior = PredictionPriorTable.load()
    private let fileURL: URL
    private let persistenceQueue = DispatchQueue(
        label: "me.dawnera.inputmethod.bim.personalization",
        qos: .utility
    )
    private var model: PersonalLanguageModel
    private var saveTimer: Timer?
    private var isDirty = false

    private override init() {
        PersonalizationSettings.registerDefaults()
        fileURL = Self.defaultFileURL
        model = Self.loadModel(from: fileURL)
        super.init()
    }

    func predictions(
        after context: String,
        table: EncodingTable,
        restrictedTo candidates: Set<String>? = nil
    ) -> [NextCharacterPrediction] {
        let isEnabled = PersonalizationSettings.isEnabled
        return model.predictions(
            after: isEnabled ? context : "",
            prior: isEnabled ? prior : .empty,
            encodingTable: table,
            restrictedTo: candidates,
            limit: PersonalizationSettings.predictionLimit
        )
    }

    func learn(finalizedText: String, after precedingText: String) {
        guard PersonalizationSettings.isEnabled, !finalizedText.isEmpty else { return }
        model.learn(finalizedText: finalizedText, after: precedingText)
        isDirty = true
        scheduleSave()
    }

    @discardableResult
    func clear() -> Bool {
        model.removeAll()
        saveTimer?.invalidate()
        saveTimer = nil
        let payload = PersistedModel(version: Self.currentVersion, snapshot: model.snapshot)
        let cleared = persistenceQueue.sync { [fileURL] in
            Self.persist(payload, to: fileURL) || Self.removeFile(at: fileURL)
        }
        isDirty = !cleared
        PersonalizationSettings.notifyChange()
        return cleared
    }

    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        if isDirty {
            let modelToSave = model
            let saved = persistenceQueue.sync { [fileURL] in
                let payload = PersistedModel(
                    version: Self.currentVersion,
                    snapshot: modelToSave.snapshot
                )
                return Self.persist(payload, to: fileURL)
            }
            isDirty = !saved
        } else {
            persistenceQueue.sync {}
        }
    }

    private func scheduleSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(
            timeInterval: Self.saveDelay,
            target: self,
            selector: #selector(saveTimerDidFire),
            userInfo: nil,
            repeats: false
        )
    }

    @objc private func saveTimerDidFire() {
        saveTimer = nil
        let modelToSave = model
        persistenceQueue.async { [fileURL] in
            let payload = PersistedModel(
                version: Self.currentVersion,
                snapshot: modelToSave.snapshot
            )
            _ = Self.persist(payload, to: fileURL)
        }
    }

    nonisolated private static var defaultFileURL: URL {
        let manager = FileManager.default
        let applicationSupport = manager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? manager.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support",
            isDirectory: true
        )
        return applicationSupport
            .appendingPathComponent("me.dawnera.inputmethod.bim", isDirectory: true)
            .appendingPathComponent("personal-language-model.json", isDirectory: false)
    }

    nonisolated private static func loadModel(from fileURL: URL) -> PersonalLanguageModel {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PersonalLanguageModel()
        }

        do {
            let payload = try JSONDecoder().decode(
                PersistedModel.self,
                from: Data(contentsOf: fileURL)
            )
            guard payload.version == currentVersion else {
                throw PersistenceError.unsupportedVersion
            }
            return PersonalLanguageModel(snapshot: payload.snapshot)
        } catch {
            logger.error("Failed to load local personalization data")
            return PersonalLanguageModel()
        }
    }

    nonisolated private static func persist(_ payload: PersistedModel, to fileURL: URL) -> Bool {
        do {
            let manager = FileManager.default
            let directory = fileURL.deletingLastPathComponent()
            try manager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(payload).write(to: fileURL, options: .atomic)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            logger.error("Failed to save local personalization data")
            return false
        }
    }

    nonisolated private static func removeFile(at fileURL: URL) -> Bool {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return true }
        do {
            try manager.removeItem(at: fileURL)
            return true
        } catch {
            logger.error("Failed to clear local personalization data")
            return false
        }
    }
}
