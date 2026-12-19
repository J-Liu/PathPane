// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Quartz
import UniformTypeIdentifiers

// MARK: - Quick Look Aware Table View

class QuickLookAwareTableView: NSTableView {
    override func keyDown(with event: NSEvent) {
        // If Quick Look panel is visible, let it handle arrow keys
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            let keyCode = event.keyCode
            // 123=Left, 124=Right, 125=Down, 126=Up
            if keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126 {
                // Don't call super - let the panel handle it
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
    
    private let statusLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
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
        view = dropTargetView

        setupSubviews()
        setupConstraints()
        setupTrackingArea()
        loadInitialData()
        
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

        // Add status bar
        let statusBar = NSView()
        statusBar.wantsLayer = true
        statusBar.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusBar)
        statusBar.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 24),

            statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -8),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor)
        ])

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
            scrollView.bottomAnchor.constraint(equalTo: statusLabel.superview!.topAnchor),
            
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
        updateStatusBar()
        updateEmptyState()

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            PPLog("[FileListView] reloadData: checking pending URL \(url.path)")
            if let index = directoryState.filteredItems.firstIndex(where: { $0.url == url }) {
                PPLog("[FileListView] reloadData: found at index \(index), starting edit")
                pendingSelectAndEditURL = nil
                tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                tableView.scrollRowToVisible(index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.tableView.editColumn(0, row: index, with: nil, select: true)
                }
            } else if FileManager.default.fileExists(atPath: url.path) {
                PPLog("[FileListView] reloadData: file exists on disk, retry in 0.1s")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.retryPendingSelectAndEdit(url: url)
                }
            } else {
                PPLog("[FileListView] reloadData: file not found on disk, giving up")
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        }
    }

    private func retryPendingSelectAndEdit(url: URL) {
        guard pendingSelectAndEditURL == url else { return }

        if let index = directoryState.filteredItems.firstIndex(where: { $0.url == url }) {
            PPLog("[FileListView] retry: found at index \(index)")
            pendingSelectAndEditURL = nil
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.tableView.editColumn(0, row: index, with: nil, select: true)
            }
        } else if FileManager.default.fileExists(atPath: url.path) {
            PPLog("[FileListView] retry: still not in list, retry again")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.retryPendingSelectAndEdit(url: url)
            }
        } else {
            PPLog("[FileListView] retry: file gone, giving up")
            pendingSelectAndEditURL = nil
            directoryState.resumeWatcher()
        }
    }
    
    private func updateEmptyState() {
        let isEmpty = directoryState.filteredItems.isEmpty
        emptyStateView.isHidden = !isEmpty
        scrollView.isHidden = isEmpty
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
        tableView.scrollRowToVisible(index)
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

    private func updateStatusBar() {
        let totalCount = directoryState.filteredItems.count
        let selectedCount = tableView.selectedRowIndexes.count

        if selectedCount == 0 {
            statusLabel.stringValue = "\(totalCount) items"
        } else {
            statusLabel.stringValue = "\(selectedCount) of \(totalCount) selected"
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
            // TODO: Implement new tab functionality
            directoryState.load(url: item.url) { [weak self] result in
                DispatchQueue.main.async {
                    self?.tableView.reloadData()
                }
            }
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
        infoWindow.showWindow(nil)
        infoWindow.window?.center()
    }

    @objc private func createNewFolder() {
        let currentURL = directoryState.currentURL
        var name = "New Folder"
        var counter = 1
        while FileManager.default.fileExists(atPath: currentURL.appendingPathComponent(name).path) {
            name = "New Folder \(counter)"
            counter += 1
        }
        let newFolderURL = currentURL.appendingPathComponent(name)
        PPLog("[FileListView] createNewFolder: \(newFolderURL.path)")
        do {
            directoryState.pauseWatcher()
            try FileManager.default.createDirectory(at: newFolderURL, withIntermediateDirectories: false)
            pendingSelectAndEditURL = newFolderURL
            directoryState.reload()
        } catch {
            directoryState.resumeWatcher()
            print("Failed to create folder: \(error)")
        }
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
        openSelectedItem()
    }

    @objc private func handleTableDoubleClick() {
        // Double-click always opens the item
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

        updateStatusBar()
        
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
        PPLog("[FileListView] setObjectValue: rename \(item.name) -> \(newName)")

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
        PPLog("[FileListView] controlTextDidEndEditing")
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
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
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
        return FileDragOperations.dragOperation(for: sender)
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
        
        // If hovering over a directory, highlight it
        if row >= 0 && row < directoryState.filteredItems.count {
            let item = directoryState.filteredItems[row]
            if item.isDirectory {
                tableView.rowView(atRow: row, makeIfNecessary: false)?.isEmphasized = true
            }
        }
        
        return FileDragOperations.dragOperation(for: sender)
    }

    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        let isCopy = NSEvent.modifierFlags.contains(.option)

        // Check if dropping on a directory row
        let location = sender.draggingLocation
        let localLocation = tableView.convert(location, from: nil)
        let row = tableView.row(at: localLocation)

        var destinationDir = directoryState.currentURL

        // If hovering over a directory, use that as destination
        if row >= 0 && row < directoryState.filteredItems.count {
            let item = directoryState.filteredItems[row]
            if item.isDirectory {
                destinationDir = item.url
            }
        }

        // Filter out items that are already in the destination directory
        let urlsToMove = urls.filter { sourceURL in
            let sourceDir = sourceURL.deletingLastPathComponent()
            // Skip if source is already in the destination directory (no-op drag)
            return sourceDir != destinationDir
        }

        guard !urlsToMove.isEmpty else {
            // No files to move - this was a no-op drag in the same directory
            tableView.enumerateAvailableRowViews { rowView, _ in
                rowView.isEmphasized = false
            }
            return true
        }

        var success = false
        for sourceURL in urlsToMove {
            var destinationURL = destinationDir.appendingPathComponent(sourceURL.lastPathComponent)

            // Handle name conflicts
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                destinationURL = uniqueURL(for: destinationURL)
            }

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                }
                success = true
            } catch {
                print("Error pasting \(sourceURL): \(error)")
            }
        }

        // Clear selection and highlight
        tableView.deselectAll(nil)
        tableView.enumerateAvailableRowViews { rowView, _ in
            rowView.isEmphasized = false
        }

        if success {
            directoryState.reload()
            tableView.reloadData()
        }
        return true
    }
}

// MARK: - NSMenuDelegate

extension FileListViewController: NSMenuDelegate {
    
    func menuNeedsUpdate(_ menu: NSMenu) {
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