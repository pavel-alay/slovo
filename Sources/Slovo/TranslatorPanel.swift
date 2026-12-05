// Shows and hides the panel, sizes it to its content with the top edge fixed, and takes its ⌘ keys.
import AppKit
import BobukCore
import BobukSystem
import BobukUI
import Combine
import SlovoCore
import SwiftUI

@MainActor
final class TranslatorPanel {
    let model: TranslatorModel
    private let store: SettingsStore
    private let theme: ThemeStore
    private let paster = Paster()
    private lazy var toast = ToastController(theme: theme)
    private var panel: BobukPanel?
    private var hosting: NSHostingView<TranslatorView>?
    private var focusToken = 0
    private var changes: AnyCancellable?
    private let log = BobukLog.logger("panel")
    /// When the panel was last closed, for `forgetAfterMinutes`.
    private var closedAt: Date?
    /// When a click (button still down) made Slovo inactive and so closed the panel, as system uptime.
    private var closedByClickAt: TimeInterval?
    var openSettings: () -> Void = {}

    init(store: SettingsStore, theme: ThemeStore) {
        self.store = store
        self.theme = theme
        model = TranslatorModel(settings: store)
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? close() : show() }

    /// The menu bar icon's click. Its mouse down can make Slovo inactive, which closes the panel before the
    /// click's action runs on mouse up: that click already closed it and must not open it again.
    func toggleFromMenuBar() {
        let closedByThisClick = closedByClickAt.map { ProcessInfo.processInfo.systemUptime - $0 < 1 } ?? false
        closedByClickAt = nil
        if closedByThisClick { return }
        toggle()
    }

    func show() {
        let panel = panel ?? makePanel()
        if store.settings.forgets(closedAt: closedAt, now: Date()) { model.text = "" }
        KeyboardLayouts.reload()
        focusToken += 1
        render()
        let size = NSSize(width: currentWidth, height: hosting?.fittingSize.height ?? 160)
        panel.place(size: size, anchor: .upper())
        // Slovo becomes the active app: another app's panel (Clipbawd) then takes Slovo for the app in
        // front, pastes into it, and gives the keyboard back to this panel when it closes.
        AppActivation.activate()
        panel.makeKeyAndOrderFront(nil)
        refit()
        MemoryLog.note("panel open")
    }

    /// For MemoryCheck: the real panel and its updates, off screen, never key.
    func showOffScreenForCheck() {
        let panel = panel ?? makePanel()
        panel.onDismiss = nil
        render()
        // On screen but almost transparent and click-through: macOS draws and animates it like a visible
        // panel (an off-screen one counts as hidden), and it never takes keys or clicks.
        let screen = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.minX, y: screen.minY, width: currentWidth, height: 300), display: false)
        panel.alphaValue = 0.02
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        refit()
    }

    /// `returnFocus`: the app you were in gets the keyboard back (Slovo is active while the panel is open).
    func close(returnFocus: Bool = true) {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        MemoryLog.note("panel closed")
        closedAt = Date()
        if returnFocus, NSApp.isActive { paster.previousApp?.activate() }
    }

    private var currentWidth: CGFloat { model.showsDetail ? TranslatorView.wideWidth : TranslatorView.width }

    private func makePanel() -> BobukPanel {
        // Activating, so it closes when Slovo stops being the active app (a click in another app, ⌘⇥), not
        // when another app's non-activating panel takes the keyboard for a while (Clipbawd, a launcher's menu).
        let panel = BobukPanel(kind: .prompt)
        panel.level = .popUpMenu
        panel.dismissesOnResignKey = false
        panel.routesEditCommands = true
        panel.swallowsOtherCommandKeys = true
        panel.bindTheme(theme)
        panel.onDismiss = { [weak self] reason in
            self?.log.notice("dismiss: \(String(describing: reason), privacy: .public)")
            if reason == .appDeactivated, NSEvent.pressedMouseButtons & 1 != 0 {
                self?.closedByClickAt = ProcessInfo.processInfo.systemUptime
            }
            self?.close(returnFocus: reason != .appDeactivated)
        }
        panel.onCommandKey = { [weak self] event, command in self?.commandKey(event, command) ?? false }
        let hosting = NSHostingView(rootView: view())
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting
        // Any model or settings change: new content, then the panel follows its height and width.
        changes = model.objectWillChange.merge(with: store.objectWillChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.render()
                self?.refit()
            }
        return panel
    }

    private func view() -> TranslatorView {
        TranslatorView(model: model, store: store, theme: theme, focusToken: focusToken,
                       actions: PanelActions(primary: { [weak self] in self?.returnKey(command: false) },
                                             secondary: { [weak self] in self?.returnKey(command: true) },
                                             close: { [weak self] in self?.close() },
                                             openSettings: { [weak self] in self?.settings() },
                                             scrollDetail: { [weak self] in self?.scrollDetail($0) }))
    }

    private func render() { hosting?.rootView = view() }

    /// ⌘↑ / ⌘↓: the detail pane, the only scroll view of the panel, moves by most of a page.
    private func scrollDetail(_ step: Int) {
        guard let hosting, let scroll = Self.scrollViews(in: hosting).first(where: Self.overflows),
              let document = scroll.documentView else { return }
        let clip = scroll.contentView
        let page = clip.bounds.height * 0.85 * CGFloat(step)
        let limit = max(0, document.frame.height - clip.bounds.height)
        var origin = clip.bounds.origin
        origin.y = min(limit, max(0, origin.y + (document.isFlipped ? page : -page)))
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
    }

    private static func overflows(_ scroll: NSScrollView) -> Bool {
        (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 1
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { subview in (subview as? NSScrollView).map { [$0] } ?? scrollViews(in: subview) }
    }

    private func refit() {
        guard let panel, let hosting, panel.isVisible else { return }
        hosting.layoutSubtreeIfNeeded()
        let height = hosting.fittingSize.height
        let width = currentWidth
        var frame = panel.frame
        let top = frame.maxY
        let center = frame.midX
        frame.size = NSSize(width: width, height: height)
        frame.origin = NSPoint(x: center - width / 2, y: top - height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    private func settings() {
        close(returnFocus: false)
        openSettings()
    }

    // MARK: Keys

    private func commandKey(_ event: NSEvent, _ command: EditCommand) -> Bool {
        if command == .commandReturn {
            returnKey(command: true)
            return true
        }
        if KeyEquivalent.isCommand(event, latin: "l") { learn(); return true }
        if KeyEquivalent.isCommand(event, latin: "d") { model.detailFlipped.toggle(); return true }
        if KeyEquivalent.isCommand(event, latin: ",") { settings(); return true }
        if KeyEquivalent.isCommand(event, latin: "o") { openInDictionary(); return true }
        for (key, language) in zip(["1", "2", "3"], Language.allCases) where KeyEquivalent.isCommand(event, latin: key) {
            model.force(language)
            return true
        }
        return false
    }

    /// ↩ and ⌘↩: copy or paste the selected row, as Settings says; while the rows are not ready, translate now.
    private func returnKey(command: Bool) {
        guard let text = model.selectedText, !model.rows.contains(where: { $0.state == .loading }) else {
            model.translateNow()
            return
        }
        let paste = (store.settings.returnAction == .paste) != command
        close()
        guard paste else { return Paster.copy(text) }
        Task {
            if await !paster.paste(text) {
                toast.show("Copied. Allow Slovo in Accessibility to paste with \(command ? "⌘↩" : "↩")")
            }
        }
    }

    private func learn() {
        guard store.settings.learnEnabled, let entry = model.learnEntry else { return }
        store.toggleLearned(entry)
    }

    private func openInDictionary() {
        guard let word = model.entry?.headword.replacingOccurrences(of: "·", with: ""),
              let url = URL(string: "dict://" + (word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word)) else { return }
        close(returnFocus: false)
        NSWorkspace.shared.open(url)
    }
}
