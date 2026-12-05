import Foundation

/// A keyboard layout: which character each key gives, and back.
public struct Keymap: Sendable {
    /// A key code with Carbon modifier bits (shift 2, option 8).
    public struct Key: Hashable, Sendable {
        public var code: UInt16
        public var modifiers: UInt8
        public init(code: UInt16, modifiers: UInt8) {
            self.code = code
            self.modifiers = modifiers
        }
    }

    public let id: String
    private let characters: [Key: Character]
    private let keysOf: [Character: Key]

    /// `keys` in order of preference: when two keys give the same character, the first one wins.
    public init(id: String, keys: [(Key, Character)]) {
        self.id = id
        var characters: [Key: Character] = [:]
        var keysOf: [Character: Key] = [:]
        for (key, character) in keys {
            characters[key] = characters[key] ?? character
            keysOf[character] = keysOf[character] ?? key
        }
        self.characters = characters
        self.keysOf = keysOf
    }

    /// The character typed on this layout with the key that gives `character` on `other`.
    func character(typing character: Character, from other: Keymap) -> Character? {
        other.keysOf[character].flatMap { characters[$0] }
    }

    func has(_ character: Character) -> Bool { keysOf[character] != nil }
}

/// Words typed with the wrong keyboard layout ("ghbdtn" meant "привет" on ЙЦУКЕН, "ыфафкш" meant "safari").
/// Word by word, like keyswitch's base detector: a word the spell checker knows, or one that looks
/// technical (digits, `_`, `@`, `/`, camelCase, ABBREVIATION), stays. Another word is re-typed on each
/// other layout and taken when the spell checker knows the result. One-letter words follow the others.
public enum LayoutFix {
    /// The fixed text, or nil when no word changes. `isWord` asks the spell checker about one word.
    public static func fix(_ text: String, keymaps: [Keymap], isWord: (String) -> Bool) -> String? {
        guard keymaps.count > 1 else { return nil }
        var parts = runs(of: text)
        var changedLong = false
        var short: [(Int, String)] = []
        for (index, part) in parts.enumerated() where !part.first!.isWhitespace {
            guard let retyped = retype(part, keymaps: keymaps, isWord: isWord) else { continue }
            if part.filter(\.isLetter).count > 1 {
                parts[index] = retyped
                changedLong = true
            } else {
                short.append((index, retyped))
            }
        }
        guard changedLong else { return nil }
        for (index, retyped) in short { parts[index] = retyped }
        return parts.joined()
    }

    static func retype(_ word: String, keymaps: [Keymap], isWord: (String) -> Bool) -> String? {
        let characters = Array(word)
        guard let first = characters.firstIndex(where: \.isLetter), let last = characters.lastIndex(where: \.isLetter),
              !isTechnical(word), !isWord(core(word)) else { return nil }
        for from in keymaps where characters.allSatisfy({ !$0.isLetter || from.has($0) }) {
            for to in keymaps where to.id != from.id {
                let converted = characters.map { to.character(typing: $0, from: from) ?? $0 }
                guard converted != characters else { continue }
                // Punctuation keys can be letters on the other layout ("," is "б"): an edge changes only into
                // a letter, and both ways are tried ("Ghbdtn," is "Привет,", "[jhjij." is "хорошо.").
                for (lead, tail) in [(true, true), (true, false), (false, true), (false, false)] {
                    let result = String(characters.indices.map { index -> Character in
                        let edge = index < first ? lead : index > last ? tail : nil
                        guard let edge else { return converted[index] }
                        return edge && converted[index].isLetter ? converted[index] : characters[index]
                    })
                    let candidate = core(result)
                    if !candidate.isEmpty, candidate.allSatisfy(\.isLetter), isWord(candidate) { return result }
                }
            }
        }
        return nil
    }

    /// The word without punctuation around it.
    static func core(_ word: String) -> String {
        String(word.drop { !$0.isLetter }.reversed().drop { !$0.isLetter }.reversed())
    }

    static func isTechnical(_ word: String) -> Bool {
        if word.contains(where: { $0.isNumber || "_@/\\".contains($0) }) { return true }
        let letters = word.filter(\.isLetter)
        if letters.count > 1, letters.allSatisfy(\.isUppercase) { return true }
        return zip(letters, letters.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
    }

    /// Runs of whitespace and of everything else, in order.
    static func runs(of text: String) -> [String] {
        var parts: [String] = []
        for character in text {
            if let last = parts.last?.last, last.isWhitespace == character.isWhitespace {
                parts[parts.count - 1].append(character)
            } else {
                parts.append(String(character))
            }
        }
        return parts
    }
}
