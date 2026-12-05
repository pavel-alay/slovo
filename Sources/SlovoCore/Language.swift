import Foundation
import NaturalLanguage

/// The three languages Slovo translates between, in row order.
public enum Language: String, CaseIterable, Codable, Sendable {
    case en = "EN"
    case pl = "PL"
    case ru = "RU"

    /// The badge on its row.
    public var badge: String { rawValue }
    /// The code of the macOS spell checker.
    public var spellCode: String { rawValue.lowercased() }
    /// The `target_lang` DeepL wants; plain "EN" is deprecated there.
    public var deepLTarget: String { self == .en ? "EN-US" : rawValue }

    /// DeepL's `detected_source_language` ("EN", "PL", "RU"), or nil for any other language.
    public init?(deepL code: String) {
        self.init(rawValue: String(code.uppercased().prefix(2)))
    }
}

public enum LanguageGuess {
    private static let polishLetters = CharacterSet(charactersIn: "ąćęłńóśźżĄĆĘŁŃÓŚŹŻ")

    /// Cyrillic → RU; Polish letters → PL; otherwise NaturalLanguage between EN and PL, EN when unsure.
    public static func guess(_ text: String) -> Language {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return .en }
        let cyrillic = letters.filter { (0x0400...0x04FF).contains($0.value) }.count
        if cyrillic * 2 >= letters.count { return .ru }
        if text.rangeOfCharacter(from: polishLetters) != nil { return .pl }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .polish]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        return (hypotheses[.polish] ?? 0) > 0.6 ? .pl : .en
    }
}

public enum TranslateTiming {
    /// 200 ms after a pause for text longer than 15 characters, 500 ms otherwise.
    public static func delay(for text: String) -> Duration {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count > 15 ? .milliseconds(200) : .milliseconds(500)
    }
}
