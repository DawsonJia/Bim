import Foundation

/// Which characters usually follow. Only ever used for hints.
public struct NextCharacters: Sendable {
    static let maximumContext = 2

    private var successors: [Substring: Substring] = [:]

    /// Reads Resources/next.txt: one or two characters, and what follows them, likeliest first.
    public init(file: Data) {
        for line in String(decoding: file, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: "\t")
            successors[fields[0]] = fields[1]
        }
    }

    /// Uses as much of the context as is known.
    func following(_ context: String) -> Substring {
        successors[Substring(context)] ?? successors[context.suffix(1)] ?? ""
    }
}
