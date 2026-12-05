import Foundation

/// Synonyms of one word. English ones come from a macOS thesaurus; Polish and Russian ones are DeepL's
/// translations of the English synonyms (macOS has no thesaurus for them).
public enum Synonyms {
    /// Thesauri to ask, best first, as Dictionary Services names them.
    public static let thesauri = ["Oxford American Writer’s Thesaurus", "Oxford Thesaurus of English"]

    /// Labels in front of synonyms ("informal cop", "Brit. nick"): slang and regional words, left out.
    private static let labels = ["informal", "formal", "literary", "archaic", "dated", "rare", "technical", "humorous",
                                 "derogatory", "vulgar slang", "Brit.", "N. Amer.", "Scottish", "Austral./NZ"]

    /// The synonyms of the first sense of a thesaurus entry: single words first (they translate better), then
    /// phrases of up to three words, each in the thesaurus order.
    /// Entry text: "receive verb 1 Tony received his award… | they received $650 in damages. be given, be presented
    /// with, …; get, obtain, …; informal cop. ANTONYMS give, present. 2 she received a letter…".
    public static func parse(_ entry: String, word: String, limit: Int = 6) -> [String] {
        var sense = entry
        if let second = sense.range(of: #"(?<=\.) 2 "#, options: .regularExpression) { sense = String(sense[..<second.lowerBound]) }
        if let antonyms = sense.range(of: " ANTONYMS") { sense = String(sense[..<antonyms.lowerBound]) }
        if let first = sense.range(of: " 1 ") { sense = String(sense[first.upperBound...]) }
        // Examples come first, split by " | "; the synonyms start after the sentence end of the last one.
        if let bar = sense.range(of: " | ", options: .backwards) { sense = String(sense[bar.upperBound...]) }
        if let end = sense.range(of: #"[.?!] "#, options: .regularExpression) { sense = String(sense[end.upperBound...]) }
        // A label covers the rest of its ";" group.
        let items = sense.split(separator: ";").flatMap { group in
            group.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "."))) }
                .prefix { item in !labels.contains { item.hasPrefix($0 + " ") } }
        }
        // Names ("Tiddles" for cat) and long phrases are not synonyms to use.
        let usable = items.filter { !$0.contains("(") && $0.first?.isUppercase == false && $0.split(separator: " ").count <= 3 }
        let words = usable.filter { !$0.contains(" ") }
        return distinct(words + usable.filter { $0.contains(" ") }, excluding: word, limit: limit)
    }

    /// DeepL's context for the synonyms of `word`. Alone, "delivery" (of "pronunciation") becomes "dostawa"
    /// (shipping); with the sense it becomes "wymawianie". `body`: the English dictionary entry, when there is one.
    public static func context(word: String, body: String?) -> String {
        var sense = (body ?? "").replacingOccurrences(of: "\n", with: " ")
        if let end = sense.range(of: #"[:;]|\. "#, options: .regularExpression) { sense = String(sense[..<end.lowerBound]) }
        sense = String(sense.prefix(160)).trimmingCharacters(in: .whitespaces)
        let meaning = sense.isEmpty ? "" : " (\(sense))"
        return "Synonyms of the English word \"\(word)\"\(meaning). Each text is one synonym, in this sense."
    }

    /// The translations DeepL really translated: with context it sometimes gives the English word back ("rush").
    public static func translatedOnly(sources: [String], translations: [String]) -> [String] {
        zip(sources, translations).filter { $0.lowercased() != $1.lowercased() }.map(\.1)
    }

    /// Up to `limit` items, first ones first, without repeats (any case) or `excluding`.
    public static func distinct(_ items: [String], excluding: String, limit: Int) -> [String] {
        var seen: Set<String> = [excluding.lowercased()]
        var result: [String] = []
        for item in items {
            let text = item.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !text.isEmpty, seen.insert(text.lowercased()).inserted else { continue }
            result.append(text)
            if result.count == limit { break }
        }
        return result
    }
}
