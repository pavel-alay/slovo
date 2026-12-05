import BobukCore
import Foundation

/// `~/.config/slovo/config.json`. Missing keys take their defaults, so older files keep working.
public struct SlovoSettings: Codable, Equatable, Sendable {
    public enum ReturnAction: String, Codable, Sendable {
        /// ↩ copies, ⌘↩ pastes.
        case copy
        /// ↩ pastes, ⌘↩ copies.
        case paste
    }

    public enum Pronunciation: String, Codable, Sendable {
        case american, british
    }

    /// The panel and Settings follow macOS, or stay light or dark.
    public enum Appearance: String, Codable, Sendable, CaseIterable {
        case system, light, dark
    }

    public enum Proxy: String, Codable, Sendable {
        case system, none
    }

    public enum Engine: String, Codable, Sendable {
        case deepl, mock
    }

    public enum LearnFront: String, Codable, Sendable {
        /// Front: the English text; back: the other two and the pronunciation.
        case english
        /// Front: what was typed; back: the other two.
        case typed
    }

    /// Launching Slovo again shows the panel.
    public var openOnReopen = true
    public var hotkeyEnabled = false
    public var hotkey = "option+cmd+t"
    /// A left click on the menu bar icon opens the panel; the menu moves to the right click.
    public var menuClickOpensPanel = false
    public var returnAction = ReturnAction.copy
    public var pronunciation = Pronunciation.american
    public var learnEnabled = false
    public var learnFront = LearnFront.english
    public var launchAtLogin = false
    /// The DeepL API key. The file is written readable by the user only.
    public var deepLKey = ""
    /// When the panel opens after being closed this long, the field starts empty. 0: never.
    public var forgetAfterMinutes = 15
    /// Languages whose one-word rows get a dictionary entry in the detail pane.
    public var dictionaries: [Language] = Language.allCases
    /// Synonyms next to one-word rows: English from the thesaurus, Polish and Russian through DeepL.
    public var synonyms = true
    /// `none`: connect directly, like curl, which does not read the macOS proxy settings. `system`: Apple's
    /// networking (URLSession) applies them, an auto-configuration (PAC) script included.
    public var proxy = Proxy.none
    /// `mock` translates from a small built-in word table: no key, no network, for tests.
    public var engine = Engine.deepl
    public var appearance = Appearance.system
    /// BobukKit's `ThemePaletteConfig`: `{"light": {"preset": "amber", "panel": "#…", "accent": "#…", …}, "dark": {…}}`.
    /// Settings › Appearance writes it; an invalid side falls back to Amber.
    public var theme = ThemePaletteConfig(preset: .amber)

    public init() {}

    /// True when the text of a panel closed at `closedAt` is to be forgotten at `now`.
    public func forgets(closedAt: Date?, now: Date) -> Bool {
        guard forgetAfterMinutes > 0, let closedAt else { return false }
        return now.timeIntervalSince(closedAt) >= TimeInterval(forgetAfterMinutes * 60)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SlovoSettings()
        openOnReopen = try c.decodeIfPresent(Bool.self, forKey: .openOnReopen) ?? d.openOnReopen
        hotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotkeyEnabled) ?? d.hotkeyEnabled
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        menuClickOpensPanel = try c.decodeIfPresent(Bool.self, forKey: .menuClickOpensPanel) ?? d.menuClickOpensPanel
        returnAction = try c.decodeIfPresent(ReturnAction.self, forKey: .returnAction) ?? d.returnAction
        pronunciation = try c.decodeIfPresent(Pronunciation.self, forKey: .pronunciation) ?? d.pronunciation
        learnEnabled = try c.decodeIfPresent(Bool.self, forKey: .learnEnabled) ?? d.learnEnabled
        learnFront = try c.decodeIfPresent(LearnFront.self, forKey: .learnFront) ?? d.learnFront
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        deepLKey = try c.decodeIfPresent(String.self, forKey: .deepLKey) ?? d.deepLKey
        forgetAfterMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .forgetAfterMinutes) ?? d.forgetAfterMinutes)
        synonyms = try c.decodeIfPresent(Bool.self, forKey: .synonyms) ?? d.synonyms
        proxy = (try? c.decodeIfPresent(Proxy.self, forKey: .proxy)) ?? d.proxy
        engine = (try? c.decodeIfPresent(Engine.self, forKey: .engine)) ?? d.engine
        dictionaries = try c.decodeIfPresent([Language].self, forKey: .dictionaries) ?? d.dictionaries
        // A hand-edited theme that does not decode costs only the theme, not the whole file.
        appearance = (try? c.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? d.appearance
        theme = (try? c.decodeIfPresent(ThemePaletteConfig.self, forKey: .theme)) ?? d.theme
    }
}
