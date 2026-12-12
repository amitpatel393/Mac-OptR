import AppKit

/// One line of the autofill drop list.
struct Suggestion: Equatable {
    let text: String   // what goes into the box
    let note: String   // grey label on the right: "folder", "recent", an alias's target…
}

/// The : commands, for autofill and :help.
let colonCommands: [Suggestion] = [
    Suggestion(text: ":desktop", note: "Show desktop"),
    Suggestion(text: ":settings", note: "OptR Settings"),
    Suggestion(text: ":aliases", note: "Edit aliases"),
    Suggestion(text: ":shots clipboard", note: "Screenshots to the clipboard"),
    Suggestion(text: ":shots file", note: "Screenshots to the Desktop"),
    Suggestion(text: ":dock merge on", note: "Minimize into app icon"),
    Suggestion(text: ":dock merge off", note: "Minimize beside the Trash"),
    Suggestion(text: ":dock recents on", note: "Show recent apps"),
    Suggestion(text: ":dock recents off", note: "Hide recent apps"),
    Suggestion(text: ":dock click on", note: "Click icon to minimize"),
    Suggestion(text: ":dock click off", note: "Dock clicks as normal"),
    Suggestion(text: ":dock hover on", note: "Show windows on hover"),
    Suggestion(text: ":dock hover off", note: "No list on hover"),
    Suggestion(text: ":d minimize", note: "Option+D minimizes windows"),
    Suggestion(text: ":d hide", note: "Option+D hides apps"),
    Suggestion(text: ":pos left", note: "Run opens bottom left"),
    Suggestion(text: ":pos center", note: "Run opens centred"),
    Suggestion(text: ":pos free", note: "Run opens where you left it"),
    Suggestion(text: ":login on", note: "Start OptR at login"),
    Suggestion(text: ":login off", note: "Don't start at login"),
    Suggestion(text: ":help", note: "List of commands"),
    Suggestion(text: ":config", note: "Open the settings file"),
    Suggestion(text: ":quit", note: "Quit OptR"),
]

/// Works out the drop list for what has been typed. Only entries that start
/// with the typed text: this completes, it doesn't search.
final class SuggestionProvider {
    static let maxItems = 6

    private let resolver: Resolver
    private let history: History
    private let fm = FileManager.default
    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    init(resolver: Resolver, history: History) {
        self.resolver = resolver
        self.history = history
    }

    func suggestions(for text: String) -> [Suggestion] {
        let mode = resolver.config.suggestions
        guard mode != .off, !text.isEmpty, !text.hasPrefix("\\\\"), !text.hasPrefix(">") else { return [] }
        if isPath(text) { return paths(for: text) }
        guard mode == .all else { return [] }
        if text.hasPrefix(":") { return matching(colonCommands, text) }
        return commands(for: text)
    }

    private func isPath(_ text: String) -> Bool {
        if text.hasPrefix("/") || text.hasPrefix("~") || text.hasPrefix("./") || text.hasPrefix("../") { return true }
        return text.contains("/") && !text.contains("://") && !text.contains(" ")
    }

    // MARK: - Paths

    private func paths(for text: String) -> [Suggestion] {
        let folderPart: String   // as typed, ending in "/"
        let partial: String
        if let slash = text.lastIndex(of: "/") {
            folderPart = String(text[...slash])
            partial = String(text[text.index(after: slash)...])
        } else {
            folderPart = text + "/"   // "~" alone
            partial = ""
        }

        let expanded = (folderPart as NSString).expandingTildeInPath
        let folder = expanded.hasPrefix("/") ? expanded : (home as NSString).appendingPathComponent(expanded)
        guard let entries = try? fm.contentsOfDirectory(atPath: folder) else { return [] }

        let wanted = partial.lowercased()
        let names = entries
            .filter { (partial.hasPrefix(".") || !$0.hasPrefix(".")) && $0.lowercased().hasPrefix(wanted) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        var result: [Suggestion] = []
        for name in names {
            var isDir: ObjCBool = false
            fm.fileExists(atPath: (folder as NSString).appendingPathComponent(name), isDirectory: &isDir)
            if name.hasSuffix(".app") {
                result.append(Suggestion(text: folderPart + name, note: "app"))
            } else if isDir.boolValue {
                result.append(Suggestion(text: folderPart + name + "/", note: "folder"))
            } else {
                result.append(Suggestion(text: folderPart + name, note: "file"))
            }
            if result.count == Self.maxItems { break }
        }
        return result
    }

    // MARK: - Commands

    private func commands(for text: String) -> [Suggestion] {
        let lower = text.lowercased()
        var result: [Suggestion] = []
        var seen = Set<String>()
        func add(_ candidate: String, _ note: String) {
            let key = candidate.lowercased()
            guard key.hasPrefix(lower), !seen.contains(key), result.count < Self.maxItems else { return }
            seen.insert(key)
            result.append(Suggestion(text: candidate, note: note))
        }

        for item in history.items.reversed() { add(item, "recent") }

        if lower.hasPrefix("control ") || lower.hasPrefix("settings ") {
            let head = lower.hasPrefix("control ") ? "control " : "settings "
            for page in Resolver.controlPages.keys.sorted() { add(head + page, "System Settings") }
        }

        for (alias, target) in resolver.config.aliases.sorted(by: { $0.key.lowercased() < $1.key.lowercased() }) {
            add(alias, target.contains(";") ? Resolver.listed(target.split(separator: ";").map {
                $0.trimmingCharacters(in: .whitespaces) }) : Self.shortTarget(target))
        }
        for command in ["mspaint", "lock", "sleep", "logoff", "shutdown /s", "shutdown /r"] {
            add(command, resolver.describe(resolver.resolve(command)) ?? "")
        }
        for app in resolver.appNames() { add(app, "app") }
        if text.count >= 2 {
            for program in resolver.executableNames() { add(program, "command") }
        }
        return result
    }

    private static func shortTarget(_ target: String) -> String {
        if target.hasPrefix("x-apple.systempreferences:") { return "System Settings" }
        return target
    }

    private func matching(_ list: [Suggestion], _ text: String) -> [Suggestion] {
        Array(list.filter { $0.text.lowercased().hasPrefix(text.lowercased()) }.prefix(Self.maxItems))
    }
}

// MARK: - The drop list window

/// A plain list under the Run box's text field: text only, no icons.
/// It is a separate borderless window so it can hang below the Run box.
final class DropList {
    static let rowHeight: CGFloat = 24
    private static let padding: CGFloat = 4

    var onPick: ((Int) -> Void)?
    private(set) var items: [Suggestion] = []
    private(set) var highlighted: Int?

    private lazy var window: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = listView
        return panel
    }()

    private lazy var listView: DropListView = {
        let view = DropListView()
        view.onClick = { [weak self] row in self?.onPick?(row) }
        return view
    }()

    var isVisible: Bool { window.isVisible && !items.isEmpty }

    #if DEBUG
    var debugWindow: NSWindow? { window.isVisible ? window : nil }
    #endif

    func show(_ items: [Suggestion], highlighted: Int?, under field: NSView) {
        self.items = items
        self.highlighted = highlighted
        guard !items.isEmpty, let parent = field.window,
              let screen = parent.screen ?? NSScreen.main else { hide(); return }

        let fieldRect = parent.convertToScreen(field.convert(field.bounds, to: nil))
        let rowsWanted = items.count
        let spaceBelow = fieldRect.minY - 2 - screen.frame.minY
        let rowsBelow = Int((spaceBelow - 2 * Self.padding) / Self.rowHeight)

        let rows: Int
        let y: CGFloat
        if rowsBelow >= min(rowsWanted, 3) {
            rows = min(rowsWanted, rowsBelow)
            y = fieldRect.minY - 2 - height(rows)
        } else {
            rows = rowsWanted
            y = fieldRect.maxY + 2
        }
        listView.items = Array(items.prefix(rows))
        listView.highlighted = highlighted.flatMap { $0 < rows ? $0 : nil }
        listView.needsDisplay = true

        window.setFrame(NSRect(x: fieldRect.minX, y: y, width: fieldRect.width, height: height(rows)), display: true)
        if window.parent !== parent {
            window.parent?.removeChildWindow(window)
            parent.addChildWindow(window, ordered: .above)
        }
        window.orderFront(nil)
    }

    func hide() {
        items = []
        highlighted = nil
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    private func height(_ rows: Int) -> CGFloat {
        CGFloat(rows) * Self.rowHeight + 2 * Self.padding
    }
}

private final class DropListView: NSView {
    var items: [Suggestion] = []
    var highlighted: Int?
    var onClick: ((Int) -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6)
        NSColor.textBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.stroke()

        let font = NSFont.systemFont(ofSize: 13)
        let noteFont = NSFont.systemFont(ofSize: 11)
        for (index, item) in items.enumerated() {
            let row = NSRect(x: 4, y: 4 + CGFloat(index) * DropList.rowHeight,
                             width: bounds.width - 8, height: DropList.rowHeight)
            let selected = index == highlighted
            if selected {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: row, xRadius: 4, yRadius: 4).fill()
            }
            let textColor: NSColor = selected ? .alternateSelectedControlTextColor : .labelColor
            let noteColor: NSColor = selected ? .alternateSelectedControlTextColor.withAlphaComponent(0.8) : .secondaryLabelColor

            let note = NSAttributedString(string: item.note, attributes: [.font: noteFont, .foregroundColor: noteColor])
            let noteWidth = min(note.size().width, row.width * 0.4)
            let noteRect = NSRect(x: row.maxX - 8 - noteWidth, y: row.midY - note.size().height / 2,
                                  width: noteWidth, height: note.size().height)
            note.draw(with: noteRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])

            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            let text = NSAttributedString(string: item.text, attributes: [
                .font: font, .foregroundColor: textColor, .paragraphStyle: style,
            ])
            let textHeight = text.size().height
            text.draw(in: NSRect(x: row.minX + 8, y: row.midY - textHeight / 2,
                                 width: noteRect.minX - row.minX - 20, height: textHeight))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = Int((point.y - 4) / DropList.rowHeight)
        if index >= 0, index < items.count { onClick?(index) }
    }
}
