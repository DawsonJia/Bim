/// Everything the input method decides about a key, without knowing about AppKit.
public struct Session: Sendable {
    public enum Key: Equatable, Sendable {
        /// A typed character with Shift and Caps Lock already applied. Includes the space.
        case character(Character)
        case delete
        case escape
        case `return`
        /// A key held with Command, Control or Option. It belongs to the app, and unless it is known
        /// to leave the text alone, like Save or Copy, it may edit what was typed.
        case shortcut(mayEdit: Bool)
        /// Tab, arrows and the like. They belong to the app and move the caret.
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

    /// Only incomplete codes belong in the client's marked text.
    public private(set) var pending = ""
    private var lookup: String?
    public var isLookingUp: Bool { lookup != nil }
    public var usesFullWidthPunctuation = false

    private let table: EncodingTable
    private let nextCharacters: NextCharacters
    /// English until Shift is tapped again.
    private var staysLatin = false
    /// An English word that began with a capital letter. It ends where the word ends, or once all
    /// of it is deleted.
    private var latinWordLength = 0
    private var punctuation = Punctuation()
    /// The last characters typed without a break. bim never reads the document itself.
    private var context = ""

    public init(table: EncodingTable, nextCharacters: NextCharacters) {
        self.table = table
        self.nextCharacters = nextCharacters
    }

    public var isLatin: Bool {
        get { staysLatin || latinWordLength > 0 }
        set {
            staysLatin = newValue
            latinWordLength = 0
        }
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
        switch key {
        case .delete where pending.isEmpty:
            punctuation.deleteBackward()
            _ = context.popLast()
            if latinWordLength > 0 { latinWordLength -= 1 }
            return Response(isHandled: false)
        case .delete:
            pending.removeLast()
            return Response(isHandled: true)
        case .escape where !pending.isEmpty:
            pending = ""
            return Response(isHandled: true)
        case .return where !pending.isEmpty:
            return Response(insertion: takePending(), isHandled: true)
        case .shortcut(let mayEdit):
            return Response(insertion: interrupt(mayEdit: mayEdit), isHandled: false)
        case .escape:
            return Response(insertion: interrupt(mayEdit: false), isHandled: false)
        default:
            return Response(insertion: finish(), isHandled: false)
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
        defer { punctuation = Punctuation() }
        return interrupt(mayEdit: true)
    }

    /// The app does something else, but the caret most likely stays where it is.
    private mutating func interrupt(mayEdit: Bool) -> String {
        latinWordLength = 0
        defer { if mayEdit { punctuation.forgetText() } }
        return takePending()
    }

    /// An interrupted code stays in the text as typed. An interrupted lookup leaves no trace.
    private mutating func takePending() -> String {
        for character in pending { punctuation.inserted(character) }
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
        case .shortcut(let mayEdit):
            return Response(insertion: interrupt(mayEdit: mayEdit), isHandled: false)
        case .other:
            return Response(insertion: finish(), isHandled: false)
        default:
            lookup = nil
        }
        return Response(isHandled: true)
    }

    private mutating func type(_ character: Character) -> Response {
        if " ,;!?()\"".contains(character) { latinWordLength = 0 }
        if isLatin {
            if latinWordLength > 0 { latinWordLength += 1 }
            punctuation.inserted(character)
            return Response(isHandled: false)
        }

        if character.isCodeLetter || (pending.count == 1 && EncodingTable.controls.contains(character)) {
            pending.append(character)
            guard let completed = table.character(for: pending) else { return Response(isHandled: true) }
            pending = ""
            punctuation.inserted(completed)
            context = String((context + String(completed)).suffix(NextCharacters.maximumContext))
            return Response(insertion: String(completed), isHandled: true)
        }

        let text = takePending()
        if character.isASCII && character.isLetter { latinWordLength = 1 }
        if usesFullWidthPunctuation, let converted = punctuation.convert(character) {
            for output in converted { punctuation.inserted(output) }
            return Response(insertion: text + converted, isHandled: true)
        }
        punctuation.inserted(character)
        return Response(insertion: text, isHandled: false)
    }
}
