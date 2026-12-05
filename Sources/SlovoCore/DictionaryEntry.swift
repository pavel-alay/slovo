import Foundation

/// The plain text of a macOS dictionary entry, split for the detail pane.
/// Text looks like "receive re·ceive | rəˈsēv | verb [with object] 1 be given…" or "cat 1 | kat | noun 1 a small…".
public struct DictionaryEntry: Equatable, Sendable {
    public var headword: String
    public var pronunciation: String?
    /// Senses on their own lines.
    public var body: String

    public init(headword: String, pronunciation: String?, body: String) {
        self.headword = headword
        self.pronunciation = pronunciation
        self.body = body
    }

    /// Which dictionary gives the entry; the name as Dictionary Services reports it.
    public static func dictionaryName(_ pronunciation: SlovoSettings.Pronunciation) -> String {
        switch pronunciation {
        case .american: "New Oxford American Dictionary"
        case .british: "Oxford Dictionary of English"
        }
    }

    public static func parse(_ text: String, word: String) -> DictionaryEntry {
        let parts = text.components(separatedBy: "|")
        guard parts.count >= 3 else {
            return DictionaryEntry(headword: word, pronunciation: nil, body: layout(text))
        }
        let head = parts[0].split(separator: " ").last { Int($0) == nil }.map(String.init) ?? word
        let pronunciation = parts[1].trimmingCharacters(in: .whitespaces)
        let body = parts[2...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines)
        return DictionaryEntry(headword: head, pronunciation: pronunciation.isEmpty ? nil : pronunciation, body: layout(body))
    }

    /// One sense per line: a break before "2 ", "•" and the upper-case section names.
    static func layout(_ body: String) -> String {
        var text = body
        let rules: [(String, String)] = [
            (#"(?<=[.\]):]) (?=\d{1,2} )"#, "\n"),
            (#" • "#, "\n• "),
            (#" (?=(PHRASES|PHRASAL VERBS|DERIVATIVES|ORIGIN|USAGE)\b)"#, "\n\n"),
        ]
        for (pattern, replacement) in rules {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text
    }
}
