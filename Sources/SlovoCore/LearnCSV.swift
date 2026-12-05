import Foundation

/// What ⌘L saves: the text in each language and the English pronunciation.
public struct LearnEntry: Equatable, Sendable {
    public var source: Language
    public var texts: [Language: String]
    public var pronunciation: String?

    public init(source: Language, texts: [Language: String], pronunciation: String?) {
        self.source = source
        self.texts = texts
        self.pronunciation = pronunciation
    }
}

/// An Anki-importable CSV: three header lines, then `Front,Back` rows with HTML in Back.
public enum LearnCSV {
    public static let header = "#separator:Comma\n#html:true\n#columns:Front,Back\n"

    public static func front(_ entry: LearnEntry, _ side: SlovoSettings.LearnFront) -> String {
        let language = side == .english ? Language.en : entry.source
        return entry.texts[language] ?? ""
    }

    public static func row(_ entry: LearnEntry, front side: SlovoSettings.LearnFront) -> String {
        let frontLanguage = side == .english ? Language.en : entry.source
        var back = Language.allCases.filter { $0 != frontLanguage }.compactMap { language in
            entry.texts[language].map { "\(language.badge): \(html($0))" }
        }
        if let pronunciation = entry.pronunciation { back.append("EN | \(html(pronunciation)) |") }
        return quote(front(entry, side)) + "," + quote(back.joined(separator: "<br>"))
    }

    /// The fronts already in the file, to mark saved entries.
    public static func fronts(in csv: String) -> Set<String> {
        Set(rows(csv).compactMap { fields($0).first })
    }

    /// The file with one row added; the header comes first in a new file.
    public static func adding(_ row: String, to csv: String) -> String {
        let base = csv.isEmpty ? header : (csv.hasSuffix("\n") ? csv : csv + "\n")
        return base + row + "\n"
    }

    /// The file without the rows whose front is `front`.
    public static func removing(front: String, from csv: String) -> String {
        csv.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in line.hasPrefix("#") || fields(String(line)).first != front }
            .joined(separator: "\n")
    }

    static func rows(_ csv: String) -> [String] {
        csv.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") }
    }

    static func quote(_ field: String) -> String {
        "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func html(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
    }

    /// Fields of one row written by `row` (quoted, `""` inside).
    static func fields(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { current.append("\""); i += 1 } else { quoted = false }
                } else {
                    current.append(c)
                }
            } else if c == "\"" {
                quoted = true
            } else if c == "," {
                fields.append(current)
                current = ""
            } else {
                current.append(c)
            }
            i += 1
        }
        fields.append(current)
        return fields
    }
}
