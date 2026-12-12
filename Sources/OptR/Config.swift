import Foundation

enum DialogPosition: String, CaseIterable { case bottomLeft, center, free }
enum OpenWith: String, CaseIterable { case empty, last }
enum Suggestions: String, CaseIterable { case off, paths, all }
enum DesktopMode: String, CaseIterable { case minimize, hide }
enum ControlOpens: String, CaseIterable { case systemSettings, optrSettings }

/// User settings, stored as JSON in ~/Library/Application Support/OptR/config.json.
/// The file is re-read every time the dialog opens, so edits apply immediately.
struct Config: Codable {
    // Run box
    var width: Double = 450
    var height: Double = 124
    var position: DialogPosition = .bottomLeft
    var freeOrigin: [Double]? = nil
    var openWith: OpenWith = .empty
    var suggestions: Suggestions = .all
    var showDestination: Bool = false

    // Show desktop (Option+D)
    var showDesktopHotKey: Bool = true
    var desktopMode: DesktopMode = .minimize
    var exitFullScreen: Bool = true
    var restoreFullScreen: Bool = false

    // Dock
    var dockClickToMinimize: Bool = false
    var dockHoverWindows: Bool = false

    // Shortcuts
    var finderHotKey: Bool = true
    var activityMonitorHotKey: Bool = true
    var lockHotKey: Bool = true

    // Windows names
    var paintApp: String = "Freeform"
    var controlOpens: ControlOpens = .systemSettings

    // General
    var showMenuBarIcon: Bool = true
    var terminalApp: String = "Terminal"
    var historyLimit: Int = 200
    var aliases: [String: String] = Config.defaultAliases

    static let defaultAliases: [String: String] = [
        "calc": "Calculator",
        "notepad": "TextEdit",
        "cmd": "Terminal",
        "explorer": "Finder",
        "control": "System Settings",
        "settings": "System Settings",
        "taskmgr": "Activity Monitor",
        "snippingtool": "Screenshot",
        "msinfo32": "System Information",
        "winver": "About This Mac",
        "stikynot": "Stickies",
        "write": "TextEdit",
        "wordpad": "TextEdit",
        "wt": "Terminal",
        "powershell": "Terminal",
        "devmgmt.msc": "System Information",
        // Microsoft Office and browsers
        "excel": "Microsoft Excel",
        "winword": "Microsoft Word",
        "powerpnt": "Microsoft PowerPoint",
        "outlook": "Microsoft Outlook",
        "onenote": "Microsoft OneNote",
        "msteams": "Microsoft Teams",
        "teams": "Microsoft Teams",
        "msedge": "Microsoft Edge",
        "chrome": "Google Chrome",
        "firefox": "Firefox",
        "iexplore": "Safari",
        "code": "Visual Studio Code",
        // Control Panel pages and shell folders
        "appwiz.cpl": "/Applications",
        "ncpa.cpl": "x-apple.systempreferences:com.apple.Network-Settings.extension",
        "desk.cpl": "x-apple.systempreferences:com.apple.Displays-Settings.extension",
        "mmsys.cpl": "x-apple.systempreferences:com.apple.Sound-Settings.extension",
        "sndvol": "x-apple.systempreferences:com.apple.Sound-Settings.extension",
        "timedate.cpl": "x-apple.systempreferences:com.apple.Date-Time-Settings.extension",
        "bluetooth": "x-apple.systempreferences:com.apple.BluetoothSettings",
        "printers": "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension",
        "shell:startup": "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
        "%appdata%": "~/Library/Application Support",
        "appdata": "~/Library/Application Support",
        "%userprofile%": "~",
    ]

    init() {}

    private enum Key: String, CodingKey {
        case width, height, position, freeOrigin, openWith, suggestions, showDestination
        case showDesktopHotKey, desktopMode, exitFullScreen, restoreFullScreen
        case dockClickToMinimize, dockHoverWindows, finderHotKey, activityMonitorHotKey, lockHotKey
        case paintApp, controlOpens, showMenuBarIcon, terminalApp, historyLimit, aliases
        case clearOnOpen   // version 1.0, replaced by openWith
    }

    /// Lenient: a missing or unreadable value keeps its default instead of
    /// discarding the whole file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func get<T: Decodable>(_ key: Key, _ value: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        func getEnum<T: RawRepresentable>(_ key: Key, _ value: inout T) where T.RawValue == String {
            if let raw = try? c.decodeIfPresent(String.self, forKey: key), let v = T(rawValue: raw) { value = v }
        }
        get(.width, &width); get(.height, &height)
        getEnum(.position, &position)
        if let origin = try? c.decodeIfPresent([Double].self, forKey: .freeOrigin) { freeOrigin = origin }
        getEnum(.openWith, &openWith)
        if !c.contains(.openWith), let clear = try? c.decodeIfPresent(Bool.self, forKey: .clearOnOpen), !clear {
            openWith = .last
        }
        getEnum(.suggestions, &suggestions)
        get(.showDestination, &showDestination)
        get(.showDesktopHotKey, &showDesktopHotKey)
        getEnum(.desktopMode, &desktopMode)
        get(.exitFullScreen, &exitFullScreen); get(.restoreFullScreen, &restoreFullScreen)
        get(.dockClickToMinimize, &dockClickToMinimize)
        get(.dockHoverWindows, &dockHoverWindows)
        get(.finderHotKey, &finderHotKey); get(.activityMonitorHotKey, &activityMonitorHotKey); get(.lockHotKey, &lockHotKey)
        get(.paintApp, &paintApp)
        getEnum(.controlOpens, &controlOpens)
        get(.showMenuBarIcon, &showMenuBarIcon); get(.terminalApp, &terminalApp)
        get(.historyLimit, &historyLimit); get(.aliases, &aliases)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(width, forKey: .width); try c.encode(height, forKey: .height)
        try c.encode(position.rawValue, forKey: .position)
        try c.encodeIfPresent(freeOrigin, forKey: .freeOrigin)
        try c.encode(openWith.rawValue, forKey: .openWith)
        try c.encode(suggestions.rawValue, forKey: .suggestions)
        try c.encode(showDestination, forKey: .showDestination)
        try c.encode(showDesktopHotKey, forKey: .showDesktopHotKey)
        try c.encode(desktopMode.rawValue, forKey: .desktopMode)
        try c.encode(exitFullScreen, forKey: .exitFullScreen)
        try c.encode(restoreFullScreen, forKey: .restoreFullScreen)
        try c.encode(dockClickToMinimize, forKey: .dockClickToMinimize)
        try c.encode(dockHoverWindows, forKey: .dockHoverWindows)
        try c.encode(finderHotKey, forKey: .finderHotKey)
        try c.encode(activityMonitorHotKey, forKey: .activityMonitorHotKey)
        try c.encode(lockHotKey, forKey: .lockHotKey)
        try c.encode(paintApp, forKey: .paintApp)
        try c.encode(controlOpens.rawValue, forKey: .controlOpens)
        try c.encode(showMenuBarIcon, forKey: .showMenuBarIcon)
        try c.encode(terminalApp, forKey: .terminalApp)
        try c.encode(historyLimit, forKey: .historyLimit)
        try c.encode(aliases, forKey: .aliases)
    }

    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("OptR", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let fileURL = directory.appendingPathComponent("config.json")

    /// Loads the config, writing a default file on first run. A malformed file
    /// falls back to defaults without being overwritten.
    static func load() -> Config {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            let config = Config()
            try? config.save()
            return config
        }
        return loadIfValid() ?? Config()
    }

    /// The config as saved, or nil if the file is missing or has a syntax error.
    /// Used before rewriting the file, so a broken file is never replaced by defaults.
    static func loadIfValid() -> Config? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: Config.fileURL, options: .atomic)
    }
}

/// Command history, newest last. Recalled with Up/Down in the dialog.
final class History {
    private(set) var items: [String] = []
    private let url = Config.directory.appendingPathComponent("history.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            items = saved
        }
    }

    func add(_ command: String, limit: Int) {
        items.removeAll { $0 == command }
        items.append(command)
        if items.count > max(limit, 1) {
            items.removeFirst(items.count - max(limit, 1))
        }
        try? JSONEncoder().encode(items).write(to: url, options: .atomic)
    }
}
