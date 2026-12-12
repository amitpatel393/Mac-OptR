import AppKit
import ApplicationServices

/// Option+D: the Mac version of Win+D. The first press clears the screen,
/// the next press brings back exactly what it cleared.
///
/// Two ways to clear it:
/// - minimize: every window goes into the Dock, as on Windows. Full-screen
///   windows leave full screen first. Needs the Accessibility permission.
/// - hide: every app is hidden. Instant and needs no permission.
final class ShowDesktop {
    private struct Minimized {
        let app: NSRunningApplication
        let window: AXUIElement
        let wasFullScreen: Bool
    }

    private var hidden: [NSRunningApplication] = []
    private var minimized: [Minimized] = []
    private var previousFront: NSRunningApplication?
    private var busy = false

    /// Called when minimize was asked for but OptR may not control windows.
    var onNeedsAccessibility: (() -> Void)?

    func toggle(config: Config) {
        guard !busy else { return }
        if restoreIfNeeded(config: config) { return }

        previousFront = NSWorkspace.shared.frontmostApplication
        if config.desktopMode == .minimize {
            if SystemControl.hasAccessibility {
                minimizeAll(exitFullScreen: config.exitFullScreen)
                return
            }
            onNeedsAccessibility?()
        }
        hideAll()
    }

    // MARK: - Restore

    private func restoreIfNeeded(config: Config) -> Bool {
        let stillMinimized = minimized.filter { !$0.app.isTerminated && isMinimized($0.window) }
        let stillHidden = hidden.filter { !$0.isTerminated && $0.isHidden }
        guard !stillMinimized.isEmpty || !stillHidden.isEmpty else {
            minimized = []
            hidden = []
            return false
        }

        for app in stillHidden { app.unhide() }
        for item in stillMinimized {
            AXUIElementSetAttributeValue(item.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if config.restoreFullScreen {
            let full = stillMinimized.filter(\.wasFullScreen)
            if !full.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    for item in full {
                        AXUIElementSetAttributeValue(item.window, "AXFullScreen" as CFString, kCFBooleanTrue)
                    }
                }
            }
        }
        if let front = previousFront, !front.isTerminated { front.activate() }
        minimized = []
        hidden = []
        previousFront = nil
        return true
    }

    // MARK: - Hide

    private func hideAll() {
        let me = NSRunningApplication.current
        hidden = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0 != me
        }
        for app in hidden { app.hide() }
    }

    // MARK: - Minimize

    private func minimizeAll(exitFullScreen: Bool) {
        let me = NSRunningApplication.current
        var normal: [Minimized] = []
        var fullScreen: [Minimized] = []

        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && !app.isHidden && app != me {
            for window in Self.windows(of: app) where !isMinimized(window) {
                if Self.bool(window, "AXFullScreen") {
                    if exitFullScreen { fullScreen.append(Minimized(app: app, window: window, wasFullScreen: true)) }
                } else {
                    normal.append(Minimized(app: app, window: window, wasFullScreen: false))
                }
            }
        }

        minimized = normal + fullScreen
        for item in normal { minimize(item.window) }
        guard !fullScreen.isEmpty else { return }

        // Leaving full screen animates for about a second; minimize after it.
        busy = true
        for item in fullScreen {
            AXUIElementSetAttributeValue(item.window, "AXFullScreen" as CFString, kCFBooleanFalse)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            for item in fullScreen { self?.minimize(item.window) }
            self?.busy = false
        }
    }

    private func minimize(_ window: AXUIElement) {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    private func isMinimized(_ window: AXUIElement) -> Bool {
        Self.bool(window, kAXMinimizedAttribute)
    }

    // MARK: - Accessibility helpers

    /// The app's ordinary document windows (not panels, sheets or the desktop).
    static func windows(of app: NSRunningApplication) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return [] }
        // Recent macOS reports a minimized window's subrole as AXDialog rather
        // than AXStandardWindow, so keep any window that is minimized as well.
        return windows.filter {
            string($0, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String) || bool($0, kAXMinimizedAttribute)
        }
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
