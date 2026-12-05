import Foundation
import Testing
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
    }
}

@Suite struct LayoutFixTests {
    /// A toy spell checker: knows a few words per language.
    private let known: [Language: Set<String>] = [
        .en: ["safari", "hello", "world", "cat"],
        .pl: ["kot"],
        .ru: ["привет", "мир", "кот"],
    ]
    private func misspelled(_ text: String, _ language: Language) -> Int {
        words(text).filter { !(known[language] ?? []).contains($0.lowercased()) }.count
    }
    private func words(_ text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter }).map(String.init)
    }
    private func suggest(_ text: String) -> String? {
        LayoutFix.suggestion(for: text, misspelled: misspelled, words: { words($0).count })
    }

    @Test func swapsBothWaysKeepingCase() {
        #expect(LayoutFix.swapped("Ghbdtn")?.text == "Привет")
        #expect(LayoutFix.swapped("Ghbdtn")?.language == .ru)
        #expect(LayoutFix.swapped("ЫФАФКШ")?.text == "SAFARI")
        #expect(LayoutFix.swapped("123") == nil)
    }

    @Test func punctuationKeysAreLettersOnlyInsideWords() {
        #expect(LayoutFix.swapped("Ghbdtn, rfr ltkf?")?.text == "Привет, как дела?")
        #expect(LayoutFix.swapped("k.,jdm")?.text == "любовь")
        #expect(LayoutFix.swapped("[jhjij.")?.text == "хорошо.")
    }

    @Test func suggestsOnlyWhenTheSwapReadsBetter() {
        #expect(suggest("ghbdtn vbh") == "привет мир")
        #expect(suggest("ыфафкш") == "safari")
        #expect(suggest("hello world") == nil)
        #expect(suggest("привет") == nil)
        #expect(suggest("qqq zzz") == nil)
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
