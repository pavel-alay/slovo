# Slovo: design

A macOS menu bar app that translates between English, Polish and Russian while you type, through DeepL.
Bundle id `by.alay.slovo`. Built on BobukKit, vendored in `Vendor/BobukKit`.

## Decisions

| Topic | Decision |
|---|---|
| Scope | Live translation between EN, PL and RU. No history, no other languages. |
| Opening | Launching Slovo while it runs shows the panel, so a launcher can open it. A global hotkey and "click on the menu bar icon opens the panel" are settings, off by default. |
| Field on open | The last text, selected: typing replaces it. After the panel was closed for `forgetAfterMinutes` (default 15, 0 = never; a Settings picker) the field starts empty. |
| Rows | The row of the language you typed shows your text (corrected); the other two show translations. Two DeepL requests per pause. |
| Timing | 200 ms after a pause when the text is longer than 15 characters, 500 ms otherwise. Return translates at once. A new keystroke cancels requests in flight. |
| Return | Return copies the selected row and closes; ⌘Return pastes it into the app you were in. A setting swaps the two. Pasting needs the Accessibility permission. |
| Correction | macOS spell checker (NSSpellChecker) in the detected language (EN, PL or RU). Slovo translates the corrected text and shows a "Corrected:" line with the changed words marked. Tab puts the correction into the field; ⌥Return translates what you typed instead. |
| Wrong layout | Word by word, between the keyboard layouts enabled in macOS (key maps from `UCKeyTranslate`, so QWERTY, Colemak, ЙЦУКЕН and custom layouts alike). A word the spell checker does not know, and that does not look technical, is typed again on each other layout; the first known result replaces it, or else the result nearest to a spell-checker suggestion when the word as typed is further from its own (a typo on the wrong layout). The spelling correction then applies to the fixed text. Slovo translates the fixed text and shows a "Layout:" line; Tab puts it into the field, ⌥Return translates what you typed. Details in the README. |
| Dictionary | Each row that holds one word gets an entry from a dictionary of its language (the English row of a one-word source translated as a phrase: the entry of its only content word, "we lose" → "lose", without pronunciation on the learned card): New Oxford American (or Oxford Dictionary of English), Uniwersalny słownik języka polskiego, Толковый словарь русского языка; the Oxford bilingual dictionaries when those are missing. The detail pane shows the selected row's entry. No speech. |
| Network | `proxy`: `none` (default: direct, like curl, which does not read the macOS proxy settings) or `system` (Apple's URLSession applies the macOS proxy settings, PAC included); a proxy's own error page is reported as the proxy's, not as a refused key. |
| Engine | `engine`: `deepl` (default) or `mock`, a built-in word table for tests without a key or network. |
| Dictionary languages | `dictionaries` in `config.json` (default EN, PL, RU) picks which rows get an entry; toggles in Settings › Dictionary. |
| Synonyms | For one word (or a one-word source whose English is a phrase: its only content word, lemmatized, "we lose" → "lose"): English from the macOS thesaurus (first sense, single words first, no labelled or capitalized items); Polish and Russian are DeepL translations of those with `context` (the word and its first dictionary sense, so "delivery" is not "dostawa"), one request per language, cached per session. A setting, on by default. Shown after the row text on the same line. |
| Learn | Off by default. When on, ⌘L appends the entry to an Anki-ready CSV; ⌘L again on a saved entry removes it. Settings has "Reveal in Finder". |
| DeepL key | Entered in Settings, saved in `config.json` (mode 600). The Keychain may come back later. Keys ending in `:fx` use `api-free.deepl.com`, others `api.deepl.com`. |
| Network | URLSession; the macOS proxy settings only with `"proxy": "system"`. |
| Launch at login | A setting, off by default. |
| Appearance | `appearance` (system, light, dark) and `theme` (BobukKit `ThemePaletteConfig` and presets) in `config.json`, edited in Settings with BobukKit's `ThemeSettingsFormRows`. The `ThemeStore` mirrors the config both ways; `config.json` is watched, so hand edits apply at once. |

## Approach

Native AppKit menu bar app (`LSUIElement`, no Dock icon) with SwiftUI inside the panel. BobukKit gives the
panel (`BobukPanel`, `PickerSurfaceView`, `PickerSearchField`, `PickerRow`, `ShortcutFooter`), the Settings
window (`ChromeWindow`, `HostedWindowController`), `LoginItem`, `GlobalHotkeyCenter`,
`AppPaths` and `JSONFileStore`. Expected footprint: 25-40 MB of memory, no CPU while idle.

Considered and dropped:
- SwiftUI `MenuBarExtra` with a popover: no floating centered panel, weaker keyboard focus control,
  and it would not share BobukKit's panel behavior (Esc, focus loss, ⌘C/⌘V in a non-activating panel).

## Panel

<img src="images/panel.png" width="686" alt="The empty panel: the text field and the shortcut footer">

Top to bottom:

1. The text field (`PickerSearchField`), with the last text selected.
2. "Layout: привет" when the text was typed on the wrong layout, otherwise "Corrected: receive the package" with the
   changed words marked, only when the spell checker changed something.
3. Three rows, always in the order EN, PL, RU, without language badges. The source row is marked "typed" and shows the corrected text;
   the others show translations, a spinner while they come, or the error.
4. For one word: the detail pane on the right with the selected row's entry (dictionary name, pronunciation for English).
   For long text (any row over 100 characters) the detail pane shows the selected row in full. ⌘D toggles the pane.
   The pane is always 280 points tall, whatever the entry; longer entries scroll.
5. `ShortcutFooter`: ↩ copy, ⌘↩ paste, ⌘1 EN ⌘2 PL ⌘3 RU, ⇥ take layout fix / correction, ⌘L learn (when learn is on), ⌘D details, ⌘↑ ⌘↓ scroll details, ⌘, settings.

<img src="images/layout-fix-word.png" width="946" alt="All parts at once: the Layout line, three rows with synonyms, the detail pane and the footer">

Esc, ⌘W, a click in another app and ⌘⇥ close the panel; the text stays for the next open. Slovo is the active app
while the panel is open, so another app's panel (Clipbawd, a launcher's menu) can take the keyboard for a while:
the panel stays, Clipbawd's ↩ pastes into it, and the keyboard comes back when that panel closes. Closing gives
the keyboard back to the app you were in.

## Components

`SlovoCore` (pure logic, Foundation and NaturalLanguage only, with tests):

- `LanguageGuess`: Cyrillic letters → RU; Polish letters (ąćęłńóśźż) → PL; otherwise
  `NLLanguageRecognizer` limited to EN and PL, falling back to EN.
- `TranslateTiming`: the delay rule.
- `Correction`: given the text and a spell-check function, returns the corrected text and the changed word ranges.
- `DeepLRequest` / `DeepLResponse`: the form body, the host choice by key, decoding, readable errors
  (403 bad key, 456 quota used up).
- `DictionaryEntry`: splits the plain text of an entry into headword, pronunciation (between `|` marks) and body.
- `LearnCSV`: Anki import header and quoted rows.
- `Settings`: the Codable config, with defaults.

`Slovo` (the app):

- `AppDelegate`: status item and its menu (Show, Settings, Quit), reopen → show the panel, hotkey registration.
- `TranslatorModel` (`@MainActor`): text, correction, rows, the pending task; runs the timing rule and cancels
  older requests.
- `TranslatorPanel`: `BobukPanel` with the SwiftUI view.
- `DeepLClient`: `URLSession` with the system settings, one request per target language, in parallel.
- `SpellService`: `NSSpellChecker` behind the function `Correction` takes.
- `DictionaryService`: Dictionary Services; picks the English dictionary by name through
  `DCSCopyAvailableDictionaries` (undocumented, stable for years, checked on this Mac). Falls back to
  `DCSCopyTextDefinition` with the default dictionaries when the private symbols are missing.
- `Paster`: puts the text on the clipboard, activates the previous app, sends ⌘V, puts the old clipboard back.
- `LearnStore`: appends and removes CSV rows.
- `SettingsWindow`: `ChromeWindow` with the key, openers, hotkey, Return behavior, learn (with Reveal in Finder)
  and launch at login.

## Files

- Settings: `~/.config/slovo/config.json` (`AppPaths`, `SLOVO_CONFIG` overrides it for tests and manual checks).
- Learn list: `~/.config/slovo/learn.csv`.
- DeepL key: in `config.json` (`deepLKey`), the file readable by the user only.

## Errors

- No key: the rows are replaced by "Add your DeepL key in Settings" with a button that opens Settings.
- DeepL error: the message in the row that failed; other rows still show.
- No network: one line above the rows; the next keystroke tries again.
- Accessibility not granted on ⌘Return: the text is copied instead and a toast says how to allow pasting.

## Testing

- `swift test` for `SlovoCore`: language guess, timing, correction ranges, DeepL encoding and errors,
  entry parsing (with real entry text from this Mac), CSV quoting.
- Manual checks with `SLOVO_CONFIG=/tmp/slovo-check/config.json`, never the real config.
- No test calls DeepL; the client gets a fake transport.

## Settled after the mockup

1. **Pronunciation** is a setting: New Oxford American Dictionary (`rəˈsēv`, its own respelling, default) or
   Oxford Dictionary of English (British IPA `rɪˈsiːv`).
2. **Anki card front** is a setting: English (default; back: PL, RU, pronunciation) or what you typed.
3. **Ambiguous words**: ⌘1 / ⌘2 / ⌘3 force the source language to EN / PL / RU until the field is cleared.
