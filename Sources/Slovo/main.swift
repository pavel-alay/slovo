import AppKit

MainActor.assumeIsolated {
    if MemoryCheck.isOn { MemoryCheck.run() }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
