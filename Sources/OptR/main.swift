import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var config = Config.load()
    private let history = History()
    private lazy var resolver = Resolver(config: config)
    private lazy var controller = RunPanelController(history: history)
    private lazy var aliasEditor = AliasEditorController()
    private let showDesktop = ShowDesktop()
    private var hotKey: HotKey?
    private var showDesktopKey: HotKey?
    private var statusItem: NSStatusItem?
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.onSubmit = { [weak self] in self?.execute($0) }
        controller.onEditAliases = { [weak self] in self?.editAliases() }
        controller.onOpenSettings = { [weak self] in self?.openConfig() }
        controller.onToggleLoginItem = { [weak self] in self?.toggleLoginItem() }
        applyMenuBarIcon()

        Resolver.loginShellPath { [weak self] dirs in self?.resolver.pathDirs = dirs }

        hotKey = HotKey(keyCode: kVK_ANSI_R, modifiers: optionKey) { [weak self] in self?.toggle() }
        if hotKey == nil {
            let alert = NSAlert()
            alert.messageText = "OptR could not register Option+R"
            alert.informativeText = "Another application is already using this shortcut."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        enableLaunchAtLoginOnFirstRun()
        if config.showDesktopHotKey {
            showDesktopKey = HotKey(keyCode: kVK_ANSI_D, modifiers: optionKey) { [weak self] in
                self?.controller.hide()
                self?.showDesktop.toggle()
            }
        }
        if CommandLine.arguments.contains("--show") { toggle() }
    }

    // MARK: - Dialog

    @objc private func toggle() {
        if controller.isVisible {
            controller.hide()
            return
        }
        config = Config.load()
        resolver.config = config
        applyMenuBarIcon()
        controller.show(config: config)
    }

    /// Runs a command. Returns nil on success or an error message.
    private func execute(_ command: String) -> String? {
        switch resolver.resolve(command) {
        case .app(let url):
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .open(let url):
            guard NSWorkspace.shared.open(url) else { return "Cannot open “\(command)”." }
        case .terminal(let shellCommand):
            if let error = runInTerminal(shellCommand) { return error }
        case .builtin(":quit"):
            NSApp.terminate(nil)
        case .builtin:
            openConfig()
            return nil   // not worth remembering
        case .notFound:
            return "Cannot find “\(command)”. Check the name and try again."
        }
        history.add(command, limit: config.historyLimit)
        return nil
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
            menu.addItem(.separator())
            let desktop = NSMenuItem(title: "Show Desktop", action: #selector(toggleDesktop), keyEquivalent: "d")
            desktop.keyEquivalentModifierMask = [.option]
            menu.addItem(desktop)
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Edit Aliases…", action: #selector(editAliases), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Edit Settings…", action: #selector(openConfig), keyEquivalent: ""))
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
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func editAliases() {
        aliasEditor.show()
    }

    @objc private func toggleDesktop() {
        showDesktop.toggle()
    }

    @objc private func openConfig() {
        _ = Config.load()   // make sure the file exists
        NSWorkspace.shared.open(Config.fileURL)
    }

    /// The first time OptR runs from /Applications, start it at login.
    /// Turn it off from the menu, or in System Settings > General > Login Items.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didEnableLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key),
              Bundle.main.bundlePath.hasPrefix("/Applications/") else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

// `OptR --resolve <command>` prints how a command would be executed, then exits.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--resolve" {
    let command = CommandLine.arguments[2...].joined(separator: " ")
    print(Resolver(config: Config.load()).resolve(command))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
