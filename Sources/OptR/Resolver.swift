import Foundation

/// What a typed command turns into.
enum Resolution {
    case app(URL)            // launch an application
    case open(URL)           // open a file, folder or URL with its default handler
    case terminal(String)    // run in a terminal window (output / interaction)
    case builtin(String)     // :quit, :config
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

    func resolve(_ raw: String) -> Resolution {
        var input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return .notFound }

        // "> command" always runs in a terminal.
        if input.hasPrefix(">") {
            let command = input.dropFirst().trimmingCharacters(in: .whitespaces)
            return command.isEmpty ? .notFound : .terminal(command)
        }
        if input == ":quit" || input == ":config" { return .builtin(input) }

        // Aliases replace the first word (calc -> Calculator).
        var (head, rest) = Resolver.split(input)
        if let target = config.aliases.first(where: { $0.key.lowercased() == head.lowercased() })?.value {
            input = rest.isEmpty ? target : target + " " + rest
            (head, rest) = Resolver.split(input)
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

    // MARK: - Lookup

    func findApp(_ name: String) -> URL? {
        var wanted = name.lowercased()
        if wanted.hasSuffix(".app") { wanted.removeLast(4) }
        guard !wanted.isEmpty, !wanted.contains("/") else { return nil }

        let roots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/Applications/Utilities",
            home.appendingPathComponent("Applications").path,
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

    private func findExecutable(_ name: String) -> String? {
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
    private func existing(_ path: String) -> URL? {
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
