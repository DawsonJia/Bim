/// Full-width punctuation, including which side of a quotation comes next.
struct Punctuation: Sendable {
    private struct State: Sendable {
        var doubleQuoteOpen = false
        var singleQuoteOpen = false
        var followsDigit = false
    }

    private var state = State()
    /// The state before each character that is known to precede the caret. Never the text itself.
    private var history: [State] = []

    private static let fullWidth: [Character: String] = [
        ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "\\": "、",
        "(": "（", ")": "）", "[": "【", "]": "】", "<": "《", ">": "》",
        "^": "……", "_": "——", "$": "￥", "~": "～",
    ]

    mutating func inserted(_ character: Character) {
        history.append(state)
        state.followsDigit = character.isASCII && character.isNumber
        switch character {
        case "“": state.doubleQuoteOpen = true
        case "”": state.doubleQuoteOpen = false
        case "‘": state.singleQuoteOpen = true
        case "’": state.singleQuoteOpen = false
        default: break
        }
    }

    mutating func deleteBackward() {
        if let previous = history.popLast() { state = previous } else { state.followsDigit = false }
    }

    /// The app may have changed the text, but most likely inside the same quotation.
    mutating func forgetText() {
        history = []
        state.followsDigit = false
    }

    func convert(_ character: Character) -> String? {
        if state.followsDigit && ".,:".contains(character) { return nil }
        switch character {
        case "\"": return state.doubleQuoteOpen ? "”" : "“"
        case "'": return state.singleQuoteOpen ? "’" : "‘"
        default: return Self.fullWidth[character]
        }
    }
}
