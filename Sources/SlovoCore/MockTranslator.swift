import Foundation

/// `"engine": "mock"`: translations from a small built-in table, for tests without a key or the network.
/// A text the table does not know comes back marked with the target: "[PL] text".
public enum MockTranslator {
    /// English, Polish, Russian.
    static let table: [[String]] = [
        ["cat", "kot", "кот"],
        ["word", "słowo", "слово"],
        ["hello", "cześć", "привет"],
        ["world", "świat", "мир"],
        ["house", "dom", "дом"],
        ["run", "biegać", "бежать"],
        ["receive", "otrzymać", "получить"],
        ["get", "dostać", "получать"],
        ["accept", "przyjąć", "принять"],
        ["pronunciation", "wymowa", "произношение"],
        ["accent", "akcent", "акцент"],
        ["speech", "mowa", "речь"],
        ["diction", "dykcja", "дикция"],
        ["intonation", "intonacja", "интонация"],
    ]
    private static let order: [Language] = [.en, .pl, .ru]

    public static func translate(_ text: String, to target: Language, from source: Language?) -> DeepL.Translation {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for row in table {
            guard let index = row.firstIndex(of: key), let column = order.firstIndex(of: target) else { continue }
            return DeepL.Translation(text: row[column], detected: source ?? order[index])
        }
        let detected = source ?? LanguageGuess.guess(text)
        return DeepL.Translation(text: detected == target ? text : "[\(target.rawValue)] \(text)", detected: detected)
    }
}
