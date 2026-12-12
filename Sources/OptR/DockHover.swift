import AppKit
import ApplicationServices

/// Rest the pointer on a Dock icon for half a second and a list of that
/// app's windows appears beside it, with the app's icon. Click a line to
/// bring the window to the front; the × closes it. Needs Accessibility.
///
/// Nothing runs while the pointer is away from the Dock: the Dock itself
/// reports through Accessibility whenever the icon under the pointer changes.
final class DockHover {
    private static let showDelay: TimeInterval = 0.5
    private static let hideDelay: TimeInterval = 0.35

    private var observer: AXObserver?
    private var dockList: AXUIElement?
    private var dockRelaunch: NSObjectProtocol?
    private var clickMonitor: Any?
    private var pendingShow: DispatchWorkItem?
    private var pendingHide: DispatchWorkItem?
    /// Runs only while a list is open, in case the Dock misses the pointer
    /// leaving.
    private var openTimer: Timer?
    private var shownFrame = NSRect.zero
    /// The app whose icon is under the pointer.
    private var hovered: NSRunningApplication?
    /// The app whose icon was just clicked: no list for it until the pointer
    /// leaves that icon, as with taskbar previews on Windows.
    private var clicked: NSRunningApplication?
    private let list = WindowListPanel()

    @discardableResult
    func start() -> Bool {
        guard observer == nil else { return true }
        guard SystemControl.hasAccessibility, attach() else { return false }

        // Clicks in other apps, the Dock included; clicks on the list itself
        // don't come here.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.clickedOutside()
        }
        // The Dock restarts when some of its settings change; follow the new one.
        dockRelaunch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier == "com.apple.dock" else { return }
            self?.reattach(attempt: 1)
        }
        list.onPointerExit = { [weak self] in self?.scheduleHide() }
        return true
    }

    func stop() {
        detach()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let dockRelaunch { NSWorkspace.shared.notificationCenter.removeObserver(dockRelaunch) }
        clickMonitor = nil
        dockRelaunch = nil
        cancelPending()
        hideList()
        hovered = nil
        clicked = nil
    }

    // MARK: - Watching the Dock

    private func attach() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return false }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(dock.processIdentifier),
                                      kAXChildrenAttribute as CFString, &value)
        guard let dockList = (value as? [AXUIElement])?.first(where: {
            ShowDesktop.string($0, kAXRoleAttribute) == (kAXListRole as String)
        }) else { return false }

        var created: AXObserver?
        guard AXObserverCreate(dock.processIdentifier, { _, element, _, refcon in
            guard let refcon else { return }
            Unmanaged<DockHover>.fromOpaque(refcon).takeUnretainedValue().dockSelectionChanged(element)
        }, &created) == .success, let created else { return false }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(created, dockList, kAXSelectedChildrenChangedNotification as CFString,
                                        refcon) == .success else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        self.dockList = dockList
        return true
    }

    private func detach() {
        if let observer {
            if let dockList {
                AXObserverRemoveNotification(observer, dockList, kAXSelectedChildrenChangedNotification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        dockList = nil
    }

    /// A new Dock takes a moment to set up its icons.
    private func reattach(attempt: Int) {
        detach()
        hideList()
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(attempt) * 0.5) { [weak self] in
            guard let self, self.clickMonitor != nil, self.observer == nil else { return }
            if !self.attach(), attempt < 6 { self.reattach(attempt: attempt + 1) }
        }
    }

    // MARK: - Showing and hiding

    /// The Dock also reports when the pointer leaves, still naming the last
    /// icon, so the pointer has to be over the icon it names.
    private func dockSelectionChanged(_ dockList: AXUIElement) {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(dockList, kAXSelectedChildrenAttribute as CFString, &value)
        let item = (value as? [AXUIElement])?.first.flatMap(Self.app(of:))
        if let item, item.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) {
            pointerOnIcon(item.app, frame: item.frame)
        } else {
            hovered = nil
            clicked = nil
            pendingShow?.cancel()
            pendingShow = nil
            scheduleHide()
        }
    }

    private func pointerOnIcon(_ app: NSRunningApplication, frame: NSRect) {
        pendingHide?.cancel()
        pendingHide = nil
        if app != clicked { clicked = nil }
        guard app != clicked, app != hovered || (!list.isVisible && pendingShow == nil) else { return }
        hovered = app
        pendingShow?.cancel()
        pendingShow = nil
        // Moving along the Dock while a list is open switches straight away.
        if list.isVisible {
            showList(for: app, at: frame)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hovered == app else { return }
            self.pendingShow = nil
            self.showList(for: app, at: frame)
        }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.showDelay, execute: work)
    }

    private func scheduleHide() {
        guard list.isVisible, pendingHide == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingHide = nil
            let mouse = NSEvent.mouseLocation
            // Still on the list, or back on an icon (the Dock reports that).
            if self.list.frame.insetBy(dx: -6, dy: -6).contains(mouse) || self.hovered != nil { return }
            self.hideList()
        }
        pendingHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: work)
    }

    private func clickedOutside() {
        clicked = hovered
        cancelPending()
        hideList()
    }

    private func cancelPending() {
        pendingShow?.cancel()
        pendingHide?.cancel()
        pendingShow = nil
        pendingHide = nil
    }

    private func showList(for app: NSRunningApplication, at itemFrame: NSRect) {
        let windows = WindowListPanel.Entry.windows(of: app)
        guard !windows.isEmpty else { hideList(); return }
        list.show(app: app, entries: windows, beside: itemFrame)
        shownFrame = itemFrame
        if openTimer == nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.checkWhileOpen() }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            openTimer = timer
        }
    }

    private func hideList() {
        list.hide()
        openTimer?.invalidate()
        openTimer = nil
    }

    /// While the list is open: keep it while the pointer is on it or on the
    /// icon, follow the pointer to another icon, otherwise close it.
    private func checkWhileOpen() {
        guard list.isVisible else { hideList(); return }
        let mouse = NSEvent.mouseLocation
        if list.frame.insetBy(dx: -6, dy: -6).contains(mouse) || shownFrame.insetBy(dx: -2, dy: -2).contains(mouse) {
            return
        }
        if let item = Self.dockItem(at: mouse) {
            if item.app != hovered { pointerOnIcon(item.app, frame: item.frame) }
            return
        }
        hovered = nil
        scheduleHide()
    }

    /// The Dock item under a point, by asking Accessibility what is there.
    private static func dockItem(at point: NSPoint) -> (app: NSRunningApplication, frame: NSRect)? {
        guard let primary = NSScreen.screens.first else { return nil }
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x),
                                               Float(primary.frame.maxY - point.y), &element) == .success,
              let element else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock" else { return nil }
        return app(of: element)
    }

    /// The running app a Dock item stands for, and the item's frame in Cocoa
    /// screen coordinates.
    private static func app(of item: AXUIElement) -> (app: NSRunningApplication, frame: NSRect)? {
        guard ShowDesktop.string(item, kAXSubroleAttribute) == "AXApplicationDockItem",
              let primary = NSScreen.screens.first else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &value) == .success,
              let url = value as? URL,
              let app = NSWorkspace.shared.runningApplications.first(where: {
                  $0.bundleURL?.standardizedFileURL == url.standardizedFileURL
              }) else { return nil }

        var origin = CGPoint.zero
        var size = CGSize.zero
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeValue) == .success
        else { return nil }
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        let frame = NSRect(x: origin.x, y: primary.frame.maxY - origin.y - size.height,
                           width: size.width, height: size.height)
        return (app, frame)
    }
}

// MARK: - The list

final class WindowListPanel {
    struct Entry {
        let window: AXUIElement
        let title: String
        let minimized: Bool

        /// The app's ordinary windows, minimized ones last.
        static func windows(of app: NSRunningApplication) -> [Entry] {
            let entries = ShowDesktop.windows(of: app).map { window -> Entry in
                let title = ShowDesktop.string(window, kAXTitleAttribute) ?? ""
                return Entry(window: window,
                             title: title.isEmpty ? (app.localizedName ?? "Window") : title,
                             minimized: ShowDesktop.bool(window, kAXMinimizedAttribute))
            }
            return entries.filter { !$0.minimized } + entries.filter(\.minimized)
        }
    }

    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
        return panel
    }()

    private lazy var view: WindowListView = {
        let view = WindowListView()
        view.onFocus = { [weak self] index in self?.focus(index) }
        view.onClose = { [weak self] index in self?.close(index) }
        view.onExit = { [weak self] in self?.onPointerExit?() }
        return view
    }()

    private var app: NSRunningApplication?
    private var itemFrame = NSRect.zero
    /// Called when the pointer leaves the list.
    var onPointerExit: (() -> Void)?

    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    #if DEBUG
    var debugView: NSView { view }
    func debugHighlight(_ index: Int) { view.highlighted = index; view.needsDisplay = true }
    #endif

    func show(app: NSRunningApplication, entries: [Entry], beside item: NSRect) {
        self.app = app
        itemFrame = item
        view.appName = app.localizedName ?? "App"
        view.icon = app.icon
        view.entries = entries
        view.highlighted = nil
        view.needsDisplay = true

        let size = view.preferredSize
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(item) }) ?? NSScreen.main
        let bounds = screen?.frame ?? item
        var origin: NSPoint
        if item.midX < bounds.minX + 150 {          // Dock on the left
            origin = NSPoint(x: item.maxX + 10, y: item.midY - size.height / 2)
        } else if item.midX > bounds.maxX - 150 {   // Dock on the right
            origin = NSPoint(x: item.minX - 10 - size.width, y: item.midY - size.height / 2)
        } else {                                     // Dock at the bottom
            origin = NSPoint(x: item.midX - size.width / 2, y: item.maxY + 10)
        }
        origin.x = min(max(origin.x, bounds.minX + 6), bounds.maxX - size.width - 6)
        origin.y = min(max(origin.y, bounds.minY + 6), bounds.maxY - size.height - 6)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        app = nil
    }

    private func focus(_ index: Int) {
        guard index < view.entries.count, let app else { return }
        let window = view.entries[index].window
        if view.entries[index].minimized {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.unhide()
        app.activate()
        hide()
    }

    private func close(_ index: Int) {
        guard index < view.entries.count, let app else { return }
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(view.entries[index].window, kAXCloseButtonAttribute as CFString,
                                         &button) == .success, let button {
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        }
        // Refresh once the window has gone (an app may ask to save first).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.isVisible, self.app == app else { return }
            let entries = Entry.windows(of: app)
            if entries.isEmpty { self.hide() } else { self.show(app: app, entries: entries, beside: self.itemFrame) }
        }
    }
}

private final class WindowListView: NSView {
    static let width: CGFloat = 320
    static let header: CGFloat = 46
    static let rowHeight: CGFloat = 30
    static let padding: CGFloat = 6

    var appName = ""
    var icon: NSImage?
    var entries: [WindowListPanel.Entry] = []
    var highlighted: Int?
    var onFocus: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onExit: (() -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var preferredSize: NSSize {
        NSSize(width: Self.width, height: Self.header + CGFloat(entries.count) * Self.rowHeight + Self.padding * 2)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    private func rowRect(_ index: Int) -> NSRect {
        NSRect(x: Self.padding, y: Self.padding + Self.header + CGFloat(index) * Self.rowHeight,
               width: bounds.width - Self.padding * 2, height: Self.rowHeight)
    }

    private func closeRect(_ index: Int) -> NSRect {
        let row = rowRect(index)
        return NSRect(x: row.maxX - 28, y: row.minY, width: 28, height: row.height)
    }

    private func row(at point: NSPoint) -> Int? {
        let index = Int(floor((point.y - Self.padding - Self.header) / Self.rowHeight))
        return point.y >= Self.padding + Self.header && index >= 0 && index < entries.count ? index : nil
    }

    override func mouseMoved(with event: NSEvent) {
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index != highlighted { highlighted = index; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        highlighted = nil
        needsDisplay = true
        onExit?()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = row(at: point) else { return }
        if closeRect(index).contains(point) { onClose?(index) } else { onFocus?(index) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor.windowBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.stroke()

        // Header: icon, app name, window count.
        let headerIcon = NSRect(x: Self.padding + 10, y: Self.padding + 8, width: 26, height: 26)
        icon?.draw(in: headerIcon)
        let count = entries.count == 1 ? "1 window" : "\(entries.count) windows"
        let countText = NSAttributedString(string: count, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        let countSize = countText.size()
        countText.draw(at: NSPoint(x: bounds.width - Self.padding - 10 - countSize.width,
                                   y: headerIcon.midY - countSize.height / 2))
        draw(appName, font: .systemFont(ofSize: 13, weight: .semibold), color: .labelColor,
             in: NSRect(x: headerIcon.maxX + 10, y: headerIcon.minY,
                        width: bounds.width - headerIcon.maxX - countSize.width - 40, height: headerIcon.height))
        NSColor.separatorColor.setFill()
        NSRect(x: Self.padding + 6, y: Self.padding + Self.header - 4, width: bounds.width - 2 * Self.padding - 12, height: 1).fill()

        // One line per window.
        for (index, entry) in entries.enumerated() {
            let row = rowRect(index)
            let selected = index == highlighted
            if selected {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: row, xRadius: 6, yRadius: 6).fill()
            }
            let textColor: NSColor = selected ? .alternateSelectedControlTextColor
                : entry.minimized ? .secondaryLabelColor : .labelColor
            let small = NSRect(x: row.minX + 10, y: row.midY - 9, width: 18, height: 18)
            icon?.draw(in: small, from: .zero, operation: .sourceOver, fraction: entry.minimized ? 0.5 : 1)

            var right = row.maxX - 10
            if selected {
                let close = closeRect(index)
                let mark = NSBezierPath()
                let c = NSPoint(x: close.midX, y: close.midY)
                mark.move(to: NSPoint(x: c.x - 4, y: c.y - 4)); mark.line(to: NSPoint(x: c.x + 4, y: c.y + 4))
                mark.move(to: NSPoint(x: c.x + 4, y: c.y - 4)); mark.line(to: NSPoint(x: c.x - 4, y: c.y + 4))
                mark.lineWidth = 1.6
                NSColor.alternateSelectedControlTextColor.setStroke()
                mark.stroke()
                right = close.minX
            } else if entry.minimized {
                let note = NSAttributedString(string: "minimized", attributes: [
                    .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
                let size = note.size()
                note.draw(at: NSPoint(x: right - size.width, y: row.midY - size.height / 2))
                right -= size.width + 8
            }
            draw(entry.title, font: .systemFont(ofSize: 13), color: textColor,
                 in: NSRect(x: small.maxX + 10, y: row.minY, width: right - small.maxX - 14, height: row.height))
        }
    }

    private func draw(_ string: String, font: NSFont, color: NSColor, in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let height = text.size().height
        text.draw(in: NSRect(x: rect.minX, y: rect.midY - height / 2, width: max(rect.width, 0), height: height))
    }
}
