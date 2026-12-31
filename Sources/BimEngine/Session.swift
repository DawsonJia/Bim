/// Everything the input method decides about a key, without knowing about AppKit.
public struct Session: Sendable {
    public enum Key: Equatable, Sendable {
        /// A typed character with Shift and Caps Lock already applied. Includes the space.
        case character(Character)
        case delete
        case escape
        case `return`
        /// Tab, arrows and shortcuts: they belong to the app.
        case other
    }

    public struct Response: Equatable, Sendable {
        /// Text to insert before anything else happens.
        public var insertion = ""
        /// Whether the key is used up. Otherwise the app receives it after the insertion.
        public var isHandled: Bool
    }

    /// Something to jog the memory. Nothing in it can be chosen.
    public enum Hint: Equatable, Sendable {
        /// Last letter -> the character it completes.
        case completions([Character: Character])
        /// Likely next characters.
        case next([EncodingTable.Entry])
        /// The panel shows the query even before it matches a reading.
        case lookup(String, [EncodingTable.Entry])
    }

    private enum Mode {
        case chinese
        /// An English word that began with a capital letter. It ends where the word ends.
        case latinWord
        /// English until Shift is tapped again.
        case latin
    }

    /// Only incomplete codes belong in the client's marked text.
    public private(set) var pending = ""
    private var lookup: String?
    public var isLookingUp: Bool { lookup != nil }
    public var usesFullWidthPunctuation = false

    private let table: EncodingTable
    private let nextCharacters: NextCharacters
    private var mode = Mode.chinese
    private var punctuation = Punctuation()
    private var followsDigit = false
    /// The last characters typed without a break. bim never reads the document itself.
    private var context = ""

    public init(table: EncodingTable, nextCharacters: NextCharacters) {
        self.table = table
        self.nextCharacters = nextCharacters
    }

    public var isLatin: Bool {
        get { mode != .chinese }
        set { mode = newValue ? .latin : .chinese }
    }

    public var hint: Hint? {
        if let lookup { return .lookup(lookup, table.entries(readAs: lookup)) }
        if !pending.isEmpty { return .completions(table.completions(of: pending)) }
        let entries = nextCharacters.following(context).compactMap(table.entry)
        return entries.isEmpty ? nil : .next(entries)
    }

    public mutating func press(_ key: Key) -> Response {
        if isLookingUp { return lookUp(key) }
        if case .character(let character) = key { return type(character) }
        followsDigit = false
        if mode == .latinWord && key != .delete { mode = .chinese }

        switch key {
        case .delete where pending.isEmpty:
            _ = context.popLast()
            return Response(isHandled: false)
        case .delete:
            pending.removeLast()
            return Response(isHandled: true)
        case .escape where !pending.isEmpty:
            pending = ""
            return Response(isHandled: true)
        case .return where !pending.isEmpty:
            return Response(insertion: takePending(), isHandled: true)
        default:
            return Response(insertion: takePending(), isHandled: false)
        }
    }

    /// Switches between Chinese and English. Returns the text to insert.
    public mutating func toggleLatin() -> String {
        isLatin.toggle()
        return takePending()
    }

    /// Starts or stops looking up codes by pinyin. Returns the text to insert.
    public mutating func toggleLookup() -> String {
        let starts = !isLookingUp
        let text = takePending()
        if starts { lookup = "" }
        return text
    }

    /// The text field lost focus or the app asked for the composition to end.
    public mutating func finish() -> String {
        if mode == .latinWord { mode = .chinese }
        followsDigit = false
        punctuation = Punctuation()
        return takePending()
    }

    /// An interrupted code stays in the text as typed. An interrupted lookup leaves no trace.
    private mutating func takePending() -> String {
        defer {
            pending = ""
            context = ""
            lookup = nil
        }
        return pending
    }

    private mutating func lookUp(_ key: Key) -> Response {
        switch key {
        case .character(let character) where character.isCodeLetter:
            lookup?.append(character)
        case .delete where lookup?.isEmpty == false:
            lookup?.removeLast()
        default:
            lookup = nil
        }
        return Response(isHandled: key != .other)
    }

    private mutating func type(_ character: Character) -> Response {
        let followedDigit = followsDigit
        followsDigit = false

        if mode == .latinWord && " ,;!?()\"".contains(character) { mode = .chinese }
        if mode != .chinese { return Response(isHandled: false) }

        if character.isCodeLetter || (pending.count == 1 && EncodingTable.controls.contains(character)) {
            pending.append(character)
            guard let completed = table.character(for: pending) else { return Response(isHandled: true) }
            pending = ""
            context = String((context + String(completed)).suffix(NextCharacters.maximumContext))
            return Response(insertion: String(completed), isHandled: true)
        }

        let text = takePending()
        if character.isASCII && character.isLetter {
            mode = .latinWord
            return Response(insertion: text, isHandled: false)
        }
        followsDigit = character.isASCII && character.isNumber
        let staysHalfWidth = !usesFullWidthPunctuation || (followedDigit && ".,:".contains(character))
        if !staysHalfWidth, let converted = punctuation.convert(character) {
            return Response(insertion: text + converted, isHandled: true)
        }
        return Response(insertion: text, isHandled: false)
    }
}
