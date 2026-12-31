// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Quartz
import UniformTypeIdentifiers

// MARK: - Quick Look Aware Table View

class QuickLookAwareTableView: NSTableView {
    weak var keyboardSearchHandler: KeyboardSearchHandler?
    var onArrowKeyWhenNoSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let keyCode = event.keyCode
        let isArrowKey = keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126

        // If Quick Look panel is visible, forward arrow keys to the panel
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            if isArrowKey {
                // Send event to app level so QLPreviewPanel can handle it
                NSApp.sendEvent(event)
                return
            }
        }

        // Handle arrow keys - check if nothing is selected
        if isArrowKey {
            let hasSelection = !selectedRowIndexes.isEmpty
            if !hasSelection {
                // Nothing selected - call callback to select first item
                onArrowKeyWhenNoSelection?()
                return
            }
        }

        // Handle keyboard search
        if let characters = event.characters, !characters.isEmpty {
            let char = characters.first!
            // Only handle printable characters (letters, numbers, and space)
            if char.isLetter || char.isNumber || char == " " {
                _ = keyboardSearchHandler?.handleKey(characters: characters)
                return
            }
        }

        super.keyDown(with: event)
    }
}

// MARK: - File List View Controller

class FileListViewController: NSViewController {

    // MARK: - Properties

    let directoryState: DirectoryState
    private let settings = SettingsManager.shared
    private var trackingArea: NSTrackingArea?

    // Pending selection and edit after reload
    var pendingSelectAndEditURL: URL?

    // Keyboard search
    private lazy var keyboardSearchHandler = KeyboardSearchHandler()

    var selectedItems: [FileItem] {
        let selectedRows = tableView.selectedRowIndexes
        return selectedRows.compactMap { $0 < directoryState.filteredItems.count ? directoryState.filteredItems[$0] : nil }
    }

    // Drop tracking
    private var targetedRow: Int = -1
    
    // MARK: - UI Elements
    
    private lazy var scrollView: NSScrollView = {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        return scrollView
    }()
    
    private lazy var tableView: QuickLookAwareTableView = {
        let tableView = QuickLookAwareTableView()
        tableView.style = .plain
        tableView.rowSizeStyle = .custom
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        return tableView
    }()
    
    private lazy var emptyStateView: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        
        let imageView = NSImageView()
        imageView.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        imageView.contentTintColor = NSColor.secondaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        
        let label = NSTextField(labelWithString: "No items")
        label.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        label.textColor = NSColor.secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        
        view.addSubview(imageView)
        view.addSubview(label)
        
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 48),
            imageView.heightAnchor.constraint(equalToConstant: 48),
            
            label.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 8),
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])
        
        return view
    }()
    
    private let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    private let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
    private let modifiedColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("modified"))
    private let kindColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("kind"))
    
    // MARK: - Initialization
    
    init(directoryState: DirectoryState) {
        self.directoryState = directoryState
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Lifecycle

    override func loadView() {
        let dropTargetView = DropTargetView()
        dropTargetView.delegate = self
        dropTargetView.wantsLayer = true
        dropTargetView.showHighlight = false
        dropTargetView.onKeyDown = { [weak self] event in
            self?.handleKeyDown(event)
        }
        dropTargetView.onMouseDown = { [weak self] in
            // Notify that this pane should become active
            if let dirState = self?.directoryState {
                NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)
            }
        }
        view = dropTargetView

        setupSubviews()
        setupConstraints()
        setupTrackingArea()
        loadInitialData()
        setupKeyboardSearch()

        // Observe clipboard changes for cut appearance
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardDidChange),
            name: FileClipboard.didChange,
            object: nil
        )
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        updateTrackingArea()
    }
    
    // MARK: - Setup
    
    private func setupSubviews() {
        // Hide table header - we use breadcrumb navigation instead
        tableView.headerView = nil
        
        // Name column
        nameColumn.title = "Name"
        nameColumn.width = 300
        nameColumn.minWidth = 150
        tableView.addTableColumn(nameColumn)

        // Size column
        sizeColumn.title = "Size"
        sizeColumn.width = 100
        sizeColumn.minWidth = 80
        sizeColumn.maxWidth = 150
        tableView.addTableColumn(sizeColumn)

        // Modified column
        modifiedColumn.title = "Modified"
        modifiedColumn.width = 180
        modifiedColumn.minWidth = 120
        tableView.addTableColumn(modifiedColumn)

        // Kind column
        kindColumn.title = "Kind"
        kindColumn.width = 150
        kindColumn.minWidth = 100
        tableView.addTableColumn(kindColumn)

        // Set data source and delegate
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(handleDoubleClick)
        
        // Enable dragging to other apps (Dock trash, Desktop, Finder)
        tableView.setDraggingSourceOperationMask([.copy, .move, .delete], forLocal: false)

        // Setup context menu
        tableView.menu = buildContextMenu()

        // Add to scroll view
        scrollView.documentView = tableView
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        // Register for drag and drop on the view
        view.registerForDraggedTypes([.fileURL])
        
        // Add empty state view
        view.addSubview(emptyStateView)
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            emptyStateView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }
    
    private func loadInitialData() {
        directoryState.load(url: directoryState.currentURL) { [weak self] result in
            DispatchQueue.main.async {
                self?.tableView.reloadData()
            }
        }
    }
    
    // MARK: - Public Methods

    func reloadData() {
        tableView.reloadData()
        updateEmptyState()

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            if let index = directoryState.filteredItems.firstIndex(where: { $0.url == url }) {
                pendingSelectAndEditURL = nil
                // Don't resume watcher yet - wait for rename to complete
                tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                tableView.scrollRowToVisible(index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.tableView.editColumn(0, row: index, with: nil, select: true)
                }
            } else {
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        }
    }
    
    private func updateEmptyState() {
        let isEmpty = directoryState.filteredItems.isEmpty
        emptyStateView.isHidden = !isEmpty
        scrollView.isHidden = isEmpty
    }

    func makeTableViewFirstResponder() {
        view.window?.makeFirstResponder(tableView)
    }

    func startRenamingSelected() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < directoryState.filteredItems.count else { return }
        
        // Start editing the name column
        tableView.editColumn(0, row: selectedRow, with: nil, select: true)
    }
    
    func clearSelection() {
        tableView.deselectAll(nil)
    }

    func selectAll() {
        tableView.selectAll(nil)
    }

    func selectItemAtIndex(_ index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)

        // If Quick Look panel is visible, scroll to center the row
        // This helps ensure the selection is visible even if the panel covers part of the view
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            scrollToRowCentered(index)
        } else {
            tableView.scrollRowToVisible(index)
        }
    }

    /// Scroll to make the specified row centered in the visible area
    private func scrollToRowCentered(_ row: Int) {
        guard let scrollView = tableView.enclosingScrollView else {
            tableView.scrollRowToVisible(row)
            return
        }

        let rowHeight = tableView.rowHeight
        let visibleHeight = scrollView.contentView.bounds.height
        let rowY = CGFloat(row) * rowHeight

        // Calculate the offset to center the row
        let centeredY = rowY - (visibleHeight - rowHeight) / 2

        // Clamp to valid range
        let maxScroll = max(0, tableView.bounds.height - visibleHeight)
        let clampedY = max(0, min(centeredY, maxScroll))

        scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: clampedY))
        tableView.needsDisplay = true
    }

    /// Immediately update tag indicator for items at given URLs
    func updateTagIndicators(for urls: [URL], tagName: String?) {
        let color = tagName.flatMap { name in
            TagManager.labelColors.first(where: { $0.name == name })?.color
        }

        // Find rows for the given URLs and update their tag indicators
        for row in 0..<tableView.numberOfRows {
            guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else { continue }
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            guard urls.contains(item.url) else { continue }

            let tagIndicator = objc_getAssociatedObject(cell, "tagIndicator") as? NSView
            if let color = color {
                tagIndicator?.isHidden = false
                tagIndicator?.layer?.backgroundColor = color.cgColor
            } else {
                tagIndicator?.isHidden = true
            }
        }
    }

    func startRenamingFile(at url: URL) {
        // Find the index for this URL
        for (index, item) in directoryState.filteredItems.enumerated() {
            if item.url == url {
                tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                tableView.scrollRowToVisible(index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.tableView.editColumn(0, row: index, with: nil, select: true)
                }
                return
            }
        }
    }
    
    private func setupTrackingArea() {
        let options: NSTrackingArea.Options = [
            .mouseMoved,
            .activeInKeyWindow,
            .inVisibleRect
        ]

        trackingArea = NSTrackingArea(
            rect: NSRect.zero,
            options: options,
            owner: tableView,
            userInfo: nil
        )
    }

    private func setupKeyboardSearch() {
        tableView.keyboardSearchHandler = keyboardSearchHandler

        keyboardSearchHandler.itemsProvider = { [weak self] in
            self?.directoryState.filteredItems ?? []
        }
        keyboardSearchHandler.selectHandler = { [weak self] index in
            self?.selectAndScrollToRow(index)
        }

        // Handle arrow key when nothing is selected - select first item
        tableView.onArrowKeyWhenNoSelection = { [weak self] in
            guard let self = self else { return }
            let items = self.directoryState.filteredItems
            guard !items.isEmpty else { return }
            self.selectAndScrollToRow(0)
        }
    }

    private func selectAndScrollToRow(_ row: Int) {
        guard row >= 0 && row < directoryState.filteredItems.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    private func updateTrackingArea() {
        if let area = trackingArea {
            tableView.removeTrackingArea(area)
        }

        if settings.selectionBehavior == .hoverSelect {
            if let area = trackingArea {
                tableView.addTrackingArea(area)
            }
        }
    }
    
    // MARK: - Clipboard
    
    @objc private func clipboardDidChange() {
        // Update cut appearance for visible rows
        tableView.reloadData()
    }

    // MARK: - Context Menu
    
    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        // Open
        menu.addItem(
            NSMenuItem(
                title: "Open",
                action: #selector(openSelectedItems),
                keyEquivalent: ""
            )
        )

        // Open With submenu
        let openWithItem = NSMenuItem(
            title: "Open With",
            action: nil,
            keyEquivalent: ""
        )
        openWithItem.submenu = NSMenu()
        openWithItem.submenu?.autoenablesItems = false
        menu.addItem(openWithItem)

        // Open in New Tab
        menu.addItem(
            NSMenuItem(
                title: "Open in New Tab",
                action: #selector(openInNewTab),
                keyEquivalent: ""
            )
        )

        // Quick Look
        menu.addItem(
            NSMenuItem(
                title: "Quick Look",
                action: #selector(quickLookSelectedItem),
                keyEquivalent: ""
            )
        )

        // Open Enclosing Folder
        menu.addItem(
            NSMenuItem(
                title: "Open Enclosing Folder",
                action: #selector(openEnclosingFolder),
                keyEquivalent: ""
            )
        )

        menu.addItem(NSMenuItem.separator())

        // Get Info
        menu.addItem(
            NSMenuItem(
                title: "Get Info",
                action: #selector(getInfoForSelectedItem),
                keyEquivalent: ""
            )
        )

        // Rename
        menu.addItem(
            NSMenuItem(
                title: "Rename…",
                action: #selector(renameSelectedItem),
                keyEquivalent: ""
            )
        )

        // Compress
        menu.addItem(
            NSMenuItem(
                title: "Compress",
                action: #selector(compressSelectedItems),
                keyEquivalent: ""
            )
        )

        // Extract ZIP
        menu.addItem(
            NSMenuItem(
                title: "Extract ZIP",
                action: #selector(extractZip),
                keyEquivalent: ""
            )
        )

        // Duplicate
        menu.addItem(
            NSMenuItem(
                title: "Duplicate",
                action: #selector(duplicateSelectedItems),
                keyEquivalent: ""
            )
        )

        menu.addItem(NSMenuItem.separator())

        // Cut
        menu.addItem(
            NSMenuItem(
                title: "Cut",
                action: #selector(cutSelectedItems),
                keyEquivalent: ""
            )
        )

        // Copy
        menu.addItem(
            NSMenuItem(
                title: "Copy",
                action: #selector(copySelectedItems),
                keyEquivalent: ""
            )
        )

        // Copy Path
        menu.addItem(
            NSMenuItem(
                title: "Copy Path",
                action: #selector(copyPath),
                keyEquivalent: ""
            )
        )

        // Tags submenu
        let tagsItem = NSMenuItem(
            title: "Tags",
            action: nil,
            keyEquivalent: ""
        )
        tagsItem.submenu = NSMenu()
        tagsItem.submenu?.autoenablesItems = false
        for (name, _) in SidebarTags.values {
            let tagMenuItem = NSMenuItem(
                title: name,
                action: #selector(tagSelectedItems(_:)),
                keyEquivalent: ""
            )
            tagMenuItem.target = self
            tagsItem.submenu?.addItem(tagMenuItem)
        }
        menu.addItem(tagsItem)

        menu.addItem(NSMenuItem.separator())

        // Move to Trash
        menu.addItem(
            NSMenuItem(
                title: "Move to Trash",
                action: #selector(moveToTrash),
                keyEquivalent: ""
            )
        )

        return menu
    }

    @objc private func openInNewTab() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[selectedRow]
        if item.isDirectory {
            NotificationCenter.default.post(name: .openInNewTab, object: directoryState, userInfo: ["url": item.url])
        }
    }

    @objc private func quickLookSelectedItem() {
        if view.window != nil {
            updatePreviewURLs()
            if QLPreviewPanel.shared().isVisible {
                QLPreviewPanel.shared().reloadData()
            } else {
                QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
            }
        }
    }
    
    private func updatePreviewURLs() {
        let selectedRows = tableView.selectedRowIndexes
        previewURLs = selectedRows.compactMap { row in
            guard row < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[row].url
        }
    }
    
    private var previewURLs: [URL] = []

    @objc private func openEnclosingFolder() {
        let parentURL = directoryState.currentURL.deletingLastPathComponent()
        directoryState.load(url: parentURL) { [weak self] result in
            DispatchQueue.main.async {
                self?.tableView.reloadData()
            }
        }
    }

    @objc private func compressSelectedItems() {
        let selectedRows = tableView.selectedRowIndexes
        guard !selectedRows.isEmpty else { return }
        
        var urls: [URL] = []
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[row].url)
        }
        
        // Create zip file
        let currentURL = directoryState.currentURL
        let zipName = urls.count == 1
            ? urls[0].lastPathComponent
            : "Archive"
        var zipURL = currentURL.appendingPathComponent(zipName + ".zip")
        
        // Handle name conflicts
        var counter = 1
        while FileManager.default.fileExists(atPath: zipURL.path) {
            zipURL = currentURL.appendingPathComponent("\(zipName) \(counter).zip")
            counter += 1
        }
        
        // Use ditto to create zip
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent"]
            + urls.map { $0.path }
            + [zipURL.path]
        
        do {
            try process.run()
            process.waitUntilExit()
            directoryState.reload()
        } catch {
            print("Error creating zip: \(error)")
        }
    }

    @objc private func extractZip() {
        let selectedRows = tableView.selectedRowIndexes
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            guard item.fileExtension.lowercased() == "zip" else { continue }
            
            // Extract directly to current directory (like Finder does)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", item.url.path, directoryState.currentURL.path]
            
            do {
                try process.run()
                process.waitUntilExit()
                
                directoryState.reload()
            } catch {
                print("Error extracting zip: \(error)")
            }
        }
    }

    @objc private func duplicateSelectedItems() {
        let selectedRows = tableView.selectedRowIndexes
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            let destinationURL = uniqueURL(for: item.url)
            do {
                try FileManager.default.copyItem(at: item.url, to: destinationURL)
            } catch {
                print("Error duplicating \(item.url): \(error)")
            }
        }
        directoryState.reload()
        tableView.reloadData()
    }

    @objc private func copyPath() {
        let selectedRows = tableView.selectedRowIndexes
        guard let row = selectedRows.first, row < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[row]
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.url.path, forType: .string)
    }

    @objc private func tagSelectedItems(_ sender: NSMenuItem) {
        let tagName = sender.title
        let selectedRows = tableView.selectedRowIndexes
        
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            
            // Use xattr to set Finder tags
            setFinderTag(url: item.url, tagName: tagName)
        }
        
        directoryState.reload()
    }
    
    private func setFinderTag(url: URL, tagName: String) {
        // For now, just print the tag
        print("Setting tag '\(tagName)' for \(url.path)")
    }
    
    @objc private func openSelectedItems() {
        let selectedRows = tableView.selectedRowIndexes
        guard !selectedRows.isEmpty else { return }

        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]

            // Applications should be launched, not opened as directories
            if item.isApplication {
                NSWorkspace.shared.open(item.url)
            } else if item.isDirectory {
                // Save the item being opened so we can restore position when returning
                directoryState.saveSelection(for: directoryState.currentURL, itemName: item.name)
                directoryState.load(url: item.url) { [weak self] result in
                    DispatchQueue.main.async {
                        self?.tableView.reloadData()
                    }
                }
                break // Only open one directory
            } else if item.fileExtension.lowercased() == "zip" {
                // Use the existing extractZip method for zip files
                extractZip()
                break
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }
    
    @objc private func cutSelectedItems() {
        let selectedRows = tableView.selectedRowIndexes
        var urls: [URL] = []
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[row].url)
        }
        FileClipboard.shared.write(urls, cut: true)
        tableView.reloadData()
    }
    
    @objc private func copySelectedItems() {
        let selectedRows = tableView.selectedRowIndexes
        var urls: [URL] = []
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[row].url)
        }
        FileClipboard.shared.write(urls, cut: false)
    }
    
    @objc private func pasteItems() {
        let clipboard = FileClipboard.shared
        guard !clipboard.urls.isEmpty else { return }
        
        let destinationDir = directoryState.currentURL
        clipboard.transfer(clipboard.urls, to: destinationDir, move: clipboard.isCut) { _ in
            clipboard.finish(true, changeCount: clipboard.pasteboard.changeCount)
            self.directoryState.reload()
            self.tableView.reloadData()
        }
    }
    
    private func uniqueURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let fileName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension
        
        var newURL = url
        var counter = 1
        
        while FileManager.default.fileExists(atPath: newURL.path) {
            let newFileName = counter == 1 ? "\(fileName)_copy" : "\(fileName)_copy\(counter)"
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(fileExtension)
            counter += 1
        }
        
        return newURL
    }

    @objc private func renameSelectedItem() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0, selectedRow < directoryState.filteredItems.count else { return }

        let item = directoryState.filteredItems[selectedRow]

        let alert = NSAlert()
        alert.messageText = "Rename"
        alert.informativeText = "Enter new name for '\(item.name)':"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.stringValue = item.name
        alert.accessoryView = textField

        alert.window.initialFirstResponder = textField

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let newName = textField.stringValue.trimmingCharacters(in: .whitespaces)

            // Validate name
            guard !newName.isEmpty else {
                NSSound.beep()
                return
            }

            guard !newName.contains("/") else {
                NSSound.beep()
                return
            }

            let newURL = item.url.deletingLastPathComponent().appendingPathComponent(newName)

            guard !FileManager.default.fileExists(atPath: newURL.path) else {
                NSSound.beep()
                return
            }

            do {
                try FileManager.default.moveItem(at: item.url, to: newURL)
                directoryState.reload()
                tableView.reloadData()
            } catch {
                print("Error renaming \(item.url): \(error)")
                NSSound.beep()
            }
        }
    }
    
    @objc private func moveToTrash() {
        let selectedRows = tableView.selectedRowIndexes
        guard !selectedRows.isEmpty else { return }

        var errors: [String] = []

        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]

            do {
                var resultURL: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &resultURL)
            } catch {
                errors.append("\(item.name): \(error.localizedDescription)")
            }
        }

        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = L("error.trash.title")
            alert.informativeText = errors.joined(separator: "\n")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("OK"))
            alert.beginSheetModal(for: view.window!)
        }

        directoryState.reload()
    }
    
    @objc private func getInfoForSelectedItem() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0, selectedRow < directoryState.filteredItems.count else { return }

        let item = directoryState.filteredItems[selectedRow]
        let infoWindow = InfoWindowController(fileItem: item)
        infoWindow.showInfoWindow()
    }

    @objc private func createNewFolder() {
        let currentURL = directoryState.currentURL
        guard let newFolderURL = FileCreationUtils.createFolder(
            in: currentURL,
            pauseWatcherHandler: { [weak self] in self?.directoryState.pauseWatcher() }
        ) else { return }

        pendingSelectAndEditURL = newFolderURL
        // Optimistically add the new folder to the list
        if let newFolderItem = FileItem(url: newFolderURL) {
            directoryState.addItemOptimistically(newFolderItem)
        } else {
            directoryState.reload()
        }
    }

    func trashSelected() {
        guard !selectedItems.isEmpty else { return }
        FileDeletionUtils.trashItems(selectedItems)
        directoryState.reload()
    }

    // MARK: - Navigation

    private func openSelectedItem() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < directoryState.filteredItems.count else { return }

        let item = directoryState.filteredItems[selectedRow]

        // Applications should be launched, not opened as directories
        if item.isApplication {
            NSWorkspace.shared.open(item.url)
        } else if item.isDirectory {
            // Save the item being opened so we can restore position when returning
            directoryState.saveSelection(for: directoryState.currentURL, itemName: item.name)
            // Navigate into directory
            directoryState.load(url: item.url) { [weak self] result in
                DispatchQueue.main.async {
                    self?.tableView.reloadData()
                    self?.tableView.scrollRowToVisible(0)
                }
            }
        } else if item.fileExtension.lowercased() == "zip" {
            extractZip()
        } else {
            // Open file with default application
            NSWorkspace.shared.open(item.url)
        }
    }
    
    private func handleSingleClick() {
        if settings.selectionBehavior == .hoverSelect {
            // In hover mode, single click opens the item
            openSelectedItem()
        }
        // In click mode, single click just selects (default behavior)
    }
}

// MARK: - Keyboard Handling

extension FileListViewController {
    
    private func handleKeyDown(_ event: NSEvent) {
        if event.keyCode == 51 { // Delete key
            if event.modifierFlags.contains(.command) {
                // Cmd+Delete - move to trash
                moveToTrash()
            }
        } else if event.keyCode == 36 { // Return key
            let selectedRow = tableView.selectedRow
            if selectedRow >= 0 {
                // Start inline editing
                tableView.editColumn(0, row: selectedRow, with: nil, select: true)
            }
        }
    }
    
    @objc private func handleDoubleClick() {
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: directoryState)
        openSelectedItem()
    }

    @objc private func handleTableDoubleClick() {
        // Double-click always opens the item
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: directoryState)
        openSelectedItem()
    }
    
    override func mouseMoved(with event: NSEvent) {
        guard settings.selectionBehavior == .hoverSelect else { return }
        
        // Get row under mouse
        let point = tableView.convert(event.locationInWindow, from: nil)
        let row = tableView.row(at: point)
        
        // Select row if valid
        if row >= 0 && row < directoryState.filteredItems.count {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }
}

// MARK: - NSTableViewDataSource

extension FileListViewController: NSTableViewDataSource {

    func numberOfRows(in tableView: NSTableView) -> Int {
        directoryState.filteredItems.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard row >= 0 && row < directoryState.filteredItems.count else { return nil }
        let item = directoryState.filteredItems[row]
        return FileDragSource(url: item.url)
    }
    
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
    }
    
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // If dragged to trash, operation will be .delete
        // System does NOT auto-delete, we must do it manually
        if operation == .delete {
            let selectedRows = tableView.selectedRowIndexes
            for row in selectedRows {
                guard row < directoryState.filteredItems.count else { continue }
                let item = directoryState.filteredItems[row]
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            }
            directoryState.reload()
            tableView.reloadData()
        }
    }
}

// MARK: - NSDraggingSource

extension FileListViewController: NSDraggingSource {
    
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if context == .outsideApplication {
            // Allow copy, move, and delete for external destinations (Dock trash, Finder, etc.)
            return [.copy, .move, .delete]
        } else {
            // For local drags within the app, allow move
            return [.move]
        }
    }
}

// MARK: - NSTableViewDelegate

extension FileListViewController: NSTableViewDelegate {
    
    func tableViewSelectionDidChange(_ notification: Notification) {
        // In hover mode, we don't need to do anything special
        // In click mode, this is just selection
        if settings.selectionBehavior == .clickSelect {
            // Handle single click in click mode
            // For now, selection is handled automatically
        }
        
        // Notify MainWindowController to update status bar
        NotificationCenter.default.post(name: .selectionDidChange, object: self, userInfo: ["count": tableView.selectedRowIndexes.count])

        // If open behavior is single click, open the selected item
        if settings.openBehavior == .singleClick {
            let selectedRow = tableView.selectedRow
            if selectedRow >= 0 && selectedRow < directoryState.filteredItems.count {
                openSelectedItem()
            }
        }
    }
    
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return true
    }

    func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool {
        // Only allow editing if the row is already selected
        return tableView.selectedRow == row
    }

    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        guard row >= 0 && row < directoryState.filteredItems.count else { return }
        guard let newName = object as? String else { return }

        let item = directoryState.filteredItems[row]

        // Validate name
        let trimmedName = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else {
            NSSound.beep()
            directoryState.resumeWatcher()
            return
        }

        guard !trimmedName.contains("/") else {
            NSSound.beep()
            directoryState.resumeWatcher()
            return
        }

        let newURL = item.url.deletingLastPathComponent().appendingPathComponent(trimmedName)

        guard !FileManager.default.fileExists(atPath: newURL.path) else {
            NSSound.beep()
            directoryState.resumeWatcher()
            return
        }

        do {
            try FileManager.default.moveItem(at: item.url, to: newURL)
            directoryState.resumeWatcher()
            directoryState.reload()
            tableView.reloadData()
        } catch {
            print("Error renaming \(item.url): \(error)")
            NSSound.beep()
            directoryState.resumeWatcher()
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // When editing ends, deselect all rows and resume watcher
        tableView.deselectAll(nil)
        directoryState.resumeWatcher()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < directoryState.filteredItems.count else {
            // Clear stale data from reused cell
            if let tableColumn = tableColumn {
                let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTableCellView
                cell?.textField?.stringValue = ""
                cell?.imageView?.image = nil
                return cell
            }
            return nil
        }
        let item = directoryState.filteredItems[row]
        
        // Determine which column
        if tableColumn == nameColumn {
            return createNameCell(for: item, row: row)
        } else if tableColumn == sizeColumn {
            return createSizeCell(for: item, row: row)
        } else if tableColumn == modifiedColumn {
            return createModifiedCell(for: item, row: row)
        } else if tableColumn == kindColumn {
            return createKindCell(for: item, row: row)
        }
        
        return nil
    }
    
    // MARK: - Cell Creation

    // MARK: - Icon Helpers
    
    /// Get icon for remote file (SFTP, SMB, FTP) - uses Finder-style icons
    private func getIconForRemoteFile(_ item: FileItem) -> NSImage {
        // Folder icon - use system folder icon (Finder style)
        if item.isDirectory {
            // Use a local system directory to get the Finder-style folder icon
            let icon = NSWorkspace.shared.icon(forFile: "/Library")
            return icon
        }

        // Symlink - add arrow badge to indicate shortcut
        if item.isSymlink {
            // Get base icon (folder or file based on what it links to)
            let baseIcon = NSWorkspace.shared.icon(forFile: "/Library")
            return Self.addSymlinkBadge(to: baseIcon)
        }

        // File icon - use UTType to get proper icon for the file type
        let ext = item.url.pathExtension.lowercased()
        if !ext.isEmpty {
            if let utType = UTType(filenameExtension: ext) {
                // Get the system icon for this file type
                let icon = NSWorkspace.shared.icon(for: utType)
                return icon
            }
        }

        // Default document icon
        let icon = NSWorkspace.shared.icon(for: .item)
        return icon
    }

    /// Add Finder-style symlink badge (arrow on gray circle at bottom-left)
    private static func addSymlinkBadge(to icon: NSImage) -> NSImage {
        let iconSize = icon.size
        let badgeSize: CGFloat = 8
        let result = NSImage(size: iconSize)

        result.lockFocus()

        // Draw original icon
        icon.draw(in: NSRect(origin: .zero, size: iconSize))

        // Badge position: bottom-left corner
        let badgeOrigin = NSPoint(x: 1, y: 1)
        let badgeRect = NSRect(origin: badgeOrigin, size: NSSize(width: badgeSize, height: badgeSize))

        // Draw 3D-style light gray circle (like a small button)
        let grayColor = NSColor(white: 0.9, alpha: 1.0)
        grayColor.setFill()
        let circlePath = NSBezierPath(ovalIn: badgeRect)
        circlePath.fill()

        // Draw subtle border for 3D effect
        NSColor(white: 0.7, alpha: 1.0).setStroke()
        circlePath.lineWidth = 0.5
        circlePath.stroke()

        // Draw the arrow symbol (rotated 45 degrees counter-clockwise)
        if let arrowImage = NSImage(systemSymbolName: "arrowshape.turn.up.forward.fill", accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 5, weight: .regular)
            let configuredArrow = arrowImage.withSymbolConfiguration(config) ?? arrowImage

            // Calculate arrow position (center of badge, offset slightly)
            let arrowSize: CGFloat = 5
            let arrowX = badgeOrigin.x + (badgeSize - arrowSize) / 2
            let arrowY = badgeOrigin.y + (badgeSize - arrowSize) / 2

            // Save graphics state for rotation
            let transform = NSAffineTransform()
            transform.translateX(by: arrowX + arrowSize / 2, yBy: arrowY + arrowSize / 2)
            transform.rotate(byDegrees: 45)  // Counter-clockwise 45 degrees (positive = CCW in macOS)
            transform.translateX(by: -arrowSize / 2, yBy: -arrowSize / 2)
            transform.concat()

            // Draw arrow
            configuredArrow.draw(in: NSRect(x: 0, y: 0, width: arrowSize, height: arrowSize))
        }

        result.unlockFocus()
        return result
    }
    
    // MARK: - Cell Creation
    
    private func createNameCell(for item: FileItem, row: Int) -> NSView? {
        let cellIdentifier = NSUserInterfaceItemIdentifier("NameCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTableCellView

        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier

            let textField = NSTextField()
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.lineBreakMode = .byTruncatingTail
            textField.refusesFirstResponder = true
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField

            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(imageView)
            cell?.imageView = imageView

            // Tag indicator - color dot inside icon at bottom-left corner
            let tagIndicator = NSView()
            tagIndicator.wantsLayer = true
            tagIndicator.layer?.cornerRadius = 5
            tagIndicator.layer?.borderWidth = 1.5
            tagIndicator.layer?.borderColor = NSColor.white.cgColor
            tagIndicator.translatesAutoresizingMaskIntoConstraints = false
            tagIndicator.isHidden = true
            cell?.addSubview(tagIndicator)
            objc_setAssociatedObject(cell!, "tagIndicator", tagIndicator, .OBJC_ASSOCIATION_RETAIN)

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),

                // Tag indicator at bottom-left corner of icon, partially inside
                tagIndicator.leadingAnchor.constraint(equalTo: imageView.leadingAnchor, constant: -1),
                tagIndicator.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -1),
                tagIndicator.widthAnchor.constraint(equalToConstant: 10),
                tagIndicator.heightAnchor.constraint(equalToConstant: 10),

                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }

        cell?.textField?.stringValue = FileNameFormatter.format(item.name)
        
        // Get icon - use different method for remote files
        print("[DEBUG] createNameCell: \(item.name), isNetworkProvider=\(directoryState.isNetworkProvider)")
        PPLog("FileListViewController: createNameCell - directoryState.isNetworkProvider = \(directoryState.isNetworkProvider)")
        let icon: NSImage
        if directoryState.isNetworkProvider {
            // For remote files, use icon based on type/extension
            icon = getIconForRemoteFile(item)
            PPLog("FileListViewController: Using remote icon for \(item.name), isDirectory=\(item.isDirectory)")
        } else {
            icon = NSWorkspace.shared.icon(forFile: item.url.path)
        }
        cell?.imageView?.image = IconRenderer.bitmap(icon, pixels: 32) // 2x for retina

        // Update tag indicator asynchronously
        let itemURL = item.url
        let currentCell = cell
        Task.detached(priority: .userInitiated) {
            let tagName = TagManager.shared.getTag(for: itemURL)
            await MainActor.run {
                // Update if cell is still valid
                if let currentCell = currentCell {
                    let tagIndicator = objc_getAssociatedObject(currentCell, "tagIndicator") as? NSView
                    if let tagName = tagName,
                       let color = TagManager.labelColors.first(where: { $0.name == tagName })?.color {
                        tagIndicator?.isHidden = false
                        tagIndicator?.layer?.backgroundColor = color.cgColor
                    } else {
                        tagIndicator?.isHidden = true
                    }
                }
            }
        }

        // Apply cut appearance
        let opacity = FileClipboard.shared.opacity(for: item.url.path)
        cell?.layer?.opacity = Float(opacity)

        return cell
    }
    
    private func createSizeCell(for item: FileItem, row: Int) -> NSView? {
        let cellIdentifier = NSUserInterfaceItemIdentifier("SizeCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTableCellView
        
        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier
            
            let textField = NSTextField()
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.alignment = .right
            textField.lineBreakMode = .byTruncatingTail
            textField.textColor = .tertiaryLabelColor
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField
            
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }
        
        // Format size
        if item.isDirectory {
            cell?.textField?.stringValue = "--"
        } else {
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
            formatter.countStyle = .file
            cell?.textField?.stringValue = formatter.string(fromByteCount: Int64(item.size))
        }
        
        return cell
    }
    
    private func createModifiedCell(for item: FileItem, row: Int) -> NSView? {
        let cellIdentifier = NSUserInterfaceItemIdentifier("ModifiedCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTableCellView

        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier

            let textField = NSTextField()
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.lineBreakMode = .byTruncatingTail
            textField.textColor = .tertiaryLabelColor
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField
            
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }
        
        // Format date
        let date = item.modifiedDate
        if date != Date.distantPast {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            cell?.textField?.stringValue = formatter.string(from: date)
        } else {
            cell?.textField?.stringValue = "--"
        }
        
        return cell
    }
    
    private func createKindCell(for item: FileItem, row: Int) -> NSView? {
        let cellIdentifier = NSUserInterfaceItemIdentifier("KindCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTableCellView

        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier

            let textField = NSTextField()
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.lineBreakMode = .byTruncatingTail
            textField.textColor = .tertiaryLabelColor
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField
            
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }
        
        // Determine kind
        if item.isDirectory {
            cell?.textField?.stringValue = "Folder"
        } else {
            // Use modern UTType API
            let type = UTType(filenameExtension: item.fileExtension) ?? .item
            let description = type.localizedDescription ?? "Document"
            cell?.textField?.stringValue = description
        }
        
        return cell
    }
}

// MARK: - DropTargetViewDelegate

extension FileListViewController: DropTargetViewDelegate {

    func dropTargetView(_ view: DropTargetView, draggingEntered sender: NSDraggingInfo) -> NSDragOperation {
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, draggingUpdated sender: NSDraggingInfo) -> NSDragOperation {
        // Check which row is under the mouse
        let location = sender.draggingLocation
        let localLocation = tableView.convert(location, from: nil)
        let row = tableView.row(at: localLocation)
        
        // Clear previous highlight
        tableView.enumerateAvailableRowViews { rowView, _ in
            rowView.isEmphasized = false
        }
        
        // If hovering over an item, check if it can accept the drop
        if row >= 0 && row < directoryState.filteredItems.count {
            let item = directoryState.filteredItems[row]
            
            // If it's an application, allow drop for "Open With"
            if item.isApplication {
                tableView.rowView(atRow: row, makeIfNecessary: false)?.isEmphasized = true
                return .copy  // Use copy to indicate "open with"
            }
            
            // If it's a directory, allow drop for move/copy
            if item.isDirectory {
                tableView.rowView(atRow: row, makeIfNecessary: false)?.isEmphasized = true
            }
        }
        
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool {
        // Get the dragged URLs
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        // Check if dropping on a row
        let location = sender.draggingLocation
        let localLocation = tableView.convert(location, from: nil)
        let row = tableView.row(at: localLocation)

        // Clear highlights
        tableView.enumerateAvailableRowViews { rowView, _ in
            rowView.isEmphasized = false
        }

        if row >= 0 && row < directoryState.filteredItems.count {
            let item = directoryState.filteredItems[row]
            
            // If it's an application, open files with it
            if item.isApplication {
                FileDragOperations.openFiles(urls, withApplication: item.url)
                return true
            }
            
            // If it's a directory, drop into it
            if item.isDirectory {
                guard directoryState.isWritable else { return false }
                let isCopy = NSEvent.modifierFlags.contains(.option)
                FileClipboard.shared.transfer(urls, to: item.url, move: !isCopy) { [weak self] _ in
                    self?.directoryState.reload()
                    self?.tableView.reloadData()
                }
                return true
            }
        }

        // Background drop - check if writable
        guard directoryState.isWritable else { return false }
        
        let isCopy = NSEvent.modifierFlags.contains(.option)
        let destinationDir = directoryState.currentURL

        // Filter out items that are already in the destination directory
        let urlsToMove = urls.filter { sourceURL in
            let sourceDir = sourceURL.deletingLastPathComponent()
            // Skip if source is already in the destination directory (no-op drag)
            return sourceDir != destinationDir
        }

        guard !urlsToMove.isEmpty else {
            // No files to move - this was a no-op drag in the same directory
            return true
        }

        // Perform transfer with conflict dialog
        FileClipboard.shared.transfer(urlsToMove, to: destinationDir, move: !isCopy) { [weak self] _ in
            guard let self else { return }
            self.tableView.deselectAll(nil)
            self.directoryState.reload()
            self.tableView.reloadData()
        }

        return true
    }
}

// MARK: - NSMenuDelegate

extension FileListViewController: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        // If in Trash directory, build Trash-specific menu
        if directoryState.isTrashDirectory {
            buildTrashMenu(menu)
            return
        }

        let selectedRows = tableView.selectedRowIndexes
        let hasSelection = !selectedRows.isEmpty
        let hasSingleSelection = selectedRows.count == 1
        let selectedItems = selectedRows.compactMap { $0 < directoryState.filteredItems.count ? directoryState.filteredItems[$0] : nil }
        let hasFolder = selectedItems.contains { $0.isDirectory }
        let hasZip = selectedItems.contains { $0.fileExtension.lowercased() == "zip" }

        // Update menu items based on selection
        for item in menu.items {
            switch item.title {
            case "Open":
                item.isEnabled = hasSelection
            case "Open With":
                item.isEnabled = hasSingleSelection && !hasFolder
                // Build "Open With" submenu if single file selected
                if item.isEnabled, let submenu = item.submenu {
                    submenu.removeAllItems()
                    if let row = selectedRows.first, row < directoryState.filteredItems.count {
                        let fileItem = directoryState.filteredItems[row]
                        buildOpenWithMenu(for: fileItem, in: submenu)
                    }
                }
            case "Open in New Tab":
                item.isEnabled = hasSingleSelection && hasFolder
            case "Quick Look":
                item.isEnabled = hasSelection
            case "Open Enclosing Folder":
                item.isEnabled = true
            case "Get Info":
                item.isEnabled = hasSelection
            case "Rename…":
                item.isEnabled = hasSelection
            case "Compress":
                item.isEnabled = hasSelection
            case "Extract ZIP":
                item.isEnabled = hasZip
            case "Duplicate":
                item.isEnabled = hasSelection
            case "Cut", "Copy", "Copy Path":
                item.isEnabled = hasSelection
            case "Tags":
                item.isEnabled = hasSelection
            case "Move to Trash":
                item.isEnabled = hasSelection
            default:
                break
            }
        }
    }

    private func buildTrashMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let selectedRows = tableView.selectedRowIndexes
        let hasSelection = !selectedRows.isEmpty

        // Put Back
        let putBackItem = NSMenuItem(title: "Put Back", action: #selector(putBackItems(_:)), keyEquivalent: "")
        putBackItem.isEnabled = hasSelection
        menu.addItem(putBackItem)

        // Delete Immediately
        let deleteItem = NSMenuItem(title: "Delete Immediately", action: #selector(deleteImmediately(_:)), keyEquivalent: "")
        deleteItem.isEnabled = hasSelection
        menu.addItem(deleteItem)

        // Empty Trash
        let emptyItem = NSMenuItem(title: "Empty Trash", action: #selector(emptyTrash(_:)), keyEquivalent: "")
        menu.addItem(emptyItem)

        menu.addItem(NSMenuItem.separator())

        // Get Info
        let infoItem = NSMenuItem(title: "Get Info", action: #selector(getInfoForSelectedItem), keyEquivalent: "i")
        infoItem.keyEquivalentModifierMask = NSEvent.ModifierFlags.command
        infoItem.isEnabled = hasSelection
        menu.addItem(infoItem)

        // Rename
        let renameItem = NSMenuItem(title: "Rename…", action: #selector(renameSelectedItem), keyEquivalent: "\r")
        renameItem.keyEquivalentModifierMask = []
        renameItem.isEnabled = hasSelection
        menu.addItem(renameItem)

        // Quick Look - Space key without modifiers
        let qlItem = NSMenuItem(title: "Quick Look", action: #selector(quickLookSelectedItem), keyEquivalent: " ")
        qlItem.keyEquivalentModifierMask = []
        qlItem.isEnabled = hasSelection
        menu.addItem(qlItem)

        // Tags
        let tagsItem = NSMenuItem(title: "Tags", action: nil, keyEquivalent: "")
        tagsItem.submenu = buildTagsSubmenu()
        tagsItem.isEnabled = hasSelection
        menu.addItem(tagsItem)
    }

    private func buildTagsSubmenu() -> NSMenu {
        let menu = NSMenu()
        for (name, _) in SidebarTags.values {
            let item = NSMenuItem(title: name, action: #selector(applyTagFromMenu(_:)), keyEquivalent: "")
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        let clearItem = NSMenuItem(title: "Clear", action: #selector(clearTagsFromMenu), keyEquivalent: "")
        menu.addItem(clearItem)
        return menu
    }

    @objc func putBackItems(_ sender: Any?) {
        let selectedRows = tableView.selectedRowIndexes
        var lastRestoredURL: URL?

        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            do {
                let originalURL = try getOriginalURL(for: item)
                try FileManager.default.moveItem(at: item.url, to: originalURL)
                lastRestoredURL = originalURL
            } catch {
                print("Error putting back item: \(error)")
            }
        }

        // Navigate to the destination and select the restored item
        if let restoredURL = lastRestoredURL {
            let destinationDir = restoredURL.deletingLastPathComponent()
            let itemName = restoredURL.lastPathComponent

            // Save the item name to select after navigation
            directoryState.saveSelection(for: destinationDir, itemName: itemName)

            // Navigate to the destination
            directoryState.load(url: destinationDir)
        } else {
            directoryState.reload()
        }
    }

    private func getOriginalURL(for item: FileItem) throws -> URL {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        var destURL = homeURL.appendingPathComponent(item.name)
        var counter = 1
        while FileManager.default.fileExists(atPath: destURL.path) {
            let nameWithoutExt = item.name.replacingOccurrences(of: ".\(item.fileExtension)", with: "")
            let ext = item.fileExtension
            let newName = ext.isEmpty ? "\(nameWithoutExt) \(counter)" : "\(nameWithoutExt) \(counter).\(ext)"
            destURL = homeURL.appendingPathComponent(newName)
            counter += 1
        }
        return destURL
    }

    @objc func deleteImmediately(_ sender: Any?) {
        let selectedRows = tableView.selectedRowIndexes
        let selectedItems = selectedRows.compactMap { $0 < directoryState.filteredItems.count ? directoryState.filteredItems[$0] : nil }

        let alert = NSAlert()
        alert.messageText = "Delete Immediately"
        alert.informativeText = "Are you sure you want to permanently delete \(selectedItems.count == 1 ? "'\(selectedItems[0].name)'" : "\(selectedItems.count) items")? This cannot be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .critical

        alert.beginSheetModal(for: view.window!) { [weak self] response in
            if response == .alertFirstButtonReturn {
                for item in selectedItems {
                    do {
                        try FileManager.default.removeItem(at: item.url)
                    } catch {
                        print("Error deleting item: \(error)")
                    }
                }
                self?.directoryState.reload()
            }
        }
    }

    @objc func emptyTrash(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Empty Trash"
        alert.informativeText = "Are you sure you want to permanently delete all items in the Trash?"
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .critical

        alert.beginSheetModal(for: view.window!) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.performEmptyTrash()
            }
        }
    }

    private func performEmptyTrash() {
        guard let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else {
            return
        }

        do {
            let items = try FileManager.default.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil)
            for item in items {
                try FileManager.default.removeItem(at: item)
            }
            directoryState.reload()
        } catch {
            print("Error emptying trash: \(error)")
        }
    }

    @objc func applyTagFromMenu(_ sender: NSMenuItem) {
        let selectedRows = tableView.selectedRowIndexes
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            setFinderTag(url: item.url, tagName: sender.title)
        }
    }

    @objc func clearTagsFromMenu() {
        let selectedRows = tableView.selectedRowIndexes
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            _ = TagManager.shared.removeTags(from: item.url)
        }
    }
    
    private func buildOpenWithMenu(for item: FileItem, in menu: NSMenu) {
        guard !item.isDirectory else { return }
        
        // Get applications that can open this file
        let urls = NSWorkspace.shared.urlsForApplications(toOpen: item.url)
        
        if urls.isEmpty {
            let menuItem = NSMenuItem(title: "No Applications Available", action: nil, keyEquivalent: "")
            menuItem.isEnabled = false
            menu.addItem(menuItem)
        } else {
            for appURL in urls {
                let appName = appURL.deletingLastPathComponent().lastPathComponent
                let menuItem = NSMenuItem(
                    title: appName,
                    action: #selector(openWithApplication(_:)),
                    keyEquivalent: ""
                )
                menuItem.representedObject = appURL
                menu.addItem(menuItem)
            }
        }
        
        menu.addItem(NSMenuItem.separator())
        let otherItem = NSMenuItem(
            title: "Other…",
            action: #selector(chooseApplication(_:)),
            keyEquivalent: ""
        )
        otherItem.representedObject = item.url
        menu.addItem(otherItem)
    }
    
    @objc private func openWithApplication(_ sender: NSMenuItem) {
        guard let appURL = sender.representedObject as? URL else { return }
        
        let selectedRows = tableView.selectedRowIndexes
        for row in selectedRows {
            guard row < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[row]
            NSWorkspace.shared.open([item.url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func chooseApplication(_ sender: NSMenuItem) {
        guard let fileURL = sender.representedObject as? URL else { return }
        let openPanel = NSOpenPanel()
        openPanel.title = "Choose Application"
        openPanel.message = "Choose an application to open the selected file."
        openPanel.allowedContentTypes = [.application]
        openPanel.directoryURL = URL(fileURLWithPath: "/Applications")
        openPanel.allowsOtherFileTypes = true
        
        if openPanel.runModal() == .OK, let appURL = openPanel.url {
            NSWorkspace.shared.open([fileURL], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}