import AppKit
import ApplicationServices
import ServiceManagement

/// macOS's own settings that OptR switches for you, and system actions.
enum SystemControl {

    // MARK: - Dock

    /// "Minimize windows into application icon".
    static var dockMinimizeToApp: Bool {
        get { bool("minimize-to-application", in: "com.apple.dock") ?? false }
        set { setDock("minimize-to-application", newValue) }
    }

    /// "Show suggested and recent apps in Dock".
    static var dockShowRecents: Bool {
        get { bool("show-recents", in: "com.apple.dock") ?? true }
        set { setDock("show-recents", newValue) }
    }

    private static func setDock(_ key: String, _ value: Bool) {
        run("/usr/bin/defaults", ["write", "com.apple.dock", key, "-bool", value ? "true" : "false"])
        run("/usr/bin/killall", ["Dock"])
    }

    // MARK: - Screenshots

    /// Where ⌘⇧3 and ⌘⇧4 put screenshots: the clipboard, or a file.
    static var screenshotsToClipboard: Bool {
        get {
            CFPreferencesAppSynchronize("com.apple.screencapture" as CFString)
            return (CFPreferencesCopyAppValue("target" as CFString, "com.apple.screencapture" as CFString) as? String) == "clipboard"
        }
        set {
            run("/usr/bin/defaults", ["write", "com.apple.screencapture", "target", newValue ? "clipboard" : "file"])
            run("/usr/bin/killall", ["SystemUIServer"])
        }
    }

    private static func bool(_ key: String, in domain: String) -> Bool? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? Bool
    }

    // MARK: - Accessibility

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own "allow OptR to control this computer" prompt, which
    /// leads to System Settings. Returns whether OptR is already allowed.
    @discardableResult
    static func requestAccessibility() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Launch at login

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSApp.activate(ignoringOtherApps: true)
                NSAlert(error: error).runModal()
            }
        }
    }

    // MARK: - Power

    static func perform(_ action: PowerAction) {
        switch action {
        case .lock: lockScreen()
        case .sleep: run("/usr/bin/pmset", ["sleepnow"])
        case .shutDown: sendToLoginWindow("shut")
        case .restart: sendToLoginWindow("rest")
        case .logOut: sendToLoginWindow("rlgo")
        }
    }

    /// Locks the screen at once, like Ctrl+⌘+Q.
    static func lockScreen() {
        typealias LockFunction = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: LockFunction.self)()
        } else {
            run("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    /// Asks the login window to shut down, restart or log out. Apps with
    /// unsaved work still get to ask about it.
    private static func sendToLoginWindow(_ code: String) {
        let script = "tell application \"loginwindow\" to «event aevt\(code)»"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
    }

    // MARK: - Helpers

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
