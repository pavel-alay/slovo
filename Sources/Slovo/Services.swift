// DeepL over the network, the macOS spell checker and Dictionary Services.
import AppKit
import CoreServices
import SlovoCore

/// One shared session with the system settings (proxies included), so connections are reused.
struct DeepLClient: Sendable {
    func translate(_ text: String, to target: Language, from source: Language?, key: String) async throws -> DeepL.Translation {
        let request = DeepL.request(text: text, target: target, source: source, key: key)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw DeepL.failure(status: status, body: data) }
        return try DeepL.decode(data)
    }
}

@MainActor
enum SpellService {
    /// The text with every misspelled word replaced by the checker's best guess, in `language`.
    static func correct(_ text: String, language: Language) -> Correction {
        let checker = NSSpellChecker.shared
        let length = (text as NSString).length
        var found: [Misspelling] = []
        var start = 0
        while start < length {
            let range = checker.checkSpelling(of: text, startingAt: start, language: language.spellCode, wrap: false,
                                              inSpellDocumentWithTag: 0, wordCount: nil)
            guard range.location != NSNotFound, range.length > 0 else { break }
            if let guess = checker.correction(forWordRange: range, in: text, language: language.spellCode,
                                              inSpellDocumentWithTag: 0) {
                found.append(Misspelling(range: range, replacement: guess))
            }
            start = NSMaxRange(range)
        }
        return Correction.apply(found, to: text)
    }

    /// The number of misspelled words of `text` in `language`.
    static func misspelledCount(_ text: String, language: Language) -> Int {
        let checker = NSSpellChecker.shared
        let length = (text as NSString).length
        var count = 0
        var start = 0
        while start < length {
            let range = checker.checkSpelling(of: text, startingAt: start, language: language.spellCode, wrap: false,
                                              inSpellDocumentWithTag: 0, wordCount: nil)
            guard range.location != NSNotFound, range.length > 0 else { break }
            count += 1
            start = NSMaxRange(range)
        }
        return count
    }

    static func wordCount(_ text: String) -> Int {
        max(0, NSSpellChecker.shared.countWords(in: text, language: nil))
    }

    /// Text re-typed on the other keyboard layout, when that reads better than what was typed.
    static func layoutFix(_ text: String) -> String? {
        LayoutFix.suggestion(for: text, misspelled: { misspelledCount($0, language: $1) }, words: wordCount)
    }
}

/// Entries from named macOS dictionaries. Picking a dictionary uses Dictionary Services functions
/// without headers (stable for years); without them, the default dictionaries answer.
@MainActor
enum DictionaryService {
    private typealias CopyAvailable = @convention(c) () -> Unmanaged<CFSet>?
    private typealias GetName = @convention(c) (AnyObject) -> Unmanaged<CFString>?
    private static var cache: [String: AnyObject] = [:]

    /// The first dictionary of the language that knows the word.
    static func entry(for word: String, language: Language, pronunciation: SlovoSettings.Pronunciation) -> DictionaryEntry? {
        let range = CFRange(location: 0, length: (word as NSString).length)
        let names = DictionaryEntry.dictionaries(for: language, pronunciation: pronunciation)
        var found = false
        for name in names {
            guard let candidate = dictionary(named: name) else { continue }
            found = true
            let ref = unsafeBitCast(candidate, to: DCSDictionary.self)
            if let text = DCSCopyTextDefinition(ref, word as CFString, range)?.takeRetainedValue() as String? {
                return DictionaryEntry.parse(text, word: word, dictionary: name)
            }
        }
        // Without the private functions only English is safe: the default dictionaries are in any language.
        guard !found, language == .en,
              let text = DCSCopyTextDefinition(nil, word as CFString, range)?.takeRetainedValue() as String? else { return nil }
        return DictionaryEntry.parse(text, word: word)
    }

    /// True when the British dictionary answers, i.e. it is downloaded in Dictionary.app.
    static var britishAvailable: Bool {
        guard let dict = dictionary(named: DictionaryEntry.britishEnglish) else { return false }
        let word = "cat" as CFString
        return DCSCopyTextDefinition(unsafeBitCast(dict, to: DCSDictionary.self), word, CFRange(location: 0, length: 3)) != nil
    }

    private static func dictionary(named name: String) -> AnyObject? {
        if let hit = cache[name] { return hit }
        guard let handle = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_NOW),
              let copySymbol = dlsym(handle, "DCSCopyAvailableDictionaries"),
              let nameSymbol = dlsym(handle, "DCSDictionaryGetName") else { return nil }
        let copy = unsafeBitCast(copySymbol, to: CopyAvailable.self)
        let getName = unsafeBitCast(nameSymbol, to: GetName.self)
        guard let all = copy()?.takeRetainedValue() as? Set<AnyHashable> else { return nil }
        let match = all.first { (getName($0 as AnyObject)?.takeUnretainedValue() as String?) == name }.map { $0 as AnyObject }
        if let match { cache[name] = match }
        return match
    }
}
