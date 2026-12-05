import Foundation
import Testing
import BobukCore
@testable import SlovoCore

@Suite struct LanguageTests {
    @Test func guessesByScriptAndLetters() {
        #expect(LanguageGuess.guess("получить посылку") == .ru)
        #expect(LanguageGuess.guess("кот") == .ru)
        #expect(LanguageGuess.guess("odebrać paczkę") == .pl)
        #expect(LanguageGuess.guess("receive the package tomorrow") == .en)
        #expect(LanguageGuess.guess("123 !") == .en)
        #expect(LanguageGuess.guess("") == .en)
    }

    @Test func deepLCodes() {
        #expect(Language.en.deepLTarget == "EN-US")
        #expect(Language.pl.deepLTarget == "PL")
        #expect(Language(deepL: "EN") == .en)
        #expect(Language(deepL: "ru") == .ru)
        #expect(Language(deepL: "DE") == nil)
    }

    @Test func timingFollowsTextLength() {
        #expect(TranslateTiming.delay(for: "short") == .milliseconds(500))
        #expect(TranslateTiming.delay(for: "a sentence longer than fifteen") == .milliseconds(200))
        #expect(TranslateTiming.delay(for: "   fifteen chars!!  ") == .milliseconds(500))
    }
}

@Suite struct CorrectionTests {
    @Test func marksReplacedWords() {
        let text = "recieve the pakage"
        let c = Correction.apply([
            Misspelling(range: NSRange(location: 12, length: 6), replacement: "package"),
            Misspelling(range: NSRange(location: 0, length: 7), replacement: "receive"),
        ], to: text)
        #expect(c.text == "receive the package")
        #expect(c.isChanged)
        #expect(c.segments == [.init("receive", changed: true), .init(" the ", changed: false), .init("package", changed: true)])
    }

    @Test func noMisspellingsKeepsText() {
        let c = Correction.apply([], to: "fine text")
        #expect(c.text == "fine text")
        #expect(!c.isChanged)
    }

    @Test func ignoresOverlapsAndRangesOutside() {
        let c = Correction.apply([
            Misspelling(range: NSRange(location: 0, length: 3), replacement: "one"),
            Misspelling(range: NSRange(location: 1, length: 3), replacement: "x"),
            Misspelling(range: NSRange(location: 50, length: 2), replacement: "y"),
        ], to: "oen two")
        #expect(c.text == "one two")
    }

    @Test func utf16Ranges() {
        let c = Correction.apply([Misspelling(range: NSRange(location: 3, length: 3), replacement: "кот")], to: "😀 кто")
        #expect(c.text == "😀 кот")
    }
}

@Suite struct DeepLTests {
    @Test func hostByKey() {
        #expect(DeepL.host(forKey: "abc:fx") == "api-free.deepl.com")
        #expect(DeepL.host(forKey: "abc") == "api.deepl.com")
    }

    @Test func requestBody() throws {
        let r = DeepL.request(text: "a&b ą", target: .en, source: .pl, key: "k:fx")
        #expect(r.url?.absoluteString == "https://api-free.deepl.com/v2/translate")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "DeepL-Auth-Key k:fx")
        #expect(String(decoding: try #require(r.httpBody), as: UTF8.self) == "text=a%26b%20%C4%85&target_lang=EN-US&source_lang=PL")
        let auto = DeepL.request(text: "x", target: .ru, source: nil, key: "k")
        #expect(String(decoding: try #require(auto.httpBody), as: UTF8.self) == "text=x&target_lang=RU")
    }

    @Test func decodesAndFails() throws {
        let t = try DeepL.decode(Data(#"{"translations":[{"detected_source_language":"PL","text":"cat"}]}"#.utf8))
        #expect(t == DeepL.Translation(text: "cat", detected: .pl))
        #expect(throws: DeepL.Failure("DeepL: unexpected answer")) { try DeepL.decode(Data("{}".utf8)) }
        #expect(DeepL.failure(status: 456, body: Data()).description == "DeepL: quota used up (456)")
        #expect(DeepL.failure(status: 400, body: Data(#"{"message":"Bad request"}"#.utf8)).description == "DeepL: Bad request")
        #expect(DeepL.failure(status: 500, body: Data()).description == "DeepL: HTTP 500")
    }
}

@Suite struct DictionaryEntryTests {
    // Real entry text from New Oxford American Dictionary on macOS 27.
    @Test func parsesHeadwordPronunciationAndSenses() {
        let e = DictionaryEntry.parse("receive re·ceive | rəˈsēv | verb [with object] 1 be given something: she received her prize. • take delivery of (something). 2 suffer: the event received coverage. PHRASES be at the receiving end", word: "receive")
        #expect(e.headword == "re·ceive")
        #expect(e.pronunciation == "rəˈsēv")
        #expect(e.body == "verb [with object]\n1 be given something: she received her prize.\n• take delivery of (something).\n2 suffer: the event received coverage.\n\nPHRASES be at the receiving end")
    }

    @Test func homographNumberIsNotTheHeadword() {
        let e = DictionaryEntry.parse("cat 1 | kat | noun 1 a small domesticated mammal.", word: "cat")
        #expect(e.headword == "cat")
        #expect(e.pronunciation == "kat")
    }

    @Test func keepsLaterPipes() {
        let e = DictionaryEntry.parse("run | rən | verb (, running | ˈrəniNG |) 1 move fast.", word: "run")
        #expect(e.pronunciation == "rən")
        #expect(e.body.hasPrefix("verb (, running | ˈrəniNG |)"))
    }

    @Test func noPronunciation() {
        let e = DictionaryEntry.parse("plain text only", word: "plain")
        #expect(e == DictionaryEntry(headword: "plain", pronunciation: nil, body: "plain text only"))
    }
}

@Suite struct LearnCSVTests {
    private let entry = LearnEntry(source: .ru, texts: [.en: "cat", .pl: "kot", .ru: "кот \"x\""], pronunciation: "kat")

    @Test func englishFront() {
        #expect(LearnCSV.row(entry, front: .english) == #""cat","PL: kot<br>RU: кот ""x""<br>EN | kat |""#)
    }

    @Test func typedFront() {
        #expect(LearnCSV.row(entry, front: .typed) == #""кот ""x""","EN: cat<br>PL: kot<br>EN | kat |""#)
    }

    @Test func addFindRemove() {
        var csv = LearnCSV.adding(LearnCSV.row(entry, front: .english), to: "")
        #expect(csv.hasPrefix(LearnCSV.header))
        csv = LearnCSV.adding(#""dog","PL: pies""#, to: csv)
        #expect(LearnCSV.fronts(in: csv) == ["cat", "dog"])
        csv = LearnCSV.removing(front: "cat", from: csv)
        #expect(LearnCSV.fronts(in: csv) == ["dog"])
        #expect(csv.hasPrefix(LearnCSV.header))
    }

    @Test func escapesHTML() {
        let e = LearnEntry(source: .en, texts: [.en: "a<b", .pl: "x&y\nz"], pronunciation: nil)
        #expect(LearnCSV.row(e, front: .english) == #""a<b","PL: x&amp;y<br>z""#)
    }
}

@Suite struct SettingsTests {
    @Test func missingKeysTakeDefaults() throws {
        let s = try JSONDecoder().decode(SlovoSettings.self, from: Data(#"{"learnEnabled":true,"returnAction":"paste"}"#.utf8))
        var expected = SlovoSettings()
        expected.learnEnabled = true
        expected.returnAction = .paste
        #expect(s == expected)
        #expect(s.openOnReopen && !s.launchAtLogin && s.pronunciation == .american)
        #expect(s.dictionaries == [.en, .pl, .ru])
        let english = try JSONDecoder().decode(SlovoSettings.self, from: Data(#"{"dictionaries":["EN"]}"#.utf8))
        #expect(english.dictionaries == [.en])
    }
}

@Suite struct EngineAndProxyTests {
    @Test func mockTranslatesFromItsTable() {
        #expect(MockTranslator.translate("Kot", to: .en, from: nil) == DeepL.Translation(text: "cat", detected: .pl))
        #expect(MockTranslator.translate("receive", to: .ru, from: nil).text == "получить")
        #expect(MockTranslator.translate("good morning", to: .pl, from: nil) == DeepL.Translation(text: "[PL] good morning", detected: .en))
    }

    @Test func aProxyPageIsNotAKeyProblem() {
        let html = Data("<html><head>Access denied</head></html>".utf8)
        #expect(DeepL.failure(status: 403, body: html, server: "SomeProxy/1.0").description
                == #"Blocked by a proxy (403), not DeepL: set "proxy": "none" in config.json"#)
        #expect(DeepL.failure(status: 403, body: Data(#"{"message":"Forbidden"}"#.utf8)).description == "DeepL: the key was refused (403)")
    }

    @Test func defaults() throws {
        let s = try JSONDecoder().decode(SlovoSettings.self, from: Data(#"{"proxy":"system","engine":"warp"}"#.utf8))
        #expect(s.proxy == .system)
        #expect(s.engine == .deepl)
        #expect(SlovoSettings().proxy == .none)
    }
}

@Suite struct SynonymTests {
    // Real entry text from Oxford American Writer's Thesaurus on macOS 27.
    @Test func firstSenseOfAThesaurusEntry() {
        let receive = "receive verb 1 Tony received his award at a gala lunch in Washington, D.C. | they received $650 in damages. be given, be presented with, be awarded, collect, accept, have conferred on one; get, obtain, gain; informal cop. ANTONYMS give, present. 2 she received a letter. be sent, be in receipt of."
        #expect(Synonyms.parse(receive, word: "receive") == ["collect", "accept", "get", "obtain", "gain", "be given"])
        let big = "big adjective 1 a big yard | big buildings. large, sizeable, of considerable size, substantial, good-size(d), great; informal whopping. 2 a big man. well built."
        #expect(Synonyms.parse(big, word: "big", limit: 10) == ["large", "sizeable", "substantial", "great", "of considerable size"])
    }

    @Test func contextCarriesTheFirstSense() {
        #expect(Synonyms.context(word: "pronunciation", body: "noun the way in which a word is pronounced: spelling does not")
                == #"Synonyms of the English word "pronunciation" (noun the way in which a word is pronounced). Each text is one synonym, in this sense."#)
        #expect(Synonyms.context(word: "receive", body: "verb [with object]\n1 be given something: she received")
                == #"Synonyms of the English word "receive" (verb [with object] 1 be given something). Each text is one synonym, in this sense."#)
        #expect(Synonyms.context(word: "cat", body: nil) == #"Synonyms of the English word "cat". Each text is one synonym, in this sense."#)
        let r = DeepL.request(texts: ["x"], target: .pl, source: .en, key: "k", context: "a b")
        #expect(String(decoding: r.httpBody ?? Data(), as: UTF8.self).hasSuffix("&context=a%20b"))
    }

    @Test func headwordOfAPhrase() {
        #expect(Synonyms.headword(of: "we lose") == "lose")
        #expect(Synonyms.headword(of: "I'm losing") == "lose")
        #expect(Synonyms.headword(of: "they forgot") == "forget")
        #expect(Synonyms.headword(of: "the cat") == "cat")
        #expect(Synonyms.headword(of: "a big house") == nil)
        #expect(Synonyms.headword(of: "to run away") == nil)
    }

    @Test func untranslatedSynonymsAreDropped() {
        #expect(Synonyms.translatedOnly(sources: ["dart", "rush", "Get"], translations: ["мчаться", "rush", "get"]) == ["мчаться"])
    }

    @Test func distinctKeepsOrder() {
        #expect(Synonyms.distinct(["otrzymać", "Otrzymać", "dostać", "receive", "", "odebrać."], excluding: "RECEIVE", limit: 5)
                == ["otrzymać", "dostać", "odebrać"])
    }

    @Test func severalTextsInOneRequest() throws {
        let r = DeepL.request(texts: ["get", "obtain"], target: .pl, source: .en, key: "k:fx")
        #expect(String(decoding: try #require(r.httpBody), as: UTF8.self) == "text=get&text=obtain&target_lang=PL&source_lang=EN")
        let all = try DeepL.decodeAll(Data(#"{"translations":[{"text":"dostać"},{"text":"uzyskać"}]}"#.utf8))
        #expect(all.map(\.text) == ["dostać", "uzyskać"])
    }
}

@Suite struct ThemeSettingsTests {
    @Test func defaultsAndRoundTrip() throws {
        let s = SlovoSettings()
        #expect(s.appearance == .system)
        #expect(s.theme == ThemePaletteConfig(preset: .amber))
        var nord = s
        nord.appearance = .dark
        nord.theme = ThemePaletteConfig(preset: try #require(ThemePreset.named("nord")))
        let back = try JSONDecoder().decode(SlovoSettings.self, from: JSONEncoder().encode(nord))
        #expect(back == nord)
    }

    @Test func aBrokenThemeCostsOnlyTheTheme() throws {
        let s = try JSONDecoder().decode(SlovoSettings.self, from: Data(#"{"appearance":"purple","theme":"nord","learnEnabled":true}"#.utf8))
        #expect(s.appearance == .system)
        #expect(s.theme == ThemePaletteConfig(preset: .amber))
        #expect(s.learnEnabled)
    }
}

@Suite struct LayoutFixTests {
    /// Key code = position in the row strings; shifted keys use modifier 2.
    static func keymap(_ id: String, _ plain: String, _ shifted: String) -> Keymap {
        let keys = plain.enumerated().map { (Keymap.Key(code: UInt16($0.offset), modifiers: 0), $0.element) }
            + shifted.enumerated().map { (Keymap.Key(code: UInt16($0.offset), modifiers: 2), $0.element) }
        return Keymap(id: id, keys: keys)
    }
    static let us = keymap("us", "qwertyuiop[]asdfghjkl;'zxcvbnm,./`", "QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>?~")
    static let colemak = keymap("colemak", "qwfpgjluy;[]arstdhneio'zxcvbkm,./`", "QWFPGJLUY:{}ARSTDHNEIO\"ZXCVBKM<>?~")
    static let russian = keymap("ru", "йцукенгшщзхъфывапролджэячсмитьбю.ё", "ЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮ,Ё")

    /// A toy spell checker.
    private static let words: Set<String> = ["safari", "hello", "world", "send", "привет", "мир", "как", "дела",
                                             "любовь", "хорошо", "я", "тебя", "люблю", "zażółć"]
    private func fix(_ text: String, _ keymaps: [Keymap] = [us, colemak, russian]) -> String? {
        LayoutFix.fix(text, keymaps: keymaps) { Self.words.contains($0.lowercased()) }
    }

    @Test func retypesBetweenLatinAndCyrillic() {
        #expect(fix("ghbdtn vbh") == "привет мир")
        let greeting = fix("Ghbdtn, rfr ltkf?")
        #expect(greeting == "Привет, как дела?", "\(greeting ?? "nil")")
        #expect(fix("ыфафкш") == "safari")
        #expect(fix("k.,jdm [jhjij.") == "любовь хорошо.")
    }

    @Test func retypesBetweenLatinLayouts() {
        // "hello" typed on Colemak while QWERTY was active, and back.
        #expect(fix("hkuu;") == "hello")
        #expect(fix("hfiiy") == "hello")
        #expect(fix("hkssr") == nil)  // no layout makes it a word
        #expect(fix("hello world") == nil)
    }

    @Test func typosOnTheWrongLayout() {
        // "pronunciation" misspelled while ЙЦУКЕН was active; the toy checker suggests the right word.
        let guesses: (String) -> [String] = { $0.lowercased() == "prinounciation" ? ["pronunciation"]
                                                : $0.lowercased() == "превет" ? ["привет"] : [] }
        let fix = { (text: String) in
            LayoutFix.fix(text, keymaps: [Self.us, Self.russian], isWord: { Self.words.contains($0.lowercased()) }, guesses: guesses)
        }
        #expect(fix("зкштщгтсшфешщт") == "prinounciation")
        #expect(fix("превет") == nil)  // a typo in the right layout stays
        #expect(fix("ащщифк") == nil)  // "foobar": no correction near it
        #expect(LayoutFix.editDistance("prinounciation", "pronunciation") == 2)
    }

    @Test func onlyWrongWordsChange() {
        #expect(fix("send ghbdtn") == "send привет")
        #expect(fix("zażółć") == nil)
    }

    @Test func oneLetterWordsFollowTheOthers() {
        #expect(fix("z nt,z k.,k.") == "я тебя люблю")
        #expect(fix("z") == nil)
    }

    @Test func technicalWordsStay() {
        #expect(fix("ghbdtn_1") == nil)
        #expect(fix("GHBDTN") == nil)
        #expect(fix("ghbDtn") == nil)
        #expect(fix("a/ghbdtn") == nil)
    }

    @Test func needsTwoLayouts() {
        #expect(fix("ghbdtn", [Self.us]) == nil)
    }
}

@Suite struct ForgetTests {
    @Test func forgetsAfterTheSetTime() {
        var s = SlovoSettings()
        let closed = Date(timeIntervalSince1970: 1000)
        #expect(!s.forgets(closedAt: closed, now: closed.addingTimeInterval(14 * 60)))
        #expect(s.forgets(closedAt: closed, now: closed.addingTimeInterval(15 * 60)))
        #expect(!s.forgets(closedAt: nil, now: closed))
        s.forgetAfterMinutes = 0
        #expect(!s.forgets(closedAt: closed, now: closed.addingTimeInterval(9999)))
    }
}

@Suite struct DictionaryLanguageTests {
    @Test func russianSectionsGetTheirOwnLines() {
        let e = DictionaryEntry.parse("кот -а́, м. Самец кошки. ФРАЗЫКот наплакал. ПРОИЗВОДНЫЕуменьш. ко́тик", word: "кот", dictionary: "D")
        #expect(e.pronunciation == nil)
        #expect(e.dictionary == "D")
        #expect(e.body == "кот -а́, м. Самец кошки.\n\nФРАЗЫ Кот наплакал.\n\nПРОИЗВОДНЫЕ уменьш. ко́тик")
    }

    @Test func dictionaryOrder() {
        #expect(DictionaryEntry.dictionaries(for: .en, pronunciation: .british) == [DictionaryEntry.britishEnglish, DictionaryEntry.americanEnglish])
        #expect(DictionaryEntry.dictionaries(for: .pl, pronunciation: .american).first == "Uniwersalny słownik języka polskiego")
        #expect(DictionaryEntry.dictionaries(for: .ru, pronunciation: .american).count == 2)
    }
}
