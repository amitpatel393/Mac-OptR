import AppKit

/// A plain two-column editor for aliases, opened from the Run dialog's ⋯ menu.
/// Changes are written to config.json on Save.
final class AliasEditorController: NSObject, NSWindowDelegate, NSTableViewDataSource,
                                   NSTableViewDelegate, NSTextFieldDelegate {
    private struct Row {
        var alias: String
        var target: String
    }

    private var rows: [Row] = []
    private var window: EditingWindow?
    private let table = NSTableView()
    private let addRemove = NSSegmentedControl()

    private enum Column: Int { case alias = 0, target = 1 }

    // MARK: - Show

    func show() {
        guard let config = Config.loadIfValid() else {
            let alert = NSAlert()
            alert.messageText = "The settings file has an error"
            alert.informativeText = "Fix config.json (opened for you) before editing aliases here, so your settings aren't overwritten."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSWorkspace.shared.open(Config.fileURL)
            return
        }
        rows = config.aliases
            .map { Row(alias: $0.key, target: $0.value) }
            .sorted { $0.alias.localizedCaseInsensitiveCompare($1.alias) == .orderedAscending }

        let window = self.window ?? makeWindow()
        self.window = window
        table.reloadData()
        updateButtons()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(table)
    }

    // MARK: - Construction

    private func makeWindow() -> EditingWindow {
        let window = EditingWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                                   styleMask: [.titled, .closable, .resizable],
                                   backing: .buffered, defer: false)
        window.title = "Aliases"
        window.minSize = NSSize(width: 380, height: 240)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.onCancel = { [weak self] in self?.window?.close() }

        let content = NSView()
        window.contentView = content

        let info = NSTextField(wrappingLabelWithString:
            "Type an alias in Run to open what it points to: an app name, a folder, a web address or a command. To open several at once, separate them with “;”, e.g. Microsoft Outlook; Microsoft Teams.")
        info.font = .systemFont(ofSize: 11)
        info.textColor = .secondaryLabelColor

        for (column, title, width) in [(Column.alias, "Alias", 130.0), (.target, "Opens", 290.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("\(column.rawValue)"))
            col.title = title
            col.width = width
            col.minWidth = 60
            table.addTableColumn(col)
        }
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.style = .fullWidth
        table.rowHeight = 22

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        addRemove.segmentCount = 2
        addRemove.setImage(NSImage(systemSymbolName: "plus", accessibilityDescription: "Add"), forSegment: 0)
        addRemove.setImage(NSImage(systemSymbolName: "minus", accessibilityDescription: "Remove"), forSegment: 1)
        addRemove.trackingMode = .momentary
        addRemove.segmentStyle = .smallSquare
        addRemove.target = self
        addRemove.action = #selector(addOrRemove)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Save", target: self, action: #selector(save))
        save.keyEquivalent = "s"
        save.keyEquivalentModifierMask = .command
        save.bezelColor = .controlAccentColor

        for view in [info, scroll, addRemove, cancel, save] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            info.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            info.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            info.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            scroll.topAnchor.constraint(equalTo: info.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            addRemove.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -1),
            addRemove.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),

            save.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            save.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            save.topAnchor.constraint(equalTo: addRemove.bottomAnchor, constant: 12),
            save.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            cancel.trailingAnchor.constraint(equalTo: save.leadingAnchor, constant: -8),
            cancel.centerYAnchor.constraint(equalTo: save.centerYAnchor),
            cancel.widthAnchor.constraint(equalTo: save.widthAnchor),
        ])
        return window
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = tableColumn?.identifier, let column = Column(rawValue: Int(id.rawValue) ?? -1) else { return nil }
        let field = (tableView.makeView(withIdentifier: id, owner: self) as? NSTextField) ?? {
            let f = NSTextField()
            f.identifier = id
            f.isBordered = false
            f.drawsBackground = false
            f.isEditable = true
            f.lineBreakMode = .byTruncatingTail
            f.cell?.usesSingleLineMode = true
            f.delegate = self
            return f
        }()
        field.stringValue = column == .alias ? rows[row].alias : rows[row].target
        field.placeholderString = column == .alias ? "alias" : "app, folder, URL or command"
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let row = table.row(for: field)
        guard row >= 0, row < rows.count,
              let column = Column(rawValue: Int(field.identifier?.rawValue ?? "") ?? -1) else { return }
        let value = field.stringValue.trimmingCharacters(in: .whitespaces)
        switch column {
        case .alias: rows[row].alias = value
        case .target: rows[row].target = value
        }
    }

    // MARK: - Actions

    @objc private func addOrRemove() {
        if addRemove.selectedSegment == 0 {
            window?.makeFirstResponder(table)   // commit any edit in progress
            rows.append(Row(alias: "", target: ""))
            table.reloadData()
            let row = rows.count - 1
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(row)
            table.editColumn(Column.alias.rawValue, row: row, with: nil, select: true)
        } else {
            window?.makeFirstResponder(table)
            for index in table.selectedRowIndexes.reversed() where index < rows.count {
                rows.remove(at: index)
            }
            table.reloadData()
        }
        updateButtons()
    }

    private func updateButtons() {
        addRemove.setEnabled(!table.selectedRowIndexes.isEmpty, forSegment: 1)
    }

    @objc private func cancel() {
        window?.close()
    }

    @objc private func save() {
        guard let window else { return }
        window.makeFirstResponder(nil)   // commit the cell being edited

        var aliases: [String: String] = [:]
        var seen: [String: String] = [:]   // lowercased -> as typed
        for row in rows {
            if row.alias.isEmpty && row.target.isEmpty { continue }
            if row.alias.isEmpty { return complain("Every alias needs a name.", "“\(row.target)” has no alias.") }
            if row.target.isEmpty { return complain("“\(row.alias)” doesn't open anything.", "Fill in what it should open, or remove it.") }
            if row.alias.contains(where: \.isWhitespace) {
                return complain("“\(row.alias)” contains a space.", "Aliases are a single word, because only the first word you type is matched.")
            }
            if let other = seen[row.alias.lowercased()] {
                return complain("“\(row.alias)” is listed twice.", "Aliases ignore case, so “\(other)” and “\(row.alias)” are the same. Remove one.")
            }
            seen[row.alias.lowercased()] = row.alias
            aliases[row.alias] = row.target
        }

        // Re-read the file so other settings edited by hand meanwhile are kept.
        guard var config = Config.loadIfValid() ?? (FileManager.default.fileExists(atPath: Config.fileURL.path) ? nil : Config()) else {
            return complain("The settings file has an error.", "Fix config.json before saving, so your settings aren't overwritten.")
        }
        config.aliases = aliases
        do {
            try config.save()
        } catch {
            return complain("Couldn't save the aliases.", error.localizedDescription)
        }
        window.close()
    }

    private func complain(_ message: String, _ detail: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.beginSheetModal(for: window)
    }
}

/// A window that supports the standard editing shortcuts even though this
/// app has no visible menu bar, and closes on Escape.
final class EditingWindow: NSWindow {
    var onCancel: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performEditingShortcut(event, from: self) || super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Cut, copy, paste, select all, undo and redo for windows of a menu-less app.
func performEditingShortcut(_ event: NSEvent, from sender: Any) -> Bool {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
    var action: Selector?
    if flags == .command {
        switch key {
        case "x": action = #selector(NSText.cut(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        case "z": action = Selector(("undo:"))
        default: break
        }
    } else if flags == [.command, .shift], key == "z" {
        action = Selector(("redo:"))
    }
    guard let action else { return false }
    return NSApp.sendAction(action, to: nil, from: sender)
}
