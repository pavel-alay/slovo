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
    /// Global monitor for input that goes to other apps while the panel is open.
    private var focusMonitor: Any?
    var openSettings: () -> Void = {}

    init(store: SettingsStore, theme: ThemeStore) {
        self.store = store
        self.theme = theme
        model = TranslatorModel(settings: store)
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? close() : show() }

    func show() {
        let panel = panel ?? makePanel()
        if store.settings.forgets(closedAt: closedAt, now: Date()) { model.text = "" }
        KeyboardLayouts.reload()
        focusToken += 1
        render()
        let size = NSSize(width: currentWidth, height: hosting?.fittingSize.height ?? 160)
        panel.place(size: size, anchor: .upper())
        panel.makeKeyAndOrderFront(nil)
        refit()
        MemoryLog.note("panel open")
        watchFocus()
    }

    /// For MemoryCheck: the real panel and its updates, off screen, never key.
    func showOffScreenForCheck() {
        let panel = panel ?? makePanel()
        panel.onDismiss = nil
        render()
        panel.setFrame(NSRect(x: -20000, y: -20000, width: currentWidth, height: 300), display: false)
        panel.orderBack(nil)
        refit()
    }

    /// For MemoryCheck: key events sent to this panel only (never system-wide), as if typed into the field.
    func typeForCheck(_ text: String) {
        guard let panel, let hosting else { return }
        func field(in view: NSView) -> NSTextField? {
            view.subviews.lazy.compactMap { ($0 as? NSTextField) ?? field(in: $0) }.first
        }
        panel.makeKey()
        if let field = field(in: hosting) { panel.makeFirstResponder(field) }
        for character in text.map(String.init) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                                   windowNumber: panel.windowNumber, context: nil, characters: character,
                                                   charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0)
                else { continue }
                panel.sendEvent(event)
            }
        }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        MemoryLog.note("panel closed")
        if let focusMonitor { NSEvent.removeMonitor(focusMonitor) }
        focusMonitor = nil
        closedAt = Date()
    }

    /// Another app's non-activating panel (a launcher's menu, say) can take the keyboard without this
    /// panel resigning key: it would stay on screen and get no keys. A click or a key that goes to another app
    /// means it lost the keyboard, so it closes. macOS reports others' clicks to any app; others' keys only
    /// with the Accessibility permission (the one ⌘↩ paste uses).
    private func watchFocus() {
        guard focusMonitor == nil else { return }
        focusMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.panel?.isVisible == true else { return }
                self.log.notice("closed: \(event.type == .keyDown ? "a key" : "a click", privacy: .public) went to another app")
                self.close()
            }
        }
        log.notice("watching focus; others' keys seen: \(AccessibilityPermission.isTrusted)")
    }

    private var currentWidth: CGFloat { model.showsDetail ? TranslatorView.wideWidth : TranslatorView.width }

    private func makePanel() -> BobukPanel {
        let panel = BobukPanel(kind: .launcher)
        panel.bindTheme(theme)
        panel.onDismiss = { [weak self] reason in
            self?.log.notice("dismiss: \(String(describing: reason), privacy: .public) key window \(NSApp.keyWindow?.title ?? "none", privacy: .public)")
            self?.close()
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
        close()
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
        close()
        NSWorkspace.shared.open(url)
    }
}
