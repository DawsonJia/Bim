/// Full-width punctuation, including which side of a quotation comes next.
struct Punctuation: Sendable {
    private var isDoubleQuoteOpen = false
    private var isSingleQuoteOpen = false

    private static let fullWidth: [Character: String] = [
        ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "\\": "、",
        "(": "（", ")": "）", "[": "【", "]": "】", "<": "《", ">": "》",
        "^": "……", "_": "——", "$": "￥", "~": "～",
    ]

    mutating func convert(_ character: Character) -> String? {
        switch character {
        case "\"":
            isDoubleQuoteOpen.toggle()
            return isDoubleQuoteOpen ? "“" : "”"
        case "'":
            isSingleQuoteOpen.toggle()
            return isSingleQuoteOpen ? "‘" : "’"
        default:
            return Self.fullWidth[character]
        }
    }
}
