import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var config = Config.load()
    private let history = History()
    private lazy var resolver = Resolver(config: config)
    private lazy var suggestions = SuggestionProvider(resolver: resolver, history: history)
    private lazy var controller = RunPanelController(history: history)
    private lazy var aliasEditor = AliasEditorController()
    private lazy var settings = SettingsWindowController()
    private let showDesktop = ShowDesktop()
    private let dockClick = DockClick()
    private let dockHover = DockHover()
    private var runKey: HotKey?
    private var hotKeys: [String: HotKey] = [:]
    private var statusItem: NSStatusItem?
    private var permissionTimer: Timer?
    /// Keeps macOS from napping OptR while a Dock feature is on (see applyDockClick).
    private var noNap: NSObjectProtocol?
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.onSubmit = { [weak self] in self?.execute($0, mode: $1, confirmed: $2) ?? .done }
        controller.onDescribe = { [weak self] text in
            guard let self else { return nil }
            return self.resolver.describe(self.resolver.resolve(text))
        }
        controller.suggestionsFor = { [weak self] in self?.suggestions.suggestions(for: $0) ?? [] }
        controller.onMoved = { [weak self] origin in
            guard self?.config.position == .free else { return }
            self?.update { $0.freeOrigin = [Double(origin.x), Double(origin.y)] }
        }
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        controller.onEditAliases = { [weak self] in self?.editAliases() }
        controller.onToggleLoginItem = { [weak self] in self?.toggleLoginItem() }

        settings.config = { [weak self] in self?.config ?? Config() }
        settings.update = { [weak self] change in self?.update(change) }
        settings.onEditAliases = { [weak self] in self?.editAliases() }
        settings.onOpenConfigFile = { [weak self] in self?.openConfig() }

        showDesktop.onNeedsAccessibility = { SystemControl.requestAccessibility() }

        Resolver.loginShellPath { [weak self] dirs in self?.resolver.pathDirs = dirs }

        runKey = HotKey(keyCode: kVK_ANSI_R, modifiers: optionKey) { [weak self] in self?.toggle() }
        if runKey == nil {
            let alert = NSAlert()
            alert.messageText = "OptR could not register Option+R"
            alert.informativeText = "Another application is already using this shortcut."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        if !CommandLine.arguments.contains("--snapshot") {
            enableLaunchAtLoginOnFirstRun()
            applyFirstRunDefaults()
            askForAccessibilityIfNeeded()
        }
        apply()
        if CommandLine.arguments.contains("--show") { toggle() }
        if CommandLine.arguments.contains("--settings") { openSettings() }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            snapshot(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        }
        #endif
    }

    #if DEBUG
    /// Renders README screenshots of the real windows to PNG files, without
    /// needing screen-recording permission: the Run box with its drop list,
    /// the Settings window and the Dock window list.
    private func snapshot(to folder: URL) {
        func capture(_ view: NSView) -> NSBitmapImageRep? {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep
        }
        /// Draws pieces (image, frame in screen points, corner radius) on a
        /// transparent canvas with soft shadows, and saves it.
        func compose(_ pieces: [(NSBitmapImageRep, NSRect, CGFloat)], _ name: String) {
            let union = pieces.map(\.1).reduce(NSRect.null) { $0.union($1) }
            let pad: CGFloat = 36
            let size = NSSize(width: union.width + 2 * pad, height: union.height + 2 * pad)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                             pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            for (image, frame, radius) in pieces {
                let rect = NSRect(x: frame.minX - union.minX + pad, y: frame.minY - union.minY + pad,
                                  width: frame.width, height: frame.height)
                let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowBlurRadius = 22
                shadow.shadowOffset = NSSize(width: 0, height: -8)
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
                shadow.set()
                NSColor(srgbRed: 0.925, green: 0.925, blue: 0.925, alpha: 1).setFill()
                path.fill()
                NSGraphicsContext.restoreGraphicsState()
                NSGraphicsContext.saveGraphicsState()
                path.addClip()
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState()
                NSColor.black.withAlphaComponent(0.14).setStroke()
                path.lineWidth = 1
                path.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name))
        }
        func shootRun(_ name: String) {
            let pieces = controller.debugWindows.enumerated().compactMap { index, window -> (NSBitmapImageRep, NSRect, CGFloat)? in
                guard let view = window.contentView, let image = capture(view) else { return nil }
                return (image, window.frame, index == 0 ? 12 : 6)
            }
            compose(pieces, name)
        }

        var steps: [() -> Void] = []
        steps.append { [self] in settings.show() }
        steps.append {
            if let window = NSApp.windows.first(where: { $0.title == "OptR Settings" }),
               let scroll = window.contentView as? NSScrollView, let document = scroll.documentView,
               let image = capture(document) {
                compose([(image, NSRect(origin: .zero, size: document.bounds.size), 12)], "settings.png")
                window.close()
            }
        }
        for (text, name) in [("", "run.png"), ("ex", "autofill-commands.png"),
                             ("~/Do", "autofill-paths.png"), (":d", "autofill-colon.png")] {
            steps.append { [self] in
                controller.show(config: config)
                if !text.isEmpty { controller.debugType(text) }
            }
            steps.append { [self] in
                shootRun(name)
                controller.hide()
            }
        }
        steps.append {
            guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" })
            else { return }
            let element = AXUIElementCreateApplication(finder.processIdentifier)
            let entries = [("Documents", false), ("Downloads", false), ("Projects", false), ("Desktop", true)].map {
                WindowListPanel.Entry(window: element, title: $0.0, minimized: $0.1)
            }
            let list = WindowListPanel()
            list.show(app: finder, entries: entries, beside: NSRect(x: 600, y: 10, width: 60, height: 60))
            list.debugHighlight(0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if let image = capture(list.debugView) {
                    compose([(image, list.frame, 12)], "dock-hover.png")
                }
                NSApp.terminate(nil)
            }
        }
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(index) * 0.5, execute: step)
        }
    }
    #endif

    // MARK: - Settings

    /// Changes the settings: re-reads the file (so hand edits are kept),
    /// applies the change, saves and puts it into effect.
    private func update(_ change: (inout Config) -> Void) {
        let fileExists = FileManager.default.fileExists(atPath: Config.fileURL.path)
        guard var fresh = Config.loadIfValid() ?? (fileExists ? nil : Config()) else {
            let alert = NSAlert()
            alert.messageText = "The settings file has an error"
            alert.informativeText = "Fix config.json (opened for you) so your settings aren't overwritten."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            openConfig()
            return
        }
        change(&fresh)
        try? fresh.save()
        config = fresh
        apply()
        settings.refresh()
    }

    /// Puts the current settings into effect: shortcuts, menu bar icon, Dock clicks.
    private func apply() {
        resolver.config = config
        applyMenuBarIcon()

        func setKey(_ name: String, _ enabled: Bool, _ code: Int, _ modifiers: Int, _ action: @escaping () -> Void) {
            if enabled, hotKeys[name] == nil {
                hotKeys[name] = HotKey(keyCode: code, modifiers: modifiers, action: action)
            } else if !enabled {
                hotKeys[name] = nil
            }
        }
        setKey("desktop", config.showDesktopHotKey, kVK_ANSI_D, optionKey) { [weak self] in self?.toggleDesktop() }
        setKey("finder", config.finderHotKey, kVK_ANSI_E, optionKey) {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
        }
        setKey("activity", config.activityMonitorHotKey, kVK_Escape, controlKey | shiftKey) { [weak self] in
            if let url = self?.resolver.findApp("Activity Monitor") {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        setKey("lock", config.lockHotKey, kVK_ANSI_L, optionKey) { SystemControl.lockScreen() }

        applyDockClick()
    }

    /// The Dock options need Accessibility; until it's allowed, check now and then.
    private func applyDockClick() {
        if !config.dockClickToMinimize { dockClick.stop() }
        if !config.dockHoverWindows { dockHover.stop() }

        // App Nap delays a background app's events and timers by up to
        // seconds, which makes the Dock features feel broken. OptR runs
        // nothing while idle, so staying awake costs nothing; it doesn't
        // stop the Mac or the display from sleeping.
        let dockFeatures = config.dockClickToMinimize || config.dockHoverWindows
        if dockFeatures, noNap == nil {
            noNap = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                          reason: "Responding to the Dock")
        } else if !dockFeatures, let activity = noNap {
            ProcessInfo.processInfo.endActivity(activity)
            noNap = nil
        }

        func startWanted() -> Bool {
            let clickReady = !config.dockClickToMinimize || dockClick.start()
            let hoverReady = !config.dockHoverWindows || dockHover.start()
            return clickReady && hoverReady
        }
        if startWanted() {
            permissionTimer?.invalidate()
            permissionTimer = nil
        } else if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                guard let self, startWanted() else { return }
                self.permissionTimer?.invalidate()
                self.permissionTimer = nil
                self.settings.refresh()
            }
        }
    }

    // MARK: - Dialog

    @objc private func toggle() {
        if controller.isVisible {
            controller.hide()
            return
        }
        config = Config.load()
        apply()
        controller.show(config: config)
    }

    @objc private func toggleDesktop() {
        controller.hide()
        showDesktop.toggle(config: config)
    }

    // MARK: - Running commands

    private func execute(_ command: String, mode: RunMode, confirmed: Bool, record: Bool = true) -> Outcome {
        let resolution = resolver.resolve(command)

        switch mode {
        case .reveal:
            return reveal(resolution, command)
        case .admin:
            guard case .terminal(let shellCommand) = resolution else {
                return .error("Run as admin works for commands that run in Terminal.")
            }
            if let error = runInTerminal("sudo " + shellCommand) { return .error(error) }
            if record { history.add(command, limit: config.historyLimit) }
            return .done
        case .normal:
            break
        }

        switch resolution {
        case .app(let url):
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .open(let url):
            guard NSWorkspace.shared.open(url) else { return .error("Cannot open “\(command)”.") }
        case .terminal(let shellCommand):
            if let error = runInTerminal(shellCommand) { return .error(error) }
        case .colon(let text):
            return runColon(text)
        case .paint:
            if let error = openPaint() { return .error(error) }
        case .systemSettings(let page):
            if let page { NSWorkspace.shared.open(page) } else { openApp("System Settings") }
        case .optrSettings:
            openSettings()
        case .power(let action):
            guard confirmed else { return .confirm(action.question) }
            SystemControl.perform(action)
        case .group(let parts):
            var failed: [String] = []
            for part in parts {
                if case .error = execute(part, mode: .normal, confirmed: false, record: false) { failed.append(part) }
            }
            if failed.count == parts.count { return .error("Cannot find \(Resolver.listed(failed)).") }
            if !failed.isEmpty {
                if record { history.add(command, limit: config.historyLimit) }
                return .info("Opened, except \(Resolver.listed(failed))")
            }
        case .notFound:
            return .error("Cannot find “\(command)”. Check the name and try again.")
        }
        if record { history.add(command, limit: config.historyLimit) }
        return .done
    }

    /// ⌘Enter: show the app, file or program in Finder instead of opening it.
    private func reveal(_ resolution: Resolution, _ command: String) -> Outcome {
        var target: URL?
        switch resolution {
        case .app(let url): target = url
        case .open(let url) where url.isFileURL: target = url
        case .terminal(let shellCommand):
            if let path = resolver.findExecutable(Resolver.split(shellCommand).head) {
                target = URL(fileURLWithPath: path)
            }
        default: break
        }
        guard let target else { return .error("Nothing to show in Finder for “\(command)”.") }
        NSWorkspace.shared.activateFileViewerSelecting([target])
        history.add(command, limit: config.historyLimit)
        return .done
    }

    /// mspaint: a copied image opens in Preview; otherwise the chosen app.
    private func openPaint() -> String? {
        let pasteboard = NSPasteboard.general
        let types = pasteboard.types ?? []
        if (types.contains(.png) || types.contains(.tiff)) && !types.contains(.fileURL),
           let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: ".")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Pasted image \(stamp).png")
            if (try? png.write(to: file)) != nil, let preview = resolver.findApp("Preview") {
                NSWorkspace.shared.open([file], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
                return nil
            }
        }
        guard let app = resolver.findApp(config.paintApp) ?? resolver.findApp("Preview") else {
            return "Cannot find \(config.paintApp)."
        }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        return nil
    }

    private func openApp(_ name: String) {
        if let url = resolver.findApp(name) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Runs a shell command in a new terminal window, via a self-deleting
    /// .command script. The dialog never waits on the command.
    private func runInTerminal(_ command: String) -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let known = ["zsh", "bash", "fish"].contains((shell as NSString).lastPathComponent)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("optr-\(UUID().uuidString).command")
        let script = """
        #!\(known ? shell : "/bin/zsh") -il
        rm -f -- \(Resolver.shellQuote(file.path))
        cd ~
        clear
        \(command)

        """
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch {
            return "Cannot run “\(command)”."
        }
        if let terminal = resolver.findApp(config.terminalApp) {
            NSWorkspace.shared.open([file], withApplicationAt: terminal,
                                    configuration: NSWorkspace.OpenConfiguration())
        } else if !NSWorkspace.shared.open(file) {
            return "Cannot open a terminal."
        }
        return nil
    }

    // MARK: - : commands

    private func runColon(_ text: String) -> Outcome {
        let words = text.lowercased().split(separator: " ").map(String.init)
        let name = words.first ?? ""
        let argument = words.count > 1 ? words[1] : ""
        let value = words.count > 2 ? words[2] : argument
        func onOff(_ word: String) -> Bool? { word == "on" ? true : word == "off" ? false : nil }
        let usage = Outcome.error("Unknown command. Type :help for the list.")

        switch name {
        case ":desktop":
            toggleDesktop()
            return .done
        case ":settings":
            openSettings()
            return .done
        case ":aliases":
            editAliases()
            return .done
        case ":config":
            openConfig()
            return .done
        case ":help":
            showHelp()
            return .done
        case ":quit":
            NSApp.terminate(nil)
            return .done
        case ":shots":
            guard ["clipboard", "file", "desktop"].contains(argument) else { return usage }
            SystemControl.screenshotsToClipboard = argument == "clipboard"
            return .info(argument == "clipboard" ? "⌘⇧3 and ⌘⇧4 now copy to the clipboard"
                                                 : "⌘⇧3 and ⌘⇧4 now save to the Desktop")
        case ":dock":
            guard let on = onOff(value) else { return usage }
            switch argument {
            case "merge":
                SystemControl.dockMinimizeToApp = on
                return .info(on ? "Windows now minimize into their app's icon" : "Minimized windows go beside the Trash")
            case "recents":
                SystemControl.dockShowRecents = on
                return .info(on ? "Recent apps shown in the Dock" : "Recent apps hidden from the Dock")
            case "click":
                update { $0.dockClickToMinimize = on }
                if on && !SystemControl.hasAccessibility {
                    SystemControl.requestAccessibility()
                    return .error("Allow OptR under Accessibility first. Opening System Settings…")
                }
                return .info(on ? "Click the active app's Dock icon to minimize it" : "Dock clicks work as normal")
            case "hover":
                update { $0.dockHoverWindows = on }
                if on && !SystemControl.hasAccessibility {
                    SystemControl.requestAccessibility()
                    return .error("Allow OptR under Accessibility first. Opening System Settings…")
                }
                return .info(on ? "Hover over a Dock icon to see its windows" : "No window list on Dock hover")
            default:
                return usage
            }
        case ":d":
            if argument.isEmpty { toggleDesktop(); return .done }
            guard let mode = DesktopMode(rawValue: argument) else { return usage }
            update { $0.desktopMode = mode }
            if mode == .minimize && !SystemControl.hasAccessibility {
                SystemControl.requestAccessibility()
                return .error("Allow OptR under Accessibility first. Until then Option+D hides apps.")
            }
            return .info(mode == .minimize ? "Option+D now minimizes windows" : "Option+D now hides apps")
        case ":pos":
            let positions: [String: DialogPosition] = ["left": .bottomLeft, "center": .center, "centre": .center, "free": .free]
            guard let position = positions[argument] else { return usage }
            update { $0.position = position }
            return .info(["left": "Run now opens bottom left", "center": "Run now opens centred",
                          "centre": "Run now opens centred", "free": "Run now opens where you leave it"][argument]!)
        case ":login":
            guard let on = onOff(argument) else { return usage }
            SystemControl.launchAtLogin = on
            return .info(on ? "OptR starts at login" : "OptR won't start at login")
        default:
            return usage
        }
    }

    private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "OptR commands"
        alert.informativeText = colonCommands.map { "\($0.text)  —  \($0.note)" }.joined(separator: "\n")
            + "\n\n⌘Enter shows a file or app in Finder.\nCtrl+Shift+Enter runs a command as admin."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Menu bar

    private func applyMenuBarIcon() {
        if config.showMenuBarIcon, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "arrow.right.square",
                                         accessibilityDescription: "OptR")
            let menu = NSMenu()
            menu.delegate = self
            let run = NSMenuItem(title: "Run…", action: #selector(toggle), keyEquivalent: "r")
            run.keyEquivalentModifierMask = [.option]
            menu.addItem(run)
            let desktop = NSMenuItem(title: "Show Desktop", action: #selector(toggleDesktop), keyEquivalent: "d")
            desktop.keyEquivalentModifierMask = [.option]
            menu.addItem(desktop)
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Edit Aliases…", action: #selector(editAliases), keyEquivalent: ""))
            menu.addItem(loginItem)
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Quit OptR", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
            item.menu = menu
            statusItem = item
        } else if !config.showMenuBarIcon, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SystemControl.launchAtLogin ? .on : .off
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func editAliases() {
        aliasEditor.show()
    }

    @objc private func openConfig() {
        _ = Config.load()   // make sure the file exists
        NSWorkspace.shared.open(Config.fileURL)
    }

    /// The first time OptR runs from an Applications folder, start it at login.
    /// Turn it off in Settings, or in System Settings > General > Login Items.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didEnableLaunchAtLogin"
        let path = Bundle.main.bundlePath
        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path + "/"
        guard !UserDefaults.standard.bool(forKey: key),
              path.hasPrefix("/Applications/") || path.hasPrefix(userApps) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    /// On a Mac's first run: minimize windows into their app's icon (a macOS
    /// Dock setting, switchable in Settings), and ask for Accessibility, which
    /// the default Option+D, Dock hover and Dock click options use.
    private func applyFirstRunDefaults() {
        let key = "didApplyFirstRunDefaults"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if !SystemControl.dockMinimizeToApp { SystemControl.dockMinimizeToApp = true }
    }

    /// Shows macOS's Accessibility prompt at launch whenever a feature that
    /// needs it is on and OptR isn't allowed yet: on the first run, and after
    /// an update that macOS treats as a different app.
    private func askForAccessibilityIfNeeded() {
        let needed = config.dockHoverWindows || config.dockClickToMinimize
            || (config.showDesktopHotKey && config.desktopMode == .minimize)
        if needed && !SystemControl.hasAccessibility { SystemControl.requestAccessibility() }
    }

    @objc private func toggleLoginItem() {
        SystemControl.launchAtLogin.toggle()
        settings.refresh()
    }
}

// `OptR --disable-login` stops OptR starting at login (used when uninstalling).
if CommandLine.arguments.contains("--disable-login") {
    try? SMAppService.mainApp.unregister()
    exit(0)
}

// `OptR --resolve <command>` prints how a command would be executed, then exits.
// `OptR --suggest <text>` prints the autofill list for that text.
if CommandLine.arguments.count >= 3, ["--resolve", "--suggest"].contains(CommandLine.arguments[1]) {
    let text = CommandLine.arguments[2...].joined(separator: " ")
    let resolver = Resolver(config: Config.load())
    if CommandLine.arguments[1] == "--resolve" {
        let resolution = resolver.resolve(text)
        print(resolution, "|", resolver.describe(resolution) ?? "-")
    } else {
        for item in SuggestionProvider(resolver: resolver, history: History()).suggestions(for: text) {
            print(item.text, "—", item.note)
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
