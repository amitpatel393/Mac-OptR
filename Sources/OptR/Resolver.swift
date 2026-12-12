import Foundation

enum PowerAction: String {
    case shutDown, restart, logOut, lock, sleep

    var question: String {
        switch self {
        case .shutDown: return "Shut down the Mac? Press Enter again to confirm."
        case .restart: return "Restart the Mac? Press Enter again to confirm."
        case .logOut: return "Log out? Press Enter again to confirm."
        case .lock: return "Lock the screen? Press Enter again to confirm."
        case .sleep: return "Put the Mac to sleep? Press Enter again to confirm."
        }
    }
}

/// What a typed command turns into.
enum Resolution {
    case app(URL)                    // launch an application
    case open(URL)                   // open a file, folder or URL with its default handler
    case terminal(String)            // run in a terminal window (output / interaction)
    case colon(String)               // a : command, handled by Commands
    case paint                       // mspaint
    case systemSettings(URL?)        // control, control printers, …
    case optrSettings                // control, when set to open OptR's own settings
    case power(PowerAction)          // shutdown /s, lock, …
    case group([String])             // an alias naming several targets
    case notFound
}

/// Decides how to execute a command. This is a single deterministic lookup,
/// not a search: a name either resolves exactly or it doesn't.
final class Resolver {
    var config: Config
    /// Directories searched for command-line programs. Replaced with the
    /// user's real login-shell PATH shortly after launch.
    var pathDirs: [String]

    private let fm = FileManager.default
    private let home = FileManager.default.homeDirectoryForCurrentUser

    init(config: Config) {
        self.config = config
        let env = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        pathDirs = (env + ":/opt/homebrew/bin:/usr/local/bin").split(separator: ":").map(String.init)
    }

    /// Pages of System Settings reachable as `control <name>`, as on Windows.
    static let controlPages: [String: String] = [
        "printers": "com.apple.Print-Scan-Settings.extension",
        "mouse": "com.apple.Mouse-Settings.extension",
        "keyboard": "com.apple.Keyboard-Settings.extension",
        "desktop": "com.apple.Wallpaper-Settings.extension",
        "display": "com.apple.Displays-Settings.extension",
        "sound": "com.apple.Sound-Settings.extension",
        "network": "com.apple.Network-Settings.extension",
        "bluetooth": "com.apple.BluetoothSettings",
        "datetime": "com.apple.Date-Time-Settings.extension",
        "timedate": "com.apple.Date-Time-Settings.extension",
        "userpasswords": "com.apple.Users-Groups-Settings.extension",
        "users": "com.apple.Users-Groups-Settings.extension",
        "power": "com.apple.Battery-Settings.extension",
        "accessibility": "com.apple.Accessibility-Settings.extension",
        "updates": "com.apple.Software-Update-Settings.extension",
    ]

    static let powerCommands: [String: PowerAction] = [
        "shutdown /s": .shutDown, "shutdown -s": .shutDown,
        "shutdown /r": .restart, "shutdown -r": .restart,
        "shutdown /l": .logOut, "shutdown -l": .logOut, "logoff": .logOut,
        "lock": .lock, "sleep": .sleep,
    ]

    func resolve(_ raw: String) -> Resolution {
        var input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return .notFound }

        // "> command" always runs in a terminal.
        if input.hasPrefix(">") {
            let command = input.dropFirst().trimmingCharacters(in: .whitespaces)
            return command.isEmpty ? .notFound : .terminal(command)
        }
        if input.hasPrefix(":") { return .colon(input) }

        let lower = input.lowercased().split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if let action = Resolver.powerCommands[lower] { return .power(action) }

        // Network share: \\server\share\folder -> smb://server/share/folder
        if input.hasPrefix("\\\\") {
            let path = input.dropFirst(2).replacingOccurrences(of: "\\", with: "/")
            guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "smb://" + encoded), !path.isEmpty else { return .notFound }
            return .open(url)
        }

        var (head, rest) = Resolver.split(input)
        let alias = config.aliases.first(where: { $0.key.lowercased() == head.lowercased() })?.value

        // mspaint and control keep their Windows meaning unless the alias was changed.
        if head.lowercased() == "mspaint", rest.isEmpty, alias == nil || alias == "Preview" {
            return .paint
        }
        if ["control", "settings"].contains(head.lowercased()), alias == nil || alias == "System Settings" {
            if rest.isEmpty {
                return config.controlOpens == .optrSettings ? .optrSettings : .systemSettings(nil)
            }
            if let page = Resolver.controlPages[rest.lowercased()] {
                return .systemSettings(URL(string: "x-apple.systempreferences:" + page))
            }
        }

        // Aliases replace the first word (calc -> Calculator). An alias whose
        // target lists several things separated by ";" opens them all.
        if let target = alias {
            if !target.hasPrefix(">"), target.contains(";"), rest.isEmpty {
                let parts = target.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                return .group(parts)
            }
            input = rest.isEmpty ? target : target + " " + rest
            (head, rest) = Resolver.split(input)
            if input.hasPrefix(">") || input.hasPrefix(":") { return resolve(input) }
        }

        // Explicit URLs.
        if Resolver.matches(input, #"^[A-Za-z][A-Za-z0-9+.-]*://\S+$"#)
            || Resolver.matches(input, #"^(mailto|tel|sms|facetime|x-apple\.systempreferences):\S+$"#),
           let url = URL(string: input) {
            return .open(url)
        }

        // Explicit paths: /..., ~..., ./...
        let unquoted = Resolver.unquote(input)
        if unquoted.hasPrefix("/") || unquoted.hasPrefix("~") || unquoted.hasPrefix(".") {
            if let url = existing(unquoted) { return resolveExisting(url) }
            // A program path followed by arguments.
            if !rest.isEmpty, let url = existing(Resolver.unquote(head)), isProgram(url) {
                return .terminal(input)
            }
            return .notFound
        }

        // Application by exact name.
        if let app = findApp(unquoted) { return .app(app) }

        // Command-line program on PATH: needs a terminal for its output.
        if !head.contains("/"), findExecutable(head) != nil { return .terminal(input) }

        // Something in the home folder (documents, Downloads/report.pdf).
        if let url = existing(unquoted) { return resolveExisting(url) }

        // Bare web addresses.
        if Resolver.matches(input, #"^localhost(:\d+)?(/\S*)?$"#), let url = URL(string: "http://" + input) {
            return .open(url)
        }
        // Only "www." names and common TLDs, so a mistyped filename such as
        // notes.txt is reported as not found instead of opened as a site.
        let tlds = "com|org|net|edu|gov|io|dev|app|ai|co|me|info|tv|xyz|uk|us|ca|de|fr|in|au|jp|nl|eu"
        if Resolver.matches(input.lowercased(), #"^(www\.[a-z0-9.-]+|[a-z0-9-]+(\.[a-z0-9-]+)*\.("# + tlds + #"))(:\d+)?(/\S*)?$"#),
           let url = URL(string: "https://" + input) {
            return .open(url)
        }
        return .notFound
    }

    /// One line for the hint: where a command will go, without running it.
    func describe(_ resolution: Resolution) -> String? {
        switch resolution {
        case .app(let url): return "Opens " + url.deletingPathExtension().lastPathComponent
        case .open(let url):
            if url.isFileURL {
                var isDir: ObjCBool = false
                fm.fileExists(atPath: url.path, isDirectory: &isDir)
                return (isDir.boolValue ? "Opens folder " : "Opens ") + (url.path == home.path ? "Home" : url.lastPathComponent)
            }
            if url.scheme == "smb" { return "Connects to " + (url.host ?? "the share") }
            if url.scheme == "x-apple.systempreferences" { return "Opens System Settings" }
            return "Opens " + (url.host ?? url.absoluteString)
        case .terminal: return "Runs in Terminal"
        case .colon: return nil
        case .paint: return "Opens " + config.paintApp
        case .systemSettings: return "Opens System Settings"
        case .optrSettings: return "Opens OptR Settings"
        case .power(let action):
            switch action {
            case .shutDown: return "Shuts down the Mac"
            case .restart: return "Restarts the Mac"
            case .logOut: return "Logs out"
            case .lock: return "Locks the screen"
            case .sleep: return "Puts the Mac to sleep"
            }
        case .group(let parts): return "Opens " + Resolver.listed(parts)
        case .notFound: return nil
        }
    }

    static func listed(_ parts: [String]) -> String {
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    // MARK: - Lookup

    func findApp(_ name: String) -> URL? {
        var wanted = name.lowercased()
        if wanted.hasSuffix(".app") { wanted.removeLast(4) }
        guard !wanted.isEmpty, !wanted.contains("/") else { return nil }

        let roots = appRoots + [
            "/System/Library/CoreServices",
            "/System/Library/CoreServices/Applications",
        ]
        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                if entry.dropLast(4).lowercased() == wanted {
                    return URL(fileURLWithPath: root).appendingPathComponent(entry)
                }
            }
        }
        return nil
    }

    /// Folders holding the apps people open by name.
    var appRoots: [String] {
        ["/Applications", "/System/Applications", "/System/Applications/Utilities",
         "/Applications/Utilities", home.appendingPathComponent("Applications").path]
    }

    /// Names of installed apps, for autofill.
    func appNames() -> [String] {
        var names = Set<String>()
        for root in appRoots {
            for entry in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where entry.hasSuffix(".app") {
                names.insert(String(entry.dropLast(4)))
            }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var executableCache: (dirs: [String], names: [String])?

    /// Names of command-line programs on PATH, for autofill.
    func executableNames() -> [String] {
        if let cache = executableCache, cache.dirs == pathDirs { return cache.names }
        var names = Set<String>()
        for dir in pathDirs {
            for entry in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !entry.hasPrefix(".") {
                names.insert(entry)
            }
        }
        let sorted = names.sorted()
        executableCache = (pathDirs, sorted)
        return sorted
    }

    func findExecutable(_ name: String) -> String? {
        for dir in pathDirs {
            let candidate = (dir as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue,
               fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Expands ~ and resolves relative paths against the home folder
    /// (as Win+R resolves against the user profile).
    func existing(_ path: String) -> URL? {
        let expanded = (path as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : home.appendingPathComponent(expanded)
        return fm.fileExists(atPath: url.path) ? url.standardizedFileURL : nil
    }

    private func isProgram(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
            && fm.isExecutableFile(atPath: url.path)
    }

    private func resolveExisting(_ url: URL) -> Resolution {
        if url.pathExtension.lowercased() == "app" { return .app(url) }
        if isProgram(url) { return .terminal(Resolver.shellQuote(url.path)) }
        return .open(url)
    }

    // MARK: - Helpers

    static func split(_ s: String) -> (head: String, rest: String) {
        guard let space = s.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return (s, "") }
        return (String(s[..<space]), s[space...].trimmingCharacters(in: .whitespaces))
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    static func unquote(_ s: String) -> String {
        guard s.count >= 2, let first = s.first, first == s.last, first == "\"" || first == "'" else { return s }
        return String(s.dropFirst().dropLast())
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Asks the user's login shell for its PATH, so programs installed via
    /// Homebrew etc. are found even though GUI apps get a minimal PATH.
    static func loginShellPath(completion: @escaping ([String]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: shell)
            process.arguments = ["-ilc", "printf '__OPTR__%s__OPTR__' \"$PATH\""]
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            guard (try? process.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let parts = (String(data: data, encoding: .utf8) ?? "").components(separatedBy: "__OPTR__")
            guard parts.count >= 3, !parts[1].isEmpty else { return }
            let dirs = parts[1].split(separator: ":").map(String.init)
            DispatchQueue.main.async { completion(dirs) }
        }
    }
}
