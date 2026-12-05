// The menu bar icon and its menu, the openers (reopen, hotkey, click), Settings and launch at login.
import AppKit
import BobukCore
import BobukSystem
import BobukUI
import SlovoCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = SettingsStore()
    /// Mirrors `appearance` and `theme` of config.json, both ways.
    private let theme = ThemeStore(keys: .init(appearance: "slovoAppearance", palette: "slovoPalette"))
    private var themeObserver: NSObjectProtocol?
    private lazy var panel = TranslatorPanel(store: store, theme: theme)
    private let hotkeys = GlobalHotkeyCenter(signature: 0x534C_564F) // "SLVO"
    private var statusItem: NSStatusItem?
    private lazy var settingsWindow = HostedWindowController(
        frameName: "SlovoSettings",
        window: { [unowned self] in
            let win = ChromeWindow(contentRect: NSRect(origin: .zero, size: ChromeMetrics.windowSize(forBody: NSSize(width: 520, height: 640))),
                                   theme: theme, resizable: true, showsTitle: true)
            win.title = "Slovo Settings"
            return win
        },
        rootView: { [unowned self] in SettingsView(store: store, theme: theme) })

    func applicationDidFinishLaunching(_ notification: Notification) {
        defer { MemoryLog.note("launched") }
        panel.openSettings = { [weak self] in self?.showSettings() }
        store.onChange = { [weak self] old in self?.apply(old: old) }
        themeObserver = NotificationCenter.default.addObserver(
            forName: ThemeStore.didChangeNotification, object: theme, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveTheme() }
        }
        makeStatusItem()
        apply(old: nil)
        // The first start without a key goes straight to Settings.
        if store.deepLKey.isEmpty { showSettings() }
    }

    /// Launching Slovo again (a launcher, Finder, `open`) shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        BobukLog.logger("app").notice("reopen, openOnReopen \(self.store.settings.openOnReopen)")
        if store.settings.openOnReopen { panel.show() }
        return false
    }

    /// Settings › Appearance changed the theme: write it to config.json.
    private func saveTheme() {
        let appearance = SlovoSettings.Appearance(rawValue: theme.appearance.rawValue) ?? .system
        guard store.settings.appearance != appearance || store.settings.theme != theme.palette else { return }
        store.settings.appearance = appearance
        store.settings.theme = theme.palette
    }

    private func apply(old: SlovoSettings?) {
        let settings = store.settings
        let appearance = AppearanceChoice(rawValue: settings.appearance.rawValue) ?? .system
        if theme.appearance != appearance { theme.appearance = appearance }
        if theme.palette != settings.theme { theme.palette = settings.theme }
        if old?.hotkeyEnabled != settings.hotkeyEnabled || old?.hotkey != settings.hotkey {
            hotkeys.unregister(1)
            if settings.hotkeyEnabled, let hotkey = Hotkey(string: settings.hotkey) {
                hotkeys.register(hotkey, id: 1, repeats: false) { [weak self] _ in self?.panel.toggle() }
            }
        }
        if let old, old.launchAtLogin != settings.launchAtLogin {
            if let error = LoginItem.setReportingError(settings.launchAtLogin) {
                BobukLog.logger("app").error("Launch at login: \(error, privacy: .public)")
            }
        }
    }

    // MARK: Menu bar

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Sł"
        // The app icon's monogram: SF Pro Rounded Heavy.
        let base = NSFont.systemFont(ofSize: 13, weight: .heavy)
        item.button?.font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 13) } ?? base
        item.button?.setAccessibilityLabel("Slovo")
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let right = NSApp.currentEvent?.type == .rightMouseUp
        if store.settings.menuClickOpensPanel, !right {
            panel.toggleFromMenuBar()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Slovo", action: #selector(showPanel), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettingsAction), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Slovo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func showPanel() {
        BobukLog.logger("app").notice("menu: Show Slovo")
        panel.show()
    }
    @objc private func showSettingsAction() { showSettings() }

    private func showSettings() {
        settingsWindow.show()
        AppActivation.activate()
        MemoryLog.note("settings open")
    }
}
