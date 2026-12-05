import Foundation

/// The plain text of a macOS dictionary entry, split for the detail pane.
/// English: "receive re·ceive | rəˈsēv | verb [with object] 1 be given…" or "cat 1 | kat | noun 1 a small…".
/// Polish and Russian have no pronunciation: "kot rzeczownik 1 Felis…", "кот -а́, м. Самец кошки. ФРАЗЫКот…".
public struct DictionaryEntry: Equatable, Sendable {
    public var headword: String
    public var pronunciation: String?
    /// Senses on their own lines.
    public var body: String
    /// The dictionary that answered, as Dictionary Services names it.
    public var dictionary: String

    public init(headword: String, pronunciation: String?, body: String, dictionary: String = "") {
        self.headword = headword
        self.pronunciation = pronunciation
        self.body = body
        self.dictionary = dictionary
    }

    public static let americanEnglish = "New Oxford American Dictionary"
    public static let britishEnglish = "Oxford Dictionary of English"

    /// Dictionaries to ask for a word of `language`, best first. The bilingual Oxford ones answer
    /// when the explanatory dictionary is not downloaded.
    public static func dictionaries(for language: Language, pronunciation: SlovoSettings.Pronunciation) -> [String] {
        switch language {
        case .en:
            pronunciation == .british ? [britishEnglish, americanEnglish] : [americanEnglish]
        case .pl:
            ["Uniwersalny słownik języka polskiego",
             "Oxford PWN Polish-English Dictionary / Wielki słownik polsko-angielski"]
        case .ru:
            ["Толковый словарь русского языка",
             "Oxford Russian Dictionary - Русско-Английский • Англо-Русский"]
        }
    }

    public static func parse(_ text: String, word: String, dictionary: String = "") -> DictionaryEntry {
        let parts = text.components(separatedBy: "|")
        guard parts.count >= 3 else {
            return DictionaryEntry(headword: word, pronunciation: nil, body: layout(text), dictionary: dictionary)
        }
        let head = parts[0].split(separator: " ").last { Int($0) == nil }.map(String.init) ?? word
        let pronunciation = parts[1].trimmingCharacters(in: .whitespaces)
        let body = parts[2...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines)
        return DictionaryEntry(headword: head, pronunciation: pronunciation.isEmpty ? nil : pronunciation,
                               body: layout(body), dictionary: dictionary)
    }

    /// One sense per line: a break before "2 ", "•" and the upper-case section names.
    static func layout(_ body: String) -> String {
        var text = body
        let rules: [(String, String)] = [
            (#"(?<=[.\]):]) (?=\d{1,2} )"#, "\n"),
            (#" • "#, "\n• "),
            (#" (?=(PHRASES|PHRASAL VERBS|DERIVATIVES|ORIGIN|USAGE)\b)"#, "\n\n"),
            // Russian sections run into the next word: "ФРАЗЫКот наплакал".
            (#" ?(ФРАЗЫ|ПРОИЗВОДНЫЕ)(?=\S)"#, "\n\n$1 "),
        ]
        for (pattern, replacement) in rules {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text
    }
}
