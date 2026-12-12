import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// How Enter was pressed.
enum RunMode {
    case normal   // Enter
    case reveal   // ⌘Enter: show in Finder
    case admin    // Ctrl+Shift+Enter: run as administrator
}

/// What happened after running a command.
enum Outcome {
    case done                 // close the box
    case info(String)         // show a confirmation, then close
    case error(String)        // keep the box open and say why
    case confirm(String)      // ask; Enter again runs it
}

/// The Run dialog window. Non-activating, so the app you were in stays
/// frontmost and gets focus back when the dialog closes.
final class RunPanel: NSPanel {
    var onModifiedReturn: ((RunMode) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // There is no menu bar to provide the standard editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performEditingShortcut(event, from: self) || super.performKeyEquivalent(with: event)
    }

    // ⌘Enter and Ctrl+Shift+Enter are caught before the text field sees them.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) {
            let flags = event.modifierFlags.intersection([.command, .control, .shift, .option])
            if flags == .command { onModifiedReturn?(.reveal); return }
            if flags == [.control, .shift] { onModifiedReturn?(.admin); return }
        }
        super.sendEvent(event)
    }
}

/// The Run box's text editor: dropping a file onto it types the file's path.
final class RunFieldEditor: NSTextView {
    var onDropPath: ((String) -> Void)?

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.fileURL, .string] }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let path = RunFieldEditor.droppedPath(sender) {
            onDropPath?(path)
            return true
        }
        return super.performDragOperation(sender)
    }

    static func droppedPath(_ info: NSDraggingInfo) -> String? {
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                            options: [.urlReadingFileURLsOnly: true]) as? [URL],
              let url = urls.first else { return nil }
        var path = (url.path as NSString).abbreviatingWithTildeInPath
        if path.contains(" ") { path = "\"" + path + "\"" }
        return path
    }
}

/// The Run box's background, which also accepts dropped files.
private final class DropBackground: NSVisualEffectView {
    var onDropPath: ((String) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let path = RunFieldEditor.droppedPath(sender) else { return false }
        onDropPath?(path)
        return true
    }
}

final class RunPanelController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    /// Runs a command. `confirmed` is true when Enter was pressed again after a question.
    var onSubmit: ((String, RunMode, Bool) -> Outcome)?
    /// Where the command would go, for the hint line.
    var onDescribe: ((String) -> String?)?
    var suggestionsFor: ((String) -> [Suggestion])?
    var onMoved: ((NSPoint) -> Void)?
    /// Items for the ⋯ menu.
    var onOpenSettings: (() -> Void)?
    var onEditAliases: (() -> Void)?
    var onToggleLoginItem: (() -> Void)?

    private static let defaultHint = "Enter to run"

    private let history: History
    private var config = Config()
    private var panel: RunPanel?
    private let field = NSTextField()
    private let hint = NSTextField(labelWithString: RunPanelController.defaultHint)
    private let dropList = DropList()
    private lazy var fieldEditor: RunFieldEditor = {
        let editor = RunFieldEditor()
        editor.isFieldEditor = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.onDropPath = { [weak self] in self?.insertPath($0) }
        return editor
    }()

    private var historyIndex = 0   // == history.items.count means "the draft"
    private var draft = ""
    private var typed = ""         // what was typed, without the filled-in part
    private var pendingConfirm: String?
    private var positioning = false
    private var closeTimer: Timer?

    init(history: History) {
        self.history = history
        super.init()
        dropList.onPick = { [weak self] in self?.accept($0) }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    // MARK: - Show / hide

    func show(config: Config) {
        self.config = config
        let panel = self.panel ?? makePanel()
        self.panel = panel
        closeTimer?.invalidate()

        let size = NSSize(width: max(config.width, 240), height: max(config.height, 96))
        positioning = true
        panel.setContentSize(size)
        panel.setFrameOrigin(origin(for: panel.frame.size))
        positioning = false

        let last = history.items.last ?? ""
        field.stringValue = config.openWith == .last ? last : ""
        typed = field.stringValue
        historyIndex = history.items.count
        draft = ""
        pendingConfirm = nil
        dropList.hide()
        updateHint()

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func hide() {
        closeTimer?.invalidate()
        dropList.hide()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    func windowDidMove(_ notification: Notification) {
        guard !positioning, let panel, panel.isVisible else { return }
        onMoved?(panel.frame.origin)
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        (client as? NSTextField) === field ? fieldEditor : nil
    }

    private func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return .zero }
        let bottomLeft = NSPoint(x: area.minX + 16, y: area.minY + 12)

        switch config.position {
        case .bottomLeft:
            return bottomLeft
        case .center:
            return NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.midY + area.height * 0.12).rounded())
        case .free:
            if let saved = config.freeOrigin, saved.count == 2 {
                let point = NSPoint(x: saved[0], y: saved[1])
                let frame = NSRect(origin: point, size: size)
                if NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) { return point }
            }
            return bottomLeft
        }
    }

    // MARK: - Construction

    private func makePanel() -> RunPanel {
        let panel = RunPanel(contentRect: NSRect(x: 0, y: 0, width: 450, height: 124),
                             styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onModifiedReturn = { [weak self] in self?.submit(mode: $0) }

        let background = DropBackground()
        background.material = .windowBackground
        background.state = .active
        background.onDropPath = { [weak self] in self?.insertPath($0) }
        panel.contentView = background

        let title = NSTextField(labelWithString: "Run")
        title.font = .systemFont(ofSize: 13, weight: .semibold)

        field.font = .systemFont(ofSize: 15)
        field.bezelStyle = .roundedBezel
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = self

        let more = NSButton(image: NSImage(systemSymbolName: "ellipsis.circle",
                                           accessibilityDescription: "More")!,
                            target: self, action: #selector(showMoreMenu(_:)))
        more.isBordered = false
        more.refusesFirstResponder = true
        more.contentTintColor = .secondaryLabelColor
        more.toolTip = "Settings and aliases"

        hint.font = .systemFont(ofSize: 11)
        hint.alignment = .center
        hint.lineBreakMode = .byTruncatingMiddle

        for view in [title, more, field, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: background.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),

            more.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
            more.centerYAnchor.constraint(equalTo: title.centerYAnchor),

            field.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            field.centerYAnchor.constraint(equalTo: background.centerYAnchor, constant: 2),

            hint.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 18),
            hint.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -18),
            hint.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
        ])
        return panel
    }

    // MARK: - ⋯ menu

    @objc private func showMoreMenu(_ sender: NSButton) {
        dropList.hide()
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Edit Aliases…", action: #selector(editAliases), keyEquivalent: "").target = self
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit OptR", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func openSettings() {
        hide()
        onOpenSettings?()
    }

    @objc private func editAliases() {
        hide()
        onEditAliases?()
    }

    @objc private func toggleLoginItem() {
        onToggleLoginItem?()
    }

    // MARK: - Keys

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            submit(mode: .normal)
        case #selector(NSResponder.cancelOperation(_:)):
            if dropList.isVisible { dropList.hide() } else { hide() }
        case #selector(NSResponder.insertTab(_:)):
            if dropList.isVisible { accept(dropList.highlighted ?? 0) }
        case #selector(NSResponder.insertBacktab(_:)):
            break
        case #selector(NSResponder.moveUp(_:)):
            if dropList.isVisible { moveHighlight(-1) } else { stepHistory(-1) }
        case #selector(NSResponder.moveDown(_:)):
            if dropList.isVisible { moveHighlight(1) } else { stepHistory(1) }
        default:
            return false
        }
        return true
    }

    func controlTextDidChange(_ notification: Notification) {
        closeTimer?.invalidate()
        pendingConfirm = nil
        let text = field.stringValue
        let grew = text.count > typed.count && text.lowercased().hasPrefix(typed.lowercased())
        typed = text
        historyIndex = history.items.count
        refreshSuggestions(fillIn: grew && caretAtEnd)
        updateHint()
    }

    private var caretAtEnd: Bool {
        guard let range = field.currentEditor()?.selectedRange else { return false }
        return range.length == 0 && range.location == (field.stringValue as NSString).length
    }

    // MARK: - Autofill

    private func refreshSuggestions(fillIn: Bool) {
        let items = suggestionsFor?(typed) ?? []
        guard !items.isEmpty else { dropList.hide(); return }

        var highlighted: Int?
        if fillIn, let first = items.first,
           first.text.lowercased().hasPrefix(typed.lowercased()), first.text.count > typed.count {
            let typedLength = (typed as NSString).length
            let rest = (first.text as NSString).substring(from: typedLength)
            setText(typed + rest, select: NSRange(location: typedLength, length: (rest as NSString).length))
            highlighted = 0
        }
        dropList.show(items, highlighted: highlighted, under: field)
    }

    /// Tab, or a click on a line: take it, and list what's inside if it's a folder.
    private func accept(_ index: Int) {
        guard index >= 0, index < dropList.items.count else { return }
        let text = dropList.items[index].text
        setText(text, select: nil)
        typed = text
        refreshSuggestions(fillIn: false)
        updateHint()
    }

    private func moveHighlight(_ delta: Int) {
        let count = dropList.items.count
        guard count > 0 else { return }
        let next = max(0, min(count - 1, (dropList.highlighted ?? -1) + delta))
        let items = dropList.items
        setText(items[next].text, select: nil)
        dropList.show(items, highlighted: next, under: field)
        updateHint()
    }

    private func setText(_ text: String, select range: NSRange?) {
        field.stringValue = text
        let length = (text as NSString).length
        field.currentEditor()?.selectedRange = range ?? NSRange(location: length, length: 0)
    }

    private func insertPath(_ path: String) {
        panel?.makeFirstResponder(field)
        guard let editor = field.currentEditor() as? NSTextView else { return }
        let range = editor.selectedRange()
        let before = (editor.string as NSString).substring(to: range.location)
        let spacer = before.isEmpty || before.hasSuffix(" ") ? "" : " "
        editor.insertText(spacer + path, replacementRange: range)
    }

    // MARK: - Running

    private func submit(mode: RunMode) {
        let command = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        dropList.hide()
        let confirmed = pendingConfirm == command
        pendingConfirm = nil

        switch onSubmit?(command, mode, confirmed) ?? .done {
        case .done:
            hide()
        case .info(let message):
            showHint("✓ " + message, color: .systemGreen)
            closeTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in self?.hide() }
        case .error(let message):
            showHint(message, color: .systemRed)
            field.currentEditor()?.selectAll(nil)
        case .confirm(let question):
            pendingConfirm = command
            showHint(question, color: .systemRed)
        }
    }

    private func stepHistory(_ delta: Int) {
        let items = history.items
        let target = historyIndex + delta
        guard target >= 0, target <= items.count else { return }
        if historyIndex == items.count { draft = field.stringValue }
        historyIndex = target
        let text = target == items.count ? draft : items[target]
        setText(text, select: nil)
        typed = text
        updateHint()
    }

    #if DEBUG
    /// Types text as a user would, for --snapshot.
    func debugType(_ text: String) {
        (field.currentEditor() as? NSTextView)?.insertText(text, replacementRange: field.currentEditor()!.selectedRange)
    }
    var debugWindows: [NSWindow] { [panel, dropList.debugWindow].compactMap { $0 } }
    #endif

    // MARK: - Hint line

    private func updateHint() {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        if config.showDestination, !text.isEmpty, let where_ = onDescribe?(text) {
            showHint(where_, color: .secondaryLabelColor)
        } else {
            showHint(RunPanelController.defaultHint, color: .secondaryLabelColor)
        }
    }

    private func showHint(_ text: String, color: NSColor) {
        hint.stringValue = text
        hint.textColor = color
    }
}
