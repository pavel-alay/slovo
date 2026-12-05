import Foundation

/// Text typed with the wrong keyboard layout: US keys meant for the Russian layout ("ghbdtn" → "привет")
/// or Russian keys meant for US ("ыфафкш" → "safari"). Same keys as BobukKit's `KeyboardLayoutSwap`
/// (Russian - PC), but the case is kept and only the whole text is swapped.
public enum LayoutFix {
    private static let russianOfUS: [Character: Character] = [
        "q": "й", "w": "ц", "e": "у", "r": "к", "t": "е", "y": "н", "u": "г", "i": "ш", "o": "щ",
        "p": "з", "[": "х", "]": "ъ", "a": "ф", "s": "ы", "d": "в", "f": "а", "g": "п", "h": "р",
        "j": "о", "k": "л", "l": "д", ";": "ж", "'": "э", "z": "я", "x": "ч", "c": "с", "v": "м",
        "b": "и", "n": "т", "m": "ь", ",": "б", ".": "ю", "`": "ё",
    ]
    private static let usOfRussian: [Character: Character] = {
        var map: [Character: Character] = [:]
        for (key, letter) in russianOfUS { map[letter] = key }
        return map
    }()

    /// The text re-typed on the other layout, decided by its letters: mostly Cyrillic → US keys,
    /// otherwise → Russian. Nil when no letter changes.
    public static func swapped(_ text: String) -> (text: String, language: Language)? {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return nil }
        let cyrillic = letters.filter { (0x0400...0x04FF).contains($0.value) }.count * 2 >= letters.count
        let map = cyrillic ? usOfRussian : russianOfUS
        let characters = Array(text)
        var changed = false
        var result = ""
        for (index, character) in characters.enumerated() {
            let lower = Character(character.lowercased())
            // US punctuation keys (",", ".", ";", "[") are Russian letters only inside a word: a letter
            // follows them, maybe after more such keys. "Ghbdtn, rfr" keeps its comma; "k.,jdm" is "любовь".
            if !cyrillic, !character.isLetter, map[lower] != nil {
                let next = characters[(index + 1)...].first { !($0.isPunctuation || $0.isSymbol) || map[$0] == nil }
                guard let next, next.isLetter else {
                    result.append(character)
                    continue
                }
            }
            guard let mapped = map[lower] else {
                result.append(character)
                continue
            }
            changed = true
            result.append(character == lower ? mapped : Character(mapped.uppercased()))
        }
        guard changed else { return nil }
        return (result, cyrillic ? LanguageGuess.guess(result) : .ru)
    }

    /// The swapped text when it reads better: most words of the original are misspelled and the swapped
    /// text has fewer misspelled words, at most a third of them. `misspelled` counts misspelled words
    /// of a text in a language; `words` counts its words.
    public static func suggestion(for text: String, misspelled: (String, Language) -> Int, words: (String) -> Int) -> String? {
        guard let (swappedText, swappedLanguage) = swapped(text) else { return nil }
        let count = words(text)
        guard count > 0 else { return nil }
        let original = LanguageGuess.guess(text)
        let originalMisses = original == .ru ? misspelled(text, .ru) : min(misspelled(text, .en), misspelled(text, .pl))
        guard originalMisses * 2 >= count else { return nil }
        let swappedMisses = swappedLanguage == .ru
            ? misspelled(swappedText, .ru)
            : min(misspelled(swappedText, .en), misspelled(swappedText, .pl))
        guard swappedMisses < originalMisses, swappedMisses * 3 <= count else { return nil }
        return swappedText
    }
}
