// The Settings window: DeepL key, opening and forgetting, Return, dictionary, learn, appearance and launch at login.
import AppKit
import BobukCore
import BobukSystem
import BobukUI
import SlovoCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    let theme: ThemeStore
    @State private var key = ""
    @State private var hotkeyText = ""

    private var palette: PickerPalette { theme.pickerPalette }
    private var muted: Color { Color(nsColor: palette.secondary) }

    var body: some View {
        Form {
            Section("DeepL") {
                SecureField("API key", text: $key)
                    .onSubmit { store.setDeepLKey(key) }
                HStack {
                    Text(store.deepLKey.isEmpty ? "No key saved" : (store.deepLKey.hasSuffix(":fx") ? "Saved · free plan" : "Saved · pro plan"))
                        .foregroundStyle(muted)
                    Spacer()
                    Button("Save key") { store.setDeepLKey(key) }.disabled(key == store.deepLKey)
                }
            }
            Section("Network") {
                Toggle("Use the macOS proxy settings", isOn: Binding(
                    get: { store.settings.proxy == .system },
                    set: { store.settings.proxy = $0 ? .system : .none }))
                Text("Off: Slovo connects directly, like curl, which does not read the macOS proxy settings. On: Apple's networking component (URLSession) applies them, including an auto-configuration (PAC) script.")
                    .foregroundStyle(muted)
            }
            Section("Opening") {
                Toggle("Show the panel when Slovo is launched again", isOn: $store.settings.openOnReopen)
                Toggle("Global hotkey", isOn: $store.settings.hotkeyEnabled)
                if store.settings.hotkeyEnabled {
                    HStack {
                        TextField("option+cmd+t", text: $hotkeyText).onSubmit(applyHotkey)
                        Text(Hotkey(string: hotkeyText)?.display ?? "not a hotkey").foregroundStyle(muted)
                        Button("Set", action: applyHotkey).disabled(Hotkey(string: hotkeyText) == nil)
                    }
                }
                Toggle("Click on the menu bar icon opens the panel", isOn: $store.settings.menuClickOpensPanel)
                Picker("Forget the text after", selection: $store.settings.forgetAfterMinutes) {
                    ForEach(Self.forgetChoices(including: store.settings.forgetAfterMinutes), id: \.self) { minutes in
                        Text(minutes == 0 ? "Never" : "\(minutes) min").tag(minutes)
                    }
                }
            }
            Section {
                Picker("Return", selection: $store.settings.returnAction) {
                    Text("↩ copies, ⌘↩ pastes").tag(SlovoSettings.ReturnAction.copy)
                    Text("↩ pastes, ⌘↩ copies").tag(SlovoSettings.ReturnAction.paste)
                }
                if !AccessibilityPermission.isTrusted {
                    HStack {
                        Text("Pasting needs Slovo in Privacy & Security › Accessibility.").foregroundStyle(muted)
                        Spacer()
                        Button("Open") { AccessibilityPermission.openSettings() }
                    }
                }
            }
            Section("Dictionary") {
                LabeledContent("Entries for") {
                    HStack(spacing: 14) {
                        ForEach(Language.allCases, id: \.self) { language in
                            Toggle(language.badge, isOn: dictionaryBinding(language))
                        }
                    }
                }
                Toggle("Synonyms of one word (English thesaurus; Polish and Russian through DeepL)",
                       isOn: $store.settings.synonyms)
                Picker("Pronunciation", selection: $store.settings.pronunciation) {
                    Text("American respelling").tag(SlovoSettings.Pronunciation.american)
                    Text("British IPA").tag(SlovoSettings.Pronunciation.british)
                }
                if store.settings.pronunciation == .british, !DictionaryService.britishAvailable {
                    Text("Turn on Oxford Dictionary of English in Dictionary › Settings; until then the American entry shows.")
                        .foregroundStyle(muted)
                }
            }
            Section("Learn") {
                Toggle("Save entries with ⌘L to an Anki CSV", isOn: $store.settings.learnEnabled)
                if store.settings.learnEnabled {
                    Picker("Card front", selection: $store.settings.learnFront) {
                        Text("English").tag(SlovoSettings.LearnFront.english)
                        Text("What I typed").tag(SlovoSettings.LearnFront.typed)
                    }
                    HStack {
                        Text(store.learnURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).foregroundStyle(muted)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Reveal in Finder") { store.revealLearnFile() }
                    }
                }
            }
            Section("Appearance") {
                // BobukKit's rows; AppDelegate copies the choice into config.json.
                ThemeSettingsFormRows(theme: theme)
            }
            Section("System") {
                Toggle("Launch at login", isOn: $store.settings.launchAtLogin)
                if let problem = store.problem {
                    Text(problem).foregroundStyle(Color(nsColor: .systemRed))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            key = store.deepLKey
            hotkeyText = store.settings.hotkey
        }
    }

    private func dictionaryBinding(_ language: Language) -> Binding<Bool> {
        Binding(
            get: { store.settings.dictionaries.contains(language) },
            set: { on in
                var list = store.settings.dictionaries.filter { $0 != language }
                if on { list.append(language) }
                store.settings.dictionaries = Language.allCases.filter(list.contains)
            })
    }

    /// The usual choices, plus a value set by hand in config.json.
    static func forgetChoices(including current: Int) -> [Int] {
        Array(Set([0, 5, 15, 30, 60, current])).sorted { ($0 == 0 ? Int.max : $0) < ($1 == 0 ? Int.max : $1) }
    }

    private func applyHotkey() {
        guard Hotkey(string: hotkeyText) != nil else { return }
        store.settings.hotkey = hotkeyText
    }
}
