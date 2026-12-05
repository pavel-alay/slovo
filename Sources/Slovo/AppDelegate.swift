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
    private let theme = ThemeStore(keys: .init(appearance: "slovoAppearance", palette: "slovoPalette"))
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
        rootView: { [unowned self] in SettingsView(store: store, palette: theme.pickerPalette) })

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.openSettings = { [weak self] in self?.showSettings() }
        store.onChange = { [weak self] old in self?.apply(old: old) }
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

    private func apply(old: SlovoSettings?) {
        let settings = store.settings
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
        item.button?.font = .monospacedSystemFont(ofSize: 12, weight: .bold)
        item.button?.setAccessibilityLabel("Slovo")
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let right = NSApp.currentEvent?.type == .rightMouseUp
        if store.settings.menuClickOpensPanel, !right {
            panel.toggle()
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
    }
}
