/// Full-width punctuation, including which side of a quotation comes next.
struct Punctuation: Sendable {
    private struct State: Sendable {
        var doubleQuoteOpen = false
        var singleQuoteOpen = false
        var followsDigit = false
    }

    private var state = State()
    private var history: [State] = []

    private static let fullWidth: [Character: String] = [
        ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "\\": "、",
        "(": "（", ")": "）", "[": "【", "]": "】", "<": "《", ">": "》",
        "^": "……", "_": "——", "$": "￥", "~": "～",
    ]

    /// Keep only the flags before the last two document characters, never the text itself.
    mutating func inserted(_ character: Character) {
        if history.count == 2 { history.removeFirst() }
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
        state = history.popLast() ?? State()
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
