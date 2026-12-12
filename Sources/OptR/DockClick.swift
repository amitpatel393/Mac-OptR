import AppKit
import ApplicationServices

/// Clicking the Dock icon of the app in front minimizes its windows; clicking
/// again brings them back, like the Windows taskbar. Clicks on other apps'
/// icons are left alone. Needs the Accessibility permission.
final class DockClick {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    /// Starts watching clicks. Returns false if macOS refused (no permission).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard SystemControl.hasAccessibility else { return false }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<DockClick>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = me.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if type == .leftMouseDown {
                me.mouseDown(at: event.location)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: refcon) else { return false }

        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func mouseDown(at point: CGPoint) {
        guard nearScreenEdge(point), let app = dockApp(at: point),
              app == NSWorkspace.shared.frontmostApplication else { return }

        let windows = ShowDesktop.windows(of: app)
        guard !windows.isEmpty else { return }
        let anyVisible = windows.contains { !ShowDesktop.bool($0, kAXMinimizedAttribute) }

        // Act just after the Dock has handled the click itself.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            for window in windows {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString,
                                             anyVisible ? kCFBooleanTrue : kCFBooleanFalse)
            }
            if !anyVisible { app.activate() }
        }
    }

    /// Most clicks are nowhere near the Dock: skip asking it about them.
    /// The point is in screen coordinates with the origin at the top left.
    private func nearScreenEdge(_ point: CGPoint) -> Bool {
        guard let primary = NSScreen.screens.first else { return true }
        let cocoa = NSPoint(x: point.x, y: primary.frame.maxY - point.y)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoa) }) else { return true }
        let margin: CGFloat = 150
        let frame = screen.frame
        return cocoa.y < frame.minY + margin || cocoa.x < frame.minX + margin || cocoa.x > frame.maxX - margin
    }

    /// The running app whose Dock icon is under the point, if any.
    private func dockApp(at point: CGPoint) -> NSRunningApplication? {
        var element: AXUIElement?
        let systemWide = AXUIElementCreateSystemWide()
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success,
              let element else { return nil }

        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock",
              ShowDesktop.string(element, kAXSubroleAttribute) == "AXApplicationDockItem" else { return nil }

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success,
              let url = value as? URL else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.standardizedFileURL == url.standardizedFileURL
        }
    }
}
