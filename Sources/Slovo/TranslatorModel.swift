// The panel's state: the text, the layout fix or correction, one row per language and their dictionary entries.
// Each change waits for a pause (TranslateTiming), then translates; a newer change cancels the run.
import Foundation
import SlovoCore

@MainActor
final class TranslatorModel: ObservableObject {
    struct Row: Identifiable, Equatable {
        enum State: Equatable { case typed, loading, done, failed(String) }
        var language: Language
        var text = ""
        var state = State.loading
        var id: Language { language }
    }

    enum Problem: Equatable { case noKey, other(String) }

    @Published var text = "" { didSet { if text != oldValue { textChanged() } } }
    @Published private(set) var correction: Correction?
    /// The text re-typed on the other keyboard layout, when that reads better ("ghbdtn" → "привет").
    @Published private(set) var layoutFix: String?
    @Published private(set) var rows: [Row] = []
    @Published var selected: Language = .pl
    @Published private(set) var source: Language = .en
    /// Set by ⌘1/⌘2/⌘3; cleared with the field.
    @Published private(set) var forcedSource: Language?
    /// Synonyms of rows that hold one word, shown after their text.
    @Published private(set) var synonyms: [Language: [String]] = [:]
    /// Dictionary entries of rows that hold one word.
    @Published private(set) var entries: [Language: DictionaryEntry] = [:]
    @Published private(set) var problem: Problem?
    /// ⌘D flips what the content would choose.
    @Published var detailFlipped = false

    let settings: SettingsStore
    private var task: Task<Void, Never>?
    /// DeepL's synonyms by "PL:receive", so retyping a word costs no quota.
    private var synonymCache: [String: [String]] = [:]

    init(settings: SettingsStore) { self.settings = settings }

    var showsDetail: Bool {
        guard !rows.isEmpty else { return false }
        let automatic = !entries.isEmpty || rows.contains { $0.text.count > 100 }
        return automatic != detailFlipped
    }

    var selectedRow: Row? { rows.first { $0.language == selected } }

    /// The entry of the selected row.
    var entry: DictionaryEntry? { entries[selected] }

    /// Tab has something to take.
    var hasSuggestion: Bool { layoutFix != nil || correction != nil }

    /// The text of the selected row, when there is something to copy.
    var selectedText: String? {
        guard let row = selectedRow, row.state == .done || row.state == .typed, !row.text.isEmpty else { return nil }
        return row.text
    }

    var learnEntry: LearnEntry? {
        guard !rows.isEmpty, rows.allSatisfy({ $0.state == .done || $0.state == .typed }) else { return nil }
        let texts = Dictionary(uniqueKeysWithValues: rows.map { ($0.language, $0.text) })
        // The entry of "we lose" is that of "lose": its pronunciation does not fit the card.
        let english = rows.first { $0.language == .en }.flatMap(oneWord)
        return LearnEntry(source: source, texts: texts, pronunciation: english == nil ? nil : entries[.en]?.pronunciation)
    }

    func move(_ step: Int) {
        guard let index = rows.firstIndex(where: { $0.language == selected }), !rows.isEmpty else { return }
        selected = rows[(index + step + rows.count) % rows.count].language
    }

    func force(_ language: Language) {
        forcedSource = language
        translateNow()
    }

    /// Tab: the corrected text (of the layout fix, when there is one) goes into the field.
    func takeCorrection() {
        if let correction { text = correction.text } else if let layoutFix { text = layoutFix }
    }

    func translateNow(asTyped: Bool = false) {
        task?.cancel()
        task = Task { await run(asTyped: asTyped) }
    }

    /// For MemoryCheck: one translation, awaited.
    func translateAndWait(_ text: String) async {
        self.text = text
        task?.cancel()
        await run(asTyped: false)
    }

    private func textChanged() {
        task?.cancel()
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            forcedSource = nil
            clear()
            return
        }
        MemoryLog.note("typed \(text.count) chars")
        let delay = TranslateTiming.delay(for: text)
        task = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await run(asTyped: false)
        }
    }

    private func clear() {
        rows = []
        correction = nil
        layoutFix = nil
        entries = [:]
        synonyms = [:]
        problem = nil
        detailFlipped = false
    }

    /// `hint`: the language DeepL detected when the local guess was wrong.
    private func run(asTyped: Bool, hint: Language? = nil) async {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return clear() }
        // Wrong keyboard layout first: then the swapped text is what gets translated.
        layoutFix = asTyped || forcedSource != nil ? nil : SpellService.layoutFix(raw)
        let typed = layoutFix ?? raw
        let source = forcedSource ?? hint ?? LanguageGuess.guess(typed)
        let fixed = SpellService.correct(typed, language: source)
        // A layout fix can still hold typos ("prinounciation"): the correction goes on top of it.
        correction = !asTyped && fixed.isChanged ? fixed : nil
        let input = correction?.text ?? typed
        problem = nil
        let key = settings.deepLKey
        guard !key.isEmpty || settings.settings.engine == .mock else {
            rows = []
            problem = .noKey
            return
        }
        MemoryLog.note("checked spelling")
        layout(source: source, input: input)
        let results = await translate(input, into: targets(source), from: forcedSource ?? hint, key: key)
        guard !Task.isCancelled else { return }
        // DeepL knows better than the guess: start again from the language it found (once).
        if forcedSource == nil, hint == nil,
           let detected = results.compactMap({ try? $0.1.get().detected }).first, detected != source {
            return await run(asTyped: asTyped, hint: detected)
        }
        MemoryLog.note("DeepL answered")
        apply(results)
        if results.allSatisfy({ (try? $0.1.get()) == nil }), let first = results.first, case .failure(let error) = first.1,
           !(error is DeepL.Failure) {
            problem = .other(error.localizedDescription)
        }
        lookUp()
        MemoryLog.note("dictionaries")
        await findSynonyms(key: key)
        MemoryLog.note("translated \(input.count) chars")
    }

    private func targets(_ source: Language) -> [Language] { Language.allCases.filter { $0 != source } }

    /// Rows in EN, PL, RU order; the source row holds the input, the others keep their last text while they load.
    private func layout(source: Language, input: String) {
        self.source = source
        rows = Language.allCases.map { language in
            if language == source { return Row(language: language, text: input, state: .typed) }
            let old = rows.first { $0.language == language && $0.state == .done }
            return Row(language: language, text: old?.text ?? "", state: .loading)
        }
        if selected == source || !rows.contains(where: { $0.language == selected }) {
            selected = targets(source).first ?? .en
        }
    }

    private func apply(_ results: [(Language, Result<DeepL.Translation, Error>)]) {
        for (language, result) in results {
            guard let index = rows.firstIndex(where: { $0.language == language }), rows[index].state != .typed else { continue }
            switch result {
            case .success(let translation): rows[index].text = translation.text; rows[index].state = .done
            case .failure(let error): rows[index].text = ""; rows[index].state = .failed("\(error is DeepL.Failure ? "\(error)" : error.localizedDescription)")
            }
        }
    }

    private func translate(_ text: String, into languages: [Language], from source: Language?, key: String) async
        -> [(Language, Result<DeepL.Translation, Error>)] {
        let client = settings.settings.translationEngine
        return await withTaskGroup(of: (Language, Result<DeepL.Translation, Error>).self) { group in
            for language in languages {
                group.addTask { await Self.translation(text, to: language, from: source, key: key, client: client) }
            }
            var all: [(Language, Result<DeepL.Translation, Error>)] = []
            for await result in group { all.append(result) }
            return all
        }
    }

    /// One child task's work, kept out of the closure: with Swift 6.4.2's optimizer (release only), the inline
    /// closure capturing an `any TranslationEngine` tagged every result with the first language, so the PL
    /// translation landed in the EN row and the PL row kept loading.
    private static func translation(_ text: String, to language: Language, from source: Language?, key: String,
                                    client: any TranslationEngine) async -> (Language, Result<DeepL.Translation, Error>) {
        do { return (language, .success(try await client.translate(text, to: language, from: source, key: key))) }
        catch { return (language, .failure(error)) }
    }

    /// The row's text when it is one word (translated or typed).
    private func oneWord(_ row: Row) -> String? {
        guard row.state == .done || row.state == .typed else { return nil }
        let word = row.text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !word.isEmpty, !word.contains(" "), word.count <= 40 else { return nil }
        return word
    }

    /// The dictionary entry of each row that holds one word, from a dictionary of its language.
    private func lookUp() {
        var found: [Language: DictionaryEntry] = [:]
        for row in rows where settings.settings.dictionaries.contains(row.language) {
            guard let word = row.language == .en ? englishWord() : oneWord(row) else { continue }
            found[row.language] = DictionaryService.entry(for: word.lowercased(), language: row.language,
                                                          pronunciation: settings.settings.pronunciation)
        }
        entries = found
    }

    /// The English word for the dictionary and synonyms: the English row's one word or, when the typed word
    /// became a phrase ("теряем" → "we lose"), the phrase's one content word ("lose").
    private func englishWord() -> String? {
        guard let englishRow = rows.first(where: { $0.language == .en }) else { return nil }
        if let word = oneWord(englishRow) { return word }
        guard englishRow.state == .done, let typed = rows.first(where: { $0.state == .typed }), oneWord(typed) != nil
        else { return nil }
        return Synonyms.headword(of: englishRow.text)
    }

    /// English synonyms from the thesaurus at once; Polish and Russian ones are DeepL's translations of them.
    private func findSynonyms(key: String) async {
        guard settings.settings.synonyms, let english = englishWord() else { return synonyms = [:] }
        let base = DictionaryService.synonyms(of: english.lowercased())
        guard !base.isEmpty else { return synonyms = [:] }
        var found: [Language: [String]] = [.en: base]
        synonyms = found
        let client = settings.settings.translationEngine
        let cache = synonymCache
        let body = entries[.en]?.body
            ?? DictionaryService.entry(for: english.lowercased(), language: .en, pronunciation: settings.settings.pronunciation)?.body
        let context = Synonyms.context(word: english, body: body)
        async let polish = Self.translated(base, to: .pl, word: english, context: context, client: client, key: key, cache: cache)
        async let russian = Self.translated(base, to: .ru, word: english, context: context, client: client, key: key, cache: cache)
        let results = await [(Language.pl, polish), (Language.ru, russian)]
        guard !Task.isCancelled else { return }
        for (language, list) in results {
            guard let list, let row = rows.first(where: { $0.language == language }) else { continue }
            synonymCache["\(language.rawValue):\(english.lowercased())"] = list
            found[language] = Synonyms.distinct(list, excluding: row.text, limit: 6)
        }
        synonyms = found
    }

    /// DeepL's translations of the English synonyms, nil when the request fails.
    private static func translated(_ base: [String], to language: Language, word: String, context: String,
                                   client: any TranslationEngine, key: String, cache: [String: [String]]) async -> [String]? {
        if let hit = cache["\(language.rawValue):\(word.lowercased())"] { return hit }
        guard let translations = try? await client.translate(base, to: language, from: .en, key: key, context: context)
        else { return nil }
        return Synonyms.translatedOnly(sources: base, translations: translations)
    }
}
