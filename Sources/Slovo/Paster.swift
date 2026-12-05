// Pastes text into the app that was in front before Slovo: clipboard, ⌘V, then the old clipboard back.
import AppKit
import BobukSystem

@MainActor
final class Paster {
    /// The last app in front that is not Slovo.
    private(set) var previousApp: NSRunningApplication?
    private var observer: NSObjectProtocol?

    init() {
        previousApp = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, app != .current else { return }
                self?.previousApp = app
            }
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// False when Accessibility is not allowed: the text is then only copied.
    func paste(_ text: String) async -> Bool {
        guard AccessibilityPermission.isTrusted else {
            Self.copy(text)
            return false
        }
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        Self.copy(text)
        let ours = pasteboard.changeCount
        if NSRunningApplication.current.isActive { previousApp?.activate() }
        try? await Task.sleep(for: .milliseconds(120))
        Self.pressCommandV()
        try? await Task.sleep(for: .milliseconds(500))
        guard pasteboard.changeCount == ours, !saved.isEmpty else { return true }
        pasteboard.clearContents()
        pasteboard.writeObjects(saved.map { pairs in
            let item = NSPasteboardItem()
            for (type, data) in pairs { item.setData(data, forType: type) }
            return item
        })
        return true
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .privateState)
        let keyV: CGKeyCode = 9
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: down) else { continue }
            event.flags = .maskCommand
            event.post(tap: .cghidEventTap)
        }
    }
}
