import AppKit

/// OptR Settings: every option, grouped as in the design. Changes apply and
/// save at once; macOS's own settings (Dock, screenshots, login) are read
/// from and written to macOS, not to OptR's file.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    var config: () -> Config = { Config() }
    var update: ((inout Config) -> Void) -> Void = { _ in }
    var onEditAliases: () -> Void = {}
    var onOpenConfigFile: () -> Void = {}

    private var window: EditingWindow?
    private var refreshers: [() -> Void] = []

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        refreshers.forEach { $0() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()   // e.g. Accessibility was just allowed in System Settings
    }

    // MARK: - Layout

    private func makeWindow() -> EditingWindow {
        let window = EditingWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 760),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                   backing: .buffered, defer: false)
        window.title = "OptR Settings"
        window.minSize = NSSize(width: 520, height: 400)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.onCancel = { [weak window] in window?.close() }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 24, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false

        func add(_ title: String, _ rows: [NSView]) {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            if !stack.arrangedSubviews.isEmpty { stack.setCustomSpacing(18, after: stack.arrangedSubviews.last!) }
            stack.addArrangedSubview(label)
            let box = section(rows)
            stack.addArrangedSubview(box)
            box.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48).isActive = true
        }

        add("Run box", [
            segmented("Opens at", nil, ["Bottom left", "Centre", "Last place"],
                      get: { DialogPosition.allCases.firstIndex(of: $0.position)! },
                      set: { $0.position = DialogPosition.allCases[$1] }),
            segmented("Opens with", nil, ["Empty box", "Last command, selected"],
                      get: { OpenWith.allCases.firstIndex(of: $0.openWith)! },
                      set: { $0.openWith = OpenWith.allCases[$1] }),
            segmented("Suggestions while typing", nil, ["Off", "Paths only", "Commands and paths"],
                      get: { Suggestions.allCases.firstIndex(of: $0.suggestions)! },
                      set: { $0.suggestions = Suggestions.allCases[$1] }),
            toggle("Show where a command will go",
                   "The hint line names one thing, such as “Opens Microsoft Excel”.",
                   get: { $0.showDestination }, set: { $0.showDestination = $1 }),
        ])

        let exitFull = toggle("Take full-screen windows out of full screen first",
                              "Full-screen windows can't be minimized. Adds about a second.",
                              get: { $0.exitFullScreen }, set: { $0.exitFullScreen = $1 })
        let restoreFull = toggle("Put them back in full screen when I press it again", nil,
                                 get: { $0.restoreFullScreen }, set: { $0.restoreFullScreen = $1 })
        add("Show desktop · Option+D", [
            toggle("Option+D shows the desktop", nil,
                   get: { $0.showDesktopHotKey }, set: { $0.showDesktopHotKey = $1 }),
            segmented("When I press Option+D",
                      "Minimize works like Win+D and needs Accessibility. Hide is instant and needs no permission.",
                      ["Minimize windows", "Hide apps"],
                      get: { DesktopMode.allCases.firstIndex(of: $0.desktopMode)! },
                      set: {
                          $0.desktopMode = DesktopMode.allCases[$1]
                          if $0.desktopMode == .minimize { SystemControl.requestAccessibility() }
                      }),
            exitFull, restoreFull,
        ])
        refreshers.append { [weak self] in
            let minimize = self?.config().desktopMode == .minimize
            for row in [exitFull, restoreFull] {
                (row.subviews.compactMap { $0 as? NSStackView }.first?.arrangedSubviews.last as? NSSwitch)?.isEnabled = minimize
            }
        }

        add("Dock", [
            systemToggle("Minimize windows into their app's icon",
                         "Stops minimized windows piling up beside the Trash.",
                         get: { SystemControl.dockMinimizeToApp }, set: { SystemControl.dockMinimizeToApp = $0 }),
            systemToggle("Show recent apps in the Dock", nil,
                         get: { SystemControl.dockShowRecents }, set: { SystemControl.dockShowRecents = $0 }),
            toggle("Show open windows when I hover over a Dock icon",
                   "A list with the app's icon; click a line to bring that window front. Needs Accessibility.",
                   get: { $0.dockHoverWindows },
                   set: {
                       $0.dockHoverWindows = $1
                       if $1 { SystemControl.requestAccessibility() }
                   }),
            toggle("Click the active app's icon to minimize it",
                   "Click again to bring its windows back, like the Windows taskbar. Needs Accessibility.",
                   get: { $0.dockClickToMinimize },
                   set: {
                       $0.dockClickToMinimize = $1
                       if $1 { SystemControl.requestAccessibility() }
                   }),
        ])

        add("Shortcuts", [
            toggle("Option+E opens Finder at my home folder", nil,
                   get: { $0.finderHotKey }, set: { $0.finderHotKey = $1 }),
            toggle("Ctrl+Shift+Esc opens Activity Monitor", nil,
                   get: { $0.activityMonitorHotKey }, set: { $0.activityMonitorHotKey = $1 }),
            toggle("Option+L locks the screen", nil,
                   get: { $0.lockHotKey }, set: { $0.lockHotKey = $1 }),
        ])

        add("Screenshots", [
            systemSegmented("⌘⇧3 and ⌘⇧4 save to",
                            "With Clipboard, ⌘⇧4 works like Win+Shift+S: drag over part of the screen, then paste.",
                            ["Clipboard", "Desktop"],
                            get: { SystemControl.screenshotsToClipboard ? 0 : 1 },
                            set: { SystemControl.screenshotsToClipboard = $0 == 0 }),
        ])

        add("Windows names", [
            paintRow(),
            popup("control and settings open", ["System Settings", "OptR Settings"],
                  get: { ControlOpens.allCases.firstIndex(of: $0.controlOpens)! },
                  set: { $0.controlOpens = ControlOpens.allCases[$1] }),
            buttonRow("Your own aliases", "Edit Aliases…") { [weak self] in self?.onEditAliases() },
        ])

        add("General", [
            systemToggle("Launch at login", nil,
                         get: { SystemControl.launchAtLogin }, set: { SystemControl.launchAtLogin = $0 }),
            toggle("Show OptR in the menu bar", nil,
                   get: { $0.showMenuBarIcon }, set: { $0.showMenuBarIcon = $1 }),
            accessibilityRow(),
            buttonRow("Settings file", "Open config.json") { [weak self] in self?.onOpenConfigFile() },
        ])

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = document
        window.contentView = scroll
        NSLayoutConstraint.activate([
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        return window
    }

    // MARK: - Building blocks

    private func section(_ rows: [NSView]) -> NSView {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 8
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = .zero
        box.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let line = NSBox()
                line.boxType = .separator
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        box.contentView?.addSubview(stack)
        if let content = box.contentView {
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: content.topAnchor),
                stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            ])
        }
        return box
    }

    /// A row: title (and an optional grey line under it) on the left, a control on the right.
    private func row(_ title: String, _ detail: String?, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        let texts = NSStackView(views: [label])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        if let detail {
            let small = NSTextField(wrappingLabelWithString: detail)
            small.font = .systemFont(ofSize: 11)
            small.textColor = .secondaryLabelColor
            small.preferredMaxLayoutWidth = 300
            texts.addArrangedSubview(small)
        }
        texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let line = NSStackView(views: [texts, spacer, control])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = 16
        line.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        let container = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }

    private func toggle(_ title: String, _ detail: String?,
                        get: @escaping (Config) -> Bool, set: @escaping (inout Config, Bool) -> Void) -> NSView {
        let control = ActionSwitch()
        control.onChange = { [weak self] on in self?.update { set(&$0, on) } }
        refreshers.append { [weak self, weak control] in
            guard let self else { return }
            control?.state = get(self.config()) ? .on : .off
        }
        return row(title, detail, control)
    }

    private func systemToggle(_ title: String, _ detail: String?,
                              get: @escaping () -> Bool, set: @escaping (Bool) -> Void) -> NSView {
        let control = ActionSwitch()
        control.onChange = { on in set(on) }
        refreshers.append { [weak control] in control?.state = get() ? .on : .off }
        return row(title, detail, control)
    }

    private func segmented(_ title: String, _ detail: String?, _ labels: [String],
                           get: @escaping (Config) -> Int, set: @escaping (inout Config, Int) -> Void) -> NSView {
        let control = ActionSegments(labels: labels)
        control.onChange = { [weak self] index in self?.update { set(&$0, index) } }
        refreshers.append { [weak self, weak control] in
            guard let self else { return }
            control?.selectedSegment = get(self.config())
        }
        return row(title, detail, control)
    }

    private func systemSegmented(_ title: String, _ detail: String?, _ labels: [String],
                                 get: @escaping () -> Int, set: @escaping (Int) -> Void) -> NSView {
        let control = ActionSegments(labels: labels)
        control.onChange = { index in set(index) }
        refreshers.append { [weak control] in control?.selectedSegment = get() }
        return row(title, detail, control)
    }

    private func popup(_ title: String, _ labels: [String],
                       get: @escaping (Config) -> Int, set: @escaping (inout Config, Int) -> Void) -> NSView {
        let control = ActionPopUp()
        control.addItems(withTitles: labels)
        control.onChange = { [weak self] index in self?.update { set(&$0, index) } }
        refreshers.append { [weak self, weak control] in
            guard let self else { return }
            control?.selectItem(at: get(self.config()))
        }
        return row(title, nil, control)
    }

    private func buttonRow(_ title: String, _ button: String, action: @escaping () -> Void) -> NSView {
        let control = ActionButton(title: button, action: action)
        return row(title, nil, control)
    }

    /// mspaint: Freeform, Preview, or any app chosen from disk. A copied image
    /// always opens in Preview.
    private func paintRow() -> NSView {
        let control = ActionPopUp()
        let fixed = ["Freeform", "Preview"]
        func rebuild(_ current: String) {
            control.removeAllItems()
            control.addItems(withTitles: ["Freeform (blank canvas)", "Preview"])
            if !fixed.contains(current) { control.addItem(withTitle: current) }
            control.menu?.addItem(.separator())
            control.addItem(withTitle: "Other app…")
            control.selectItem(at: fixed.firstIndex(of: current) ?? 2)
        }
        control.onChange = { [weak self] index in
            guard let self else { return }
            let title = control.titleOfSelectedItem ?? ""
            if title == "Other app…" {
                let panel = NSOpenPanel()
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                panel.allowedContentTypes = [.application]
                panel.prompt = "Choose"
                if panel.runModal() == .OK, let url = panel.url {
                    let name = url.deletingPathExtension().lastPathComponent
                    self.update { $0.paintApp = name }
                }
                rebuild(self.config().paintApp)
            } else {
                let name = index < fixed.count ? fixed[index] : title
                self.update { $0.paintApp = name }
            }
        }
        refreshers.append { [weak self] in
            guard let self else { return }
            rebuild(self.config().paintApp)
        }
        return row("mspaint opens", "A copied image always opens in Preview, ready to edit.", control)
    }

    private func accessibilityRow() -> NSView {
        let button = ActionButton(title: "Open System Settings") {
            SystemControl.requestAccessibility()
            SystemControl.openAccessibilitySettings()
        }
        let view = row("Accessibility permission", "…", button)
        let detail = (view.subviews.first as? NSStackView)?.arrangedSubviews.first as? NSStackView
        let small = detail?.arrangedSubviews.last as? NSTextField
        refreshers.append { [weak small] in
            if SystemControl.hasAccessibility {
                small?.stringValue = "Allowed."
                small?.textColor = .systemGreen
            } else {
                small?.stringValue = "Not allowed. Needed only for Minimize and the Dock options."
                small?.textColor = .systemRed
            }
        }
        return view
    }
}

// MARK: - Controls with closures

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class ActionSwitch: NSSwitch {
    var onChange: ((Bool) -> Void)?
    init() {
        super.init(frame: .zero)
        target = self
        action = #selector(changed)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func changed() { onChange?(state == .on) }
}

private final class ActionSegments: NSSegmentedControl {
    var onChange: ((Int) -> Void)?
    convenience init(labels: [String]) {
        self.init(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
        target = self
        action = #selector(changed)
        controlSize = .small
        font = .systemFont(ofSize: 11)
    }
    @objc private func changed() { onChange?(selectedSegment) }
}

private final class ActionPopUp: NSPopUpButton {
    var onChange: ((Int) -> Void)?
    init() {
        super.init(frame: .zero, pullsDown: false)
        target = self
        action = #selector(changed)
        controlSize = .small
        font = .systemFont(ofSize: 12)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func changed() { onChange?(indexOfSelectedItem) }
}

private final class ActionButton: NSButton {
    private var handler: () -> Void = {}
    convenience init(title: String, action: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        handler = action
        target = self
        self.action = #selector(clicked)
        controlSize = .small
        font = .systemFont(ofSize: 12)
    }
    @objc private func clicked() { handler() }
}
