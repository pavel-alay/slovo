// DeepL over the network, the macOS spell checker and Dictionary Services.
import AppKit
import CoreServices
import SlovoCore

/// What translates: DeepL, or the mock for tests (`engine` in config.json).
protocol TranslationEngine: Sendable {
    func translate(_ text: String, to target: Language, from source: Language?, key: String) async throws -> DeepL.Translation
    /// Several texts in one request, answers in their order.
    func translate(_ texts: [String], to target: Language, from source: Language?, key: String,
                   context: String?) async throws -> [String]
}

extension SlovoSettings {
    var translationEngine: any TranslationEngine {
        engine == .mock ? MockEngine() : DeepLClient(proxy: proxy)
    }
}

/// One session per proxy choice, so connections are reused.
struct DeepLClient: TranslationEngine {
    private static let system = URLSession(configuration: .default)
    /// Without the proxy settings: a corporate auto-proxy (PAC) is neither asked nor evaluated.
    private static let direct: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    let proxy: SlovoSettings.Proxy
    private var session: URLSession { proxy == .none ? Self.direct : Self.system }

    func translate(_ text: String, to target: Language, from source: Language?, key: String) async throws -> DeepL.Translation {
        try DeepL.decode(try await send(DeepL.request(text: text, target: target, source: source, key: key)))
    }

    func translate(_ texts: [String], to target: Language, from source: Language?, key: String,
                   context: String?) async throws -> [String] {
        let request = DeepL.request(texts: texts, target: target, source: source, key: key, context: context)
        return try DeepL.decodeAll(try await send(request)).map(\.text)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw DeepL.failure(status: status, body: data, server: http?.value(forHTTPHeaderField: "Server"))
        }
        return data
    }
}

/// `"engine": "mock"`: MockTranslator after a short pause, like a fast network.
struct MockEngine: TranslationEngine {
    func translate(_ text: String, to target: Language, from source: Language?, key: String) async throws -> DeepL.Translation {
        try await Task.sleep(for: .milliseconds(120))
        return MockTranslator.translate(text, to: target, from: source)
    }

    func translate(_ texts: [String], to target: Language, from source: Language?, key: String,
                   context: String?) async throws -> [String] {
        try await Task.sleep(for: .milliseconds(120))
        return texts.map { MockTranslator.translate($0, to: target, from: source).text }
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

    /// Russian for Cyrillic words, English and Polish for the others.
    private static func languages(of word: String) -> [Language] {
        word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? [.ru] : [.en, .pl]
    }

    /// True when the spell checker knows the word.
    static func isWord(_ word: String) -> Bool {
        languages(of: word).contains { language in
            NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language.spellCode, wrap: false,
                                                inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }

    /// The spell checker's corrections of a misspelled word.
    static func guesses(_ word: String) -> [String] {
        let range = NSRange(location: 0, length: (word as NSString).length)
        return languages(of: word).flatMap { language in
            NSSpellChecker.shared.guesses(forWordRange: range, in: word, language: language.spellCode,
                                          inSpellDocumentWithTag: 0) ?? []
        }
    }

    /// The text with words typed on the wrong keyboard layout re-typed, when there are any.
    static func layoutFix(_ text: String) -> String? {
        LayoutFix.fix(text, keymaps: KeyboardLayouts.enabled, isWord: isWord, guesses: guesses)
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

    /// English synonyms of the word's first sense, from the first thesaurus that knows it.
    static func synonyms(of word: String) -> [String] {
        let range = CFRange(location: 0, length: (word as NSString).length)
        for name in Synonyms.thesauri {
            guard let thesaurus = dictionary(named: name),
                  let text = DCSCopyTextDefinition(unsafeBitCast(thesaurus, to: DCSDictionary.self), word as CFString, range)?
                      .takeRetainedValue() as String? else { continue }
            return Synonyms.parse(text, word: word)
        }
        return []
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
