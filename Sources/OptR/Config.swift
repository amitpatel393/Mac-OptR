import Foundation

/// User settings, stored as JSON in ~/Library/Application Support/OptR/config.json.
/// The file is re-read every time the dialog opens, so edits apply immediately.
struct Config: Codable {
    var width: Double = 450
    var height: Double = 124
    var clearOnOpen: Bool = true
    var showMenuBarIcon: Bool = true
    var showDesktopHotKey: Bool = true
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
        "mspaint": "Preview",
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

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? d.width
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? d.height
        clearOnOpen = try c.decodeIfPresent(Bool.self, forKey: .clearOnOpen) ?? d.clearOnOpen
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? d.showMenuBarIcon
        showDesktopHotKey = try c.decodeIfPresent(Bool.self, forKey: .showDesktopHotKey) ?? d.showDesktopHotKey
        terminalApp = try c.decodeIfPresent(String.self, forKey: .terminalApp) ?? d.terminalApp
        historyLimit = try c.decodeIfPresent(Int.self, forKey: .historyLimit) ?? d.historyLimit
        aliases = try c.decodeIfPresent([String: String].self, forKey: .aliases) ?? d.aliases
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
