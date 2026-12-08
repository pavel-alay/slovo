# Slovo

A macOS menu bar app that translates between English, Polish and Russian through DeepL while you type.
Built on BobukKit. The design and its decisions are in [docs/design.md](docs/design.md).

<img src="docs/images/dictionary.png" width="946" alt="Slovo translating the Polish word słowo into English and Russian, with synonyms and the English dictionary entry">

## Build

```sh
swift build -c release   # .build/release/Slovo
swift test               # SlovoCore
```

Settings, including the DeepL key, are in `~/.config/slovo/config.json` (mode 600). `SLOVO_CONFIG` points
to another file for manual checks.

- `"proxy": "none"` (default) connects directly, like curl, which does not read the macOS proxy settings.
  `"system"` lets Apple's networking component (URLSession) apply them, an auto-configuration (PAC) script
  included (Settings › Network). When a proxy answers with its own error page, Slovo says so instead of
  blaming the key.
- `"engine": "mock"` translates from a small built-in word table (cat, word, house, run, pronunciation, …;
  anything else comes back as `[PL] text`): no key, no network, no quota. For tests.

Memory check: with `{"engine": "mock"}` in a temporary config,
`SLOVO_CONFIG=/tmp/x/config.json SLOVO_MEMORY_CHECK="kot,run" .build/release/Slovo` puts each word into the
real panel (on screen at 2% opacity, click-through, never key or active) and prints the footprint after each
step. `SLOVO_MEMORY_PAUSE="DeepL answered"` holds it there for 15 s, for `heap`, `vmmap` or `malloc_history`.
In normal use the footprint is logged under the `memory` category.

## Appearance

Settings › Appearance picks System, Light or Dark and a theme, with BobukKit's presets and custom colors.
The choice is saved in `config.json` as BobukKit's `ThemePaletteConfig`:

```json
"appearance": "dark",
"theme": {
  "light": { "preset": "nord", "panel": "#eceff4", "accent": "#4c749c" },
  "dark":  { "preset": "nord", "panel": "#2e3440", "accent": "#88c0d0" }
}
```

`panel` and `accent` are required; `ink`, `muted`, `surface`, `border`, `selection`, `link`, `success` and
`danger` are optional. Presets: amber (default), sage, ocean, clay, catppuccin, tokyo-night, kanagawa,
everforest, rose-pine, flexoki, nord, dracula, gruvbox, solarized. A side with an invalid color falls back
to Amber; a `theme` or `appearance` that does not parse is ignored, and the rest of the file still loads.
Slovo watches `config.json`: hand edits apply at once.

## Keys

| Key | Action |
|---|---|
| ↑ ↓ | Select a row |
| ↩ / ⌘↩ | Copy / paste the selected row (swapped by a setting) |
| ⌥↩ | Translate what you typed, without the layout fix or the correction |
| ⇥ | Put the layout fix or the correction into the field |
| ⌘1 ⌘2 ⌘3 | Treat the text as English / Polish / Russian until the field is cleared |
| ⌘D | Show or hide the detail pane |
| ⌘↑ ⌘↓ | Scroll the detail pane |
| ⌘L | Learn: add the entry to `learn.csv`, or remove it (when learn is on) |
| ⌘O | Open the word in Dictionary.app |
| ⌘, | Settings |
| Esc, ⌘W | Close; a click in another app or ⌘⇥ closes too |

The panel stays open while another app's panel has the keyboard: Clipbawd's ↩ pastes into Slovo's field, and
the keyboard comes back when that panel closes.

## Language detection

Each pause in typing (200 ms for text longer than 15 characters, 500 ms otherwise) runs
these steps in order. Nothing leaves the Mac before step 4.

### 1. Wrong keyboard layout

Text typed while the wrong layout was active ("ghbdtn" for "привет", "ыфафкш" for "safari") is fixed
word by word. It follows the base detector of [keyswitch](https://github.com/olegius88/keyswitch),
without its statistical models.

<img src="docs/images/layout-fix-phrase.png" width="686" alt="руддщ цщкдв typed on the Russian layout, fixed to hello world and translated">

- **Layouts.** The layouts enabled in System Settings › Keyboard › Input Sources, read again each time
  the panel opens. For each one Slovo asks macOS (`UCKeyTranslate`) what every key of the main block gives,
  unmodified, with Shift, with Option and with both. QWERTY, Colemak, Dvorak, ЙЦУКЕН (Russian - PC or
  the Mac Russian layout), Polish Pro and custom layouts all work the same way. Fixes happen only between
  layouts that are enabled; with one layout there is nothing to fix.
- **Words that stay as typed:**
  - words the spell checker knows (Russian for Cyrillic words, English or Polish for the others);
  - technical words: with digits, `_`, `@`, `/` or `\`, camelCase, or all capitals (`API`, `URL`).
- **Other words** are typed again on every other enabled layout: same keys, same Shift and Option.
  The first result the spell checker knows replaces the word. Case comes along with Shift:
  "Ghbdtn" becomes "Привет".
- **Typos on the wrong layout.** When no result is a known word, the result nearest to one of the spell
  checker's suggestions is taken: at most one edit per five letters (at least one), and only when the word
  as typed is further from its own suggestions. "зкштщгтсшфешщт" becomes "prinounciation", and step 3
  corrects it to "pronunciation". A typo typed on the right layout ("превет", "recieve") stays for step 3.
  Words shorter than four letters need an exact match.
- **Punctuation keys** are letters on some layouts ("," is "б" on ЙЦУКЕН). Inside a word they are
  always typed again ("k.,jdm" → "любовь"). At the start or end of a word they change only into a
  letter, and only when that gives a known word: "Ghbdtn," → "Привет,", "[jhjij." → "хорошо.",
  "ltkf?" → "дела?".
- **One-letter words** change only when a longer word in the same text changed, so "z" alone stays
  but "z nt,z k.,k." becomes "я тебя люблю" on ЙЦУКЕН.

When a word changes, the panel shows a "Layout:" line ("Layout, corrected:" when step 3 also changed
something) and Slovo works with the fixed text. ⇥ puts it into the field; ⌥↩ translates what you typed.

### 2. Source language

The local guess, from the (fixed) text:

1. No letters: English.
2. At least half of the letters are Cyrillic: Russian.
3. Any Polish letter (ą ć ę ł ń ó ś ź ż): Polish.
4. Otherwise Apple's NaturalLanguage recognizer, limited to English and Polish: Polish when it is more
   than 60% sure, English otherwise. Polish without diacritics ("dzien dobry") is recognized here.

⌘1, ⌘2 and ⌘3 replace the guess with English, Polish or Russian until the field is cleared. Use them for
words that are the same in two languages ("kot", "most").

### 3. Spelling

The macOS spell checker (`NSSpellChecker`) checks the text in the guessed language and replaces each
misspelled word with its best guess. When anything changes, the panel shows a "Corrected:" line with the
changed words marked, and Slovo translates the corrected text. ⇥ puts the correction into the field;
⌥↩ translates what you typed. After a layout fix the spelling is checked on the fixed text, and the
line reads "Layout, corrected:".

### 4. DeepL

Slovo sends the text to DeepL twice, once for each of the other two languages, without a source
language (unless ⌘1-⌘3 set one). When DeepL detects a different language than the local guess, Slovo
starts over once with DeepL's language as the source: the rows, the spelling check and the dictionaries
follow it.

### 5. Dictionaries

Each row that holds a single word gets an entry from a macOS dictionary of its language; the detail pane
shows the entry of the selected row. When one typed word becomes an English phrase ("теряем" → "we lose"), the
English row gets the entry of the phrase's only content word ("lose"), as for synonyms below; a learned card then
has no pronunciation, which would not fit the phrase.

<img src="docs/images/layout-fix-word.png" width="946" alt="еуые fixed to test, with the Polish row selected and its Uniwersalny słownik języka polskiego entry">

| Language | Dictionary, then the fallback |
|---|---|
| English | New Oxford American Dictionary, or Oxford Dictionary of English when British pronunciation is set (falls back to the American one when it is not downloaded) |
| Polish | Uniwersalny słownik języka polskiego, then Oxford PWN Polish-English |
| Russian | Толковый словарь русского языка, then Oxford Russian Dictionary |

Dictionaries are downloaded in Dictionary.app › Settings. Settings › Dictionary › "Entries for" picks the
languages that get entries (`"dictionaries": ["EN", "PL", "RU"]` in `config.json`, all three by default).

### 6. Synonyms

When the English row holds one word, each row shows up to six synonyms after its text (`≈ …`). When one typed
word becomes an English phrase ("теряем" → "we lose"), the synonyms are those of the phrase's only content word, in
its dictionary form ("lose"); a phrase with more than one ("a big house") gets none.

- English: the first sense of the word in Oxford American Writer's Thesaurus (or Oxford Thesaurus of
  English), single words first. Labelled synonyms (informal, archaic, Brit. …) and names are left out.
- Polish and Russian: macOS has no thesaurus for them, so Slovo sends the English synonyms to DeepL in one
  request per language (a few dozen characters of quota) and shows the distinct translations. The request
  carries DeepL's `context`: the word and its first sense from the English dictionary. Without it each synonym
  is translated alone and takes its most common meaning ("delivery" of pronunciation became "dostawa",
  shipping); with it, "wymawianie". Translations DeepL gives back in English are dropped. Answers are
  kept for the session, so retyping a word costs nothing.

Settings › Dictionary › "Synonyms of one word" (`synonyms` in `config.json`) turns them off.
