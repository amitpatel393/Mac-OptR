import AppKit
import ServiceManagement

/// The Run dialog window. Non-activating, so the app you were in stays
/// frontmost and gets focus back when the dialog closes.
final class RunPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // There is no menu bar to provide the standard editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performEditingShortcut(event, from: self) || super.performKeyEquivalent(with: event)
    }
}

final class RunPanelController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    /// Executes a command. Returns nil on success, or a message to show.
    var onSubmit: ((String) -> String?)?
    /// Items for the ⋯ menu.
    var onEditAliases: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onToggleLoginItem: (() -> Void)?

    private static let defaultHint = "Enter to run"

    private let history: History
    private var panel: RunPanel?
    private let field = NSTextField()
    private let hint = NSTextField(labelWithString: RunPanelController.defaultHint)

    private var historyIndex = 0   // == history.items.count means "the draft"
    private var draft = ""

    init(history: History) {
        self.history = history
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    // MARK: - Show / hide

    func show(config: Config) {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let size = NSSize(width: max(config.width, 240), height: max(config.height, 96))
        panel.setContentSize(size)

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: (area.midX - size.width / 2).rounded(),
                                         y: (area.midY + area.height * 0.12).rounded()))
        }

        if config.clearOnOpen { field.stringValue = "" }
        historyIndex = history.items.count
        draft = field.stringValue
        resetHint()

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isAutomaticTextCompletionEnabled = false
            editor.selectAll(nil)
        }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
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

        let background = NSVisualEffectView()
        background.material = .windowBackground
        background.state = .active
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
        more.toolTip = "Aliases and settings"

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
        let menu = NSMenu()
        menu.addItem(withTitle: "Edit Aliases…", action: #selector(editAliases), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open Settings File", action: #selector(openSettings), keyEquivalent: "").target = self
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit OptR", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func editAliases() {
        hide()
        onEditAliases?()
    }

    @objc private func toggleLoginItem() {
        onToggleLoginItem?()
    }

    @objc private func openSettings() {
        hide()
        onOpenSettings?()
    }

    // MARK: - Input

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            submit()
        case #selector(NSResponder.cancelOperation(_:)):
            hide()
        case #selector(NSResponder.moveUp(_:)):
            stepHistory(-1)
        case #selector(NSResponder.moveDown(_:)):
            stepHistory(1)
        default:
            return false
        }
        return true
    }

    func controlTextDidChange(_ notification: Notification) {
        resetHint()
    }

    private func submit() {
        let command = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        if let message = onSubmit?(command) {
            hint.stringValue = message
            hint.textColor = .systemRed
            field.currentEditor()?.selectAll(nil)
        } else {
            hide()
        }
    }

    private func stepHistory(_ delta: Int) {
        let items = history.items
        let target = historyIndex + delta
        guard target >= 0, target <= items.count else { return }
        if historyIndex == items.count { draft = field.stringValue }
        historyIndex = target
        let text = target == items.count ? draft : items[target]
        field.stringValue = text
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        resetHint()
    }

    private func resetHint() {
        hint.stringValue = RunPanelController.defaultHint
        hint.textColor = .secondaryLabelColor
    }
}
