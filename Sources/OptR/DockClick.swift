import AppKit
import ApplicationServices

/// Clicking the Dock icon of the app in front minimizes its windows; clicking
/// again brings those same windows back, like the Windows taskbar. Clicks on
/// other apps' icons, and windows minimized some other way, are left to the
/// Dock. Needs the Accessibility permission.
final class DockClick {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// The windows a click minimized, per app, for the next click to bring back.
    private var minimizedByClick: [pid_t: [AXUIElement]] = [:]
    /// Per app in `minimizedByClick`: tells when one of its windows comes back
    /// some other way, so it stops counting as minimized by a click.
    private var watchers: [pid_t: AXObserver] = [:]
    /// Recent apps to come to the front, with when OptR heard of it (seconds
    /// since startup), oldest first. A quick tap lets the Dock bring an app
    /// forward before OptR has looked, so "was it in front?" is answered for
    /// the moment of the click, not the moment OptR checks.
    private var activations: [(pid: pid_t, at: TimeInterval)] = []
    private var activationWatcher: NSObjectProtocol?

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
            } else if type == .leftMouseDown,
                      event.getIntegerValueField(.mouseEventClickState) < 2 {
                // The second click of a double-click is left alone: its first
                // click has just brought the app forward or opened a window.
                let clickedAt = NSEvent(cgEvent: event)?.timestamp ?? ProcessInfo.processInfo.systemUptime
                me.mouseDown(at: event.location, clickedAt: clickedAt)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: refcon) else { return false }

        self.tap = tap
        if let front = NSWorkspace.shared.frontmostApplication {
            activations = [(front.processIdentifier, 0)]
        }
        activationWatcher = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            self.activations.append((app.processIdentifier, ProcessInfo.processInfo.systemUptime))
            if self.activations.count > 8 { self.activations.removeFirst() }
        }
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
        if let activationWatcher { NSWorkspace.shared.notificationCenter.removeObserver(activationWatcher) }
        activationWatcher = nil
        activations = []
        for pid in Array(minimizedByClick.keys) { forget(pid) }
    }

    private func mouseDown(at point: CGPoint, clickedAt: TimeInterval) {
        // The app in front when the click happened. An activation OptR heard
        // of only after the click counts as caused by it, so when unsure the
        // click is left to the Dock.
        let frontPID = activations.last(where: { $0.at < clickedAt })?.pid
        guard nearScreenEdge(point), let app = dockApp(at: point),
              app.processIdentifier == frontPID else { return }
        let pid = app.processIdentifier
        for other in Array(minimizedByClick.keys)
        where NSRunningApplication(processIdentifier: other)?.isTerminated != false {
            forget(other)
        }

        let windows = ShowDesktop.windows(of: app)
        let open = windows.filter { !ShowDesktop.bool($0, kAXMinimizedAttribute) }
        // Ours that are still minimized (closed or reopened ones drop out).
        let ours = (minimizedByClick[pid] ?? []).filter { ShowDesktop.bool($0, kAXMinimizedAttribute) }

        if !open.isEmpty {
            // Act just after the Dock has handled the click itself.
            remember(ours + open, for: pid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                for window in open {
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                }
            }
        } else if !ours.isEmpty {
            // Everything is minimized and a click did it: bring those back.
            // Windows minimized another way are left to the Dock, which
            // opens the most recent one.
            forget(pid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                for window in ours {
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                }
                app.activate()
            }
        }
    }

    private func remember(_ windows: [AXUIElement], for pid: pid_t) {
        minimizedByClick[pid] = windows
        guard watchers[pid] == nil else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, { _, element, _, refcon in
            guard let refcon else { return }
            Unmanaged<DockClick>.fromOpaque(refcon).takeUnretainedValue().restored(element)
        }, &created) == .success, let created else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(created, AXUIElementCreateApplication(pid),
                                  kAXWindowDeminiaturizedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        watchers[pid] = created
    }

    private func forget(_ pid: pid_t) {
        minimizedByClick[pid] = nil
        if let observer = watchers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    /// A window came back some other way (the Dock, the window list, the
    /// app itself): it no longer counts as minimized by a click.
    private func restored(_ window: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        guard var ours = minimizedByClick[pid] else { return }
        ours.removeAll { CFEqual($0, window) }
        if ours.isEmpty { forget(pid) } else { minimizedByClick[pid] = ours }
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
