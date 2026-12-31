import BimEngine
import Combine
import Foundation

/// Everything the user can change, and the data that never changes.
final class Preferences: ObservableObject {
    static var shared: Preferences!

    @Published var usesFullWidthPunctuation: Bool {
        didSet { defaults.set(usesFullWidthPunctuation, forKey: "usesFullWidthPunctuation") }
    }
    @Published var showsHints: Bool {
        didSet { defaults.set(showsHints, forKey: "showsHints") }
    }
    /// English mode follows the user from one text field to the next.
    var isLatin = false

    let table: EncodingTable
    let nextCharacters: NextCharacters
    private let defaults: UserDefaults

    init(resources: URL, defaults: UserDefaults) {
        guard let table = EncodingTable(file: Self.read("table.txt", in: resources)) else {
            fatalError("Invalid table.txt. Every valid code must have its own character and readings.")
        }
        self.table = table
        nextCharacters = NextCharacters(file: Self.read("next.txt", in: resources))
        defaults.register(defaults: ["usesFullWidthPunctuation": false, "showsHints": true])
        self.defaults = defaults
        usesFullWidthPunctuation = defaults.bool(forKey: "usesFullWidthPunctuation")
        showsHints = defaults.bool(forKey: "showsHints")
    }

    private static func read(_ name: String, in resources: URL) -> Data {
        do {
            return try Data(contentsOf: resources.appending(path: name))
        } catch {
            fatalError("bim must run from its app bundle. Build it with scripts/build.sh. \(error)")
        }
    }
}
