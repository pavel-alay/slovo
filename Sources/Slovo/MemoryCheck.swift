// SLOVO_MEMORY_CHECK=<word,word,…>: put each into the real panel's field (on screen at 2% opacity,
// click-through, never key or active), print the footprint after each step and quit. Use with
// SLOVO_CONFIG; `"engine": "mock"` there needs no key.
import AppKit
import BobukUI
import SwiftUI

@MainActor
enum MemoryCheck {
    nonisolated static var isOn: Bool { ProcessInfo.processInfo.environment["SLOVO_MEMORY_CHECK"] != nil }

    static func run() -> Never {
        let text = ProcessInfo.processInfo.environment["SLOVO_MEMORY_CHECK"] ?? ""
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let store = SettingsStore()
        let theme = ThemeStore(defaults: UserDefaults(suiteName: "by.alay.slovo.memorycheck") ?? .standard,
                               keys: .init(appearance: "a", palette: "p"), appliesToApplication: false)
        MemoryLog.note("start")
        Task { @MainActor in
            KeyboardLayouts.reload()
            MemoryLog.note("keyboard layouts")
            let panel = TranslatorPanel(store: store, theme: theme)
            panel.showOffScreenForCheck()
            try? await Task.sleep(for: .milliseconds(300))
            MemoryLog.note("panel shown")
            for word in text.split(separator: ",").map(String.init) {
                panel.model.text = word
                try? await Task.sleep(for: .seconds(2))
                MemoryLog.note("'\(word)' shown")
            }
            exit(0)
        }
        app.run()
        exit(0)
    }
}
