// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import AVFoundation
@preconcurrency import Quartz
import QuickLookThumbnailing

// MARK: - Notification

extension Notification.Name {
    static let columnViewSelectionChanged = Notification.Name("columnViewSelectionChanged")
}

// MARK: - Column Data Model

struct ColumnData {
    let id = UUID()
    let url: URL
    var items: [FileItem]
    var selectedIndex: Int?
    var selectedIndices: IndexSet = IndexSet()
}

// MARK: - Column View Controller

class ColumnViewController: NSViewController, QLPreviewPanelDataSource {

    // MARK: - Properties

    weak var directoryState: DirectoryState!

    private var scrollView: NSScrollView!
    private var columnsStackView: NSStackView!
    private var columns: [ColumnData] = []
    private var columnViews: [ColumnTableView] = []
    private var previewView: ColumnPreviewView?
    private var isLoadingColumn: Bool = false
    private var isManualReloading: Bool = false
    private var quickLookURLs: [URL] = []

    var selectedItem: FileItem?
    var selectedItems: [FileItem] = []

    var selectedIndexPath: IndexPath?
    var pendingSelectAndEditURL: URL?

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
        view = NSView()
        view.wantsLayer = true
        
        // Create scroll view for horizontal scrolling
        scrollView = NSScrollView()
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        
        // Create stack view for columns
        columnsStackView = NSStackView()
        columnsStackView.orientation = .horizontal
        columnsStackView.spacing = 1
        columnsStackView.translatesAutoresizingMaskIntoConstraints = false
        columnsStackView.distribution = .fill
        columnsStackView.alignment = .top
        
        scrollView.documentView = columnsStackView
        view.addSubview(scrollView)
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            columnsStackView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            columnsStackView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor)
        ])
        
        // Add notification observer
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: directoryState
        )
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Don't load here, wait for data to be ready
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        if columns.isEmpty && !directoryState.filteredItems.isEmpty {
            loadInitialColumn()
        }
    }
    
    // MARK: - Column Management
    
    private func loadInitialColumn() {
        let items = directoryState.filteredItems
        guard !items.isEmpty else { return }
        
        columns = [ColumnData(url: directoryState.currentURL, items: items)]
        rebuildColumnViews()
    }
    
    private func rebuildColumnViews() {

        // Remove all existing column views
        for view in columnViews {
            view.removeFromSuperview()
        }
        columnViews.removeAll()
        previewView?.removeFromSuperview()
        previewView = nil

        // Create column views
        for (index, column) in columns.enumerated() {
            let columnView = ColumnTableView(
                items: column.items,
                selectedIndex: column.selectedIndex,
                onSelect: { [weak self] items in
                    self?.selectItems(items, at: index)
                },
                onDoubleClick: { [weak self] item in
                    self?.openItem(item)
                }
            )
            columnView.onRightClick = { [weak self] row in
                return self?.handleRightClick(at: row, in: index)
            }
            columnView.onRename = { [weak self] item, newName -> Bool in
                return self?.renameItem(item, to: newName) ?? false
            }
            columnViews.append(columnView)
            columnsStackView.addArrangedSubview(columnView)

            NSLayoutConstraint.activate([
                columnView.widthAnchor.constraint(equalToConstant: 220),
                columnView.heightAnchor.constraint(equalTo: scrollView.heightAnchor)
            ])
        }

        // Add preview for selected file
        if let item = selectedItem, !item.isDirectory {
            showPreview(for: item)
        }
    }
    
    private func addColumn(for url: URL) {
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            let items = urls.compactMap { FileItem(url: $0) }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }


            let newColumn = ColumnData(url: url, items: items)
            columns.append(newColumn)


            // Create and add new column view
            let index = columns.count - 1
            let columnView = ColumnTableView(
                items: newColumn.items,
                selectedIndex: nil,
                onSelect: { [weak self] items in
                    self?.selectItems(items, at: index)
                },
                onDoubleClick: { [weak self] item in
                    self?.openItem(item)
                }
            )
            columnView.onRightClick = { [weak self] row in
                return self?.handleRightClick(at: row, in: index)
            }
            columnView.onRename = { [weak self] item, newName -> Bool in
                return self?.renameItem(item, to: newName) ?? false
            }
            columnViews.append(columnView)
            columnsStackView.addArrangedSubview(columnView)


            NSLayoutConstraint.activate([
                columnView.widthAnchor.constraint(equalToConstant: 220),
                columnView.heightAnchor.constraint(equalTo: scrollView.heightAnchor)
            ])
        } catch {
            print("Error loading directory: \(error)")
        }
    }
    
    private func showPreview(for item: FileItem) {
        previewView?.removeFromSuperview()
        
        let preview = ColumnPreviewView()
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.update(with: item)
        columnsStackView.addArrangedSubview(preview)
        
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 240),
            preview.heightAnchor.constraint(equalTo: columnsStackView.heightAnchor)
        ])
        
        previewView = preview
    }
    
    // MARK: - Selection

    private func selectItems(_ items: [FileItem], at columnIndex: Int) {
        guard columnIndex < columns.count else { return }

        // Update column selection indices
        let selectedIndices = columnViews[columnIndex].selectedRowIndexes
        columns[columnIndex].selectedIndices = selectedIndices

        // Update selected items
        selectedItems = items
        selectedItem = items.count == 1 ? items.first : nil

        // Notify selection change
        if let item = items.first {
            NotificationCenter.default.post(
                name: .columnViewSelectionChanged,
                object: self,
                userInfo: ["directoryName": item.name]
            )
        }

        // For multi-selection, don't navigate or show preview
        if items.count > 1 {
            // Remove columns after current
            if columnIndex < columns.count - 1 {
                columns = Array(columns.prefix(through: columnIndex))
                for i in (columnIndex + 1)..<columnViews.count {
                    columnViews[i].removeFromSuperview()
                }
                columnViews = Array(columnViews.prefix(through: columnIndex))
            }
            // Remove preview
            previewView?.removeFromSuperview()
            previewView = nil
            return
        }

        // Single selection
        guard let item = items.first else { return }

        // Remove columns after current
        if columnIndex < columns.count - 1 {
            columns = Array(columns.prefix(through: columnIndex))
            for i in (columnIndex + 1)..<columnViews.count {
                columnViews[i].removeFromSuperview()
            }
            columnViews = Array(columnViews.prefix(through: columnIndex))
        }

        // Remove preview
        previewView?.removeFromSuperview()
        previewView = nil

        if item.isDirectory {
            // Navigate to directory

            // Set flag to prevent notification from interfering
            isLoadingColumn = true

            // Add new column (loads content directly)
            addColumn(for: item.url)

            // Update directory state (this will trigger notification, but we'll skip it)
            directoryState.loadDirectory(url: item.url, addToHistory: false)

            // Clear flag after a delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.isLoadingColumn = false
            }
        } else {
            // File selected - show preview and update directory state to parent directory
            showPreview(for: item)

            // Update directory state to the parent directory (where the file is)
            let parentURL = item.url.deletingLastPathComponent()
            if directoryState.currentURL != parentURL {
                isLoadingColumn = true
                directoryState.loadDirectory(url: parentURL, addToHistory: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.isLoadingColumn = false
                }
            }
        }
    }
    
    private func openItem(_ item: FileItem) {
        if !item.isDirectory {
            NSWorkspace.shared.open(item.url)
        }
    }
    
    // MARK: - Public Methods

    func reloadData() {
        // Find the column that matches the current directory URL
        let currentURL = directoryState.currentURL
        for (index, column) in columns.enumerated() {
            if column.url == currentURL {
                let items = directoryState.filteredItems
                columns[index] = ColumnData(url: column.url, items: items, selectedIndex: column.selectedIndex)

                if index < columnViews.count {
                    columnViews[index].reload(with: items)
                }

                // Handle pending select and edit
                if let pendingURL = pendingSelectAndEditURL {
                    pendingSelectAndEditURL = nil
                    if let itemIndex = items.firstIndex(where: { $0.url == pendingURL }) {
                        columnViews[index].selectRowWithoutNavigation(itemIndex)
                        selectedItems = [items[itemIndex]]
                        selectedItem = items[itemIndex]
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            self.columnViews[index].startEditing(row: itemIndex)
                        }
                    }
                }
                return
            }
        }

        // Fallback: update last column if no match found
        if let lastColumn = columns.last {
            let items = directoryState.filteredItems
            columns[columns.count - 1] = ColumnData(url: lastColumn.url, items: items, selectedIndex: lastColumn.selectedIndex)

            if !columnViews.isEmpty {
                columnViews[columnViews.count - 1].reload(with: items)
            }
        }
    }
    
    func selectItemAtIndex(_ index: Int) {
        guard !columnViews.isEmpty else { return }
        columnViews[0].selectRow(index)
    }
    
    func clearSelection() {
        selectedItem = nil
        for i in 0..<columns.count {
            columns[i].selectedIndex = nil
        }
        for view in columnViews {
            view.deselectAll()
        }
        previewView?.removeFromSuperview()
        previewView = nil
    }
    
    func selectAll() {
        // Not supported in column view
    }
    
    func updateTagIndicators() {}
    func updateTagIndicators(for urls: [URL], tagName: String?) {}
    
    func getCurrentBrowseURL() -> URL {
        // If a directory is selected, paste there
        if let item = selectedItem, item.isDirectory {
            return item.url
        }

        // If a file is selected, return the directory it's in
        if let item = selectedItem, !item.isDirectory {
            return item.url.deletingLastPathComponent()
        }

        // Fallback to current directory state
        return directoryState.currentURL
    }
    
    @objc private func directoryItemsDidChange() {

        // Skip if we're loading a column internally or manually reloading
        guard !isLoadingColumn && !isManualReloading else { return }

        if columns.isEmpty {
            // Initial load
            loadInitialColumn()
        } else {
            // Update current column
            reloadData()
        }
    }
    
    // MARK: - Actions
    
    func showInfo(for item: FileItem) {
        let infoController = InfoWindowController(fileItem: item)
        infoController.showInfoWindow()
    }

    @discardableResult
    func renameItem(_ item: FileItem, to newName: String) -> Bool {
        let newURL = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(at: item.url, to: newURL)

            // Update the column data
            for (columnIndex, column) in columns.enumerated() {
                if let itemIndex = column.items.firstIndex(where: { $0.url == item.url }) {
                    // Update the item in the column
                    if let updatedItem = FileItem(url: newURL) {
                        columns[columnIndex].items[itemIndex] = updatedItem
                        // Re-sort
                        columns[columnIndex].items.sort { item1, item2 in
                            if item1.isDirectory != item2.isDirectory {
                                return item1.isDirectory
                            }
                            return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                        }
                        // Reload the column view
                        if columnIndex < columnViews.count {
                            columnViews[columnIndex].reload(with: columns[columnIndex].items)
                        }
                    }
                    break
                }
            }

            directoryState?.reload()
            return true
        } catch {
            // Show error
            let alert = NSAlert()
            alert.messageText = "Rename Failed"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return false
        }
    }

    func trashItems(_ items: [FileItem]) {

        // Use shared deletion utility
        let trashedURLs = FileDeletionUtils.trashItems(items)
        let deletedURLs = Set(trashedURLs)
        var parentURLs = Set<URL>()
        for item in items {
            parentURLs.insert(item.url.deletingLastPathComponent())
        }


        selectedItem = nil
        selectedItems = []

        // Check if any column is inside a deleted directory
        var columnsToRemove: IndexSet = []
        for (columnIndex, column) in columns.enumerated() {
            if deletedURLs.contains(column.url) {
                columnsToRemove.insert(columnIndex)
            }
        }

        // Remove columns that are inside deleted directories
        for index in columnsToRemove.reversed() {
            columns.remove(at: index)
            if index < columnViews.count {
                columnViews[index].removeFromSuperview()
                columnViews.remove(at: index)
            }
        }

        // Reload each parent column that exists
        for (columnIndex, column) in columns.enumerated() {
            if parentURLs.contains(column.url) {
                // Reload this column from file system
                do {
                    let items = try FileManager.default.contentsOfDirectory(
                        at: column.url,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )
                    let fileItems = items.compactMap { FileItem(url: $0) }.sorted { item1, item2 in
                        if item1.isDirectory != item2.isDirectory {
                            return item1.isDirectory
                        }
                        return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                    }
                    columns[columnIndex] = ColumnData(url: column.url, items: fileItems, selectedIndex: nil)
                    if columnIndex < columnViews.count {
                        columnViews[columnIndex].reload(with: fileItems)
                        columnViews[columnIndex].deselectAll()
                    }
                } catch {
                    // Directory may have been deleted, skip
                }
            }
        }

        // Update directory state to reflect the current column
        if let lastColumn = columns.last {
            directoryState?.load(url: lastColumn.url, addToHistory: false)
        }
    }

    func trashSelected() {
        guard !selectedItems.isEmpty else { return }
        trashItems(selectedItems)
    }
    
    func pasteItems() {
        let clipboard = FileClipboard.shared
        guard clipboard.hasContent() else { return }
        let targetURL = getCurrentBrowseURL()
        let sourceURLs = clipboard.urls
        let isCut = clipboard.isCut


        // Set flag immediately to prevent directoryItemsDidChange from interfering
        isManualReloading = true

        clipboard.transfer(sourceURLs, to: targetURL, move: isCut) { _ in
            // Clear clipboard for cut operations
            if isCut {
                clipboard.clear()
            }

            // Check which columns need to be reloaded
            var columnsToReload: [Int] = []

            // Target column
            for (index, column) in self.columns.enumerated() {
                if column.url == targetURL {
                    columnsToReload.append(index)
                    break
                }
            }

            // Source column (if different from target)
            if isCut {
                let sourceURL = sourceURLs.first?.deletingLastPathComponent()
                if let sourceURL = sourceURL, sourceURL != targetURL {
                    for (index, column) in self.columns.enumerated() {
                        if column.url == sourceURL {
                            columnsToReload.append(index)
                            break
                        }
                    }
                }
            }


            // Reload all needed columns
            Task {
                for colIndex in columnsToReload {
                    guard colIndex < self.columns.count else { continue }
                    let url = self.columns[colIndex].url

                    let showHidden = self.directoryState?.showHiddenFiles ?? false
                    let contents = try? FileManager.default.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
                        options: showHidden ? [] : [.skipsHiddenFiles]
                    )
                    let items = (contents ?? []).compactMap { FileItem(url: $0) }.sorted { item1, item2 in
                        if item1.isDirectory != item2.isDirectory {
                            return item1.isDirectory
                        }
                        return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                    }


                    await MainActor.run {
                        self.columns[colIndex] = ColumnData(url: url, items: items, selectedIndex: self.columns[colIndex].selectedIndex)
                        if colIndex < self.columnViews.count {
                            self.columnViews[colIndex].reload(with: items)
                        }
                    }
                }

                // Reset flag after all columns are reloaded
                await MainActor.run {
                    self.isManualReloading = false
                }
            }
        }
    }

    private func reloadColumn(for url: URL) {
        // Set flag immediately to prevent directoryItemsDidChange from interfering
        isManualReloading = true

        // Find the column matching this URL and reload it
        for (index, column) in columns.enumerated() {
            if column.url == url {
                // Load items for this column
                Task {
                    let showHidden = self.directoryState?.showHiddenFiles ?? false
                    let contents = try? FileManager.default.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
                        options: showHidden ? [] : [.skipsHiddenFiles]
                    )
                    let items = (contents ?? []).compactMap { FileItem(url: $0) }.sorted { item1, item2 in
                        if item1.isDirectory != item2.isDirectory {
                            return item1.isDirectory
                        }
                        return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                    }


                    await MainActor.run {
                        self.columns[index] = ColumnData(url: url, items: items, selectedIndex: self.columns[index].selectedIndex)
                        if index < self.columnViews.count {
                            self.columnViews[index].reload(with: items)
                        }
                        self.isManualReloading = false
                    }
                }
                return
            }
        }
        // Only reset if no column was found
        isManualReloading = false
    }

    // MARK: - Right Click Menu

    private func handleRightClick(at row: Int, in columnIndex: Int) -> NSMenu? {
        guard let dirState = directoryState else { return nil }

        // Post pane activation
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)

        // Check if click is on an item (row >= 0)
        if row >= 0 && row < columns[columnIndex].items.count {
            let item = columns[columnIndex].items[row]
            selectedItem = item
            return buildItemContextMenu(for: item)
        }

        // Background menu
        return buildBackgroundContextMenu(for: getDirectoryForColumn(columnIndex))
    }

    private func getDirectoryForColumn(_ column: Int) -> URL {
        if column == 0 {
            return directoryState.currentURL
        }

        // For column N, get the directory from the selected item in column N-1
        let prevColumn = column - 1
        if let selectedIndex = columns[prevColumn].selectedIndex,
           selectedIndex < columns[prevColumn].items.count {
            let item = columns[prevColumn].items[selectedIndex]
            if item.isDirectory {
                return item.url
            }
        }

        return directoryState.currentURL
    }

    private func buildItemContextMenu(for item: FileItem) -> NSMenu {
        let menu = NSMenu()

        // Open - only for files
        if !item.isDirectory {
            let openItem = NSMenuItem(title: L("menu.open"), action: #selector(handleOpenAction), keyEquivalent: "o")
            openItem.target = self
            openItem.representedObject = item.url
            menu.addItem(openItem)
        } else {
            let openItem = NSMenuItem(title: L("menu.open"), action: nil, keyEquivalent: "o")
            openItem.isEnabled = false
            menu.addItem(openItem)
        }

        // Open in New Tab - only for directories
        if item.isDirectory {
            let openInNewTabItem = NSMenuItem(title: L("menu.openInNewTab"), action: #selector(handleOpenInNewTabAction(_:)), keyEquivalent: "")
            openInNewTabItem.target = self
            openInNewTabItem.representedObject = item.url
            menu.addItem(openInNewTabItem)
        }

        // Quick Look
        let quickLookItem = NSMenuItem(title: L("menu.quickLook"), action: #selector(handleQuickLookAction(_:)), keyEquivalent: " ")
        quickLookItem.keyEquivalentModifierMask = []
        quickLookItem.target = self
        quickLookItem.representedObject = item.url
        menu.addItem(quickLookItem)

        menu.addItem(NSMenuItem.separator())

        // Get Info
        let getInfoItem = NSMenuItem(title: L("menu.getInfo"), action: #selector(handleGetInfoAction(_:)), keyEquivalent: "i")
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = self
        getInfoItem.representedObject = item.url
        menu.addItem(getInfoItem)

        // Rename
        let renameItem = NSMenuItem(title: L("menu.rename"), action: #selector(handleRenameAction), keyEquivalent: "\r")
        renameItem.keyEquivalentModifierMask = []
        renameItem.target = self
        menu.addItem(renameItem)

        menu.addItem(NSMenuItem.separator())

        // Copy
        let copyItem = NSMenuItem(title: L("menu.copy"), action: #selector(handleCopyAction(_:)), keyEquivalent: "c")
        copyItem.target = self
        copyItem.representedObject = item.url
        menu.addItem(copyItem)

        // Cut
        let cutItem = NSMenuItem(title: L("menu.cut"), action: #selector(handleCutAction(_:)), keyEquivalent: "x")
        cutItem.target = self
        cutItem.representedObject = item.url
        menu.addItem(cutItem)

        // Copy Path
        let copyPathItem = NSMenuItem(title: L("menu.copyPath"), action: #selector(handleCopyPathAction(_:)), keyEquivalent: "")
        copyPathItem.target = self
        copyPathItem.representedObject = item.url
        menu.addItem(copyPathItem)

        menu.addItem(NSMenuItem.separator())

        // Trash
        let trashItem = NSMenuItem(title: L("menu.moveToTrash"), action: #selector(handleTrashAction(_:)), keyEquivalent: "")
        trashItem.target = self
        trashItem.representedObject = item.url
        menu.addItem(trashItem)

        return menu
    }

    private func buildBackgroundContextMenu(for targetDirectory: URL) -> NSMenu? {
        guard let directoryState = directoryState else { return nil }
        let clipboard = FileClipboard.shared
        let canPaste = clipboard.hasContent()
        let canMoveHere = clipboard.hasContent() && clipboard.isCut

        return ContextMenuBuilder.buildBackgroundContextMenu(
            directoryState: directoryState,
            newFolderAction: { [weak self] in
                self?.createNewFolder(in: targetDirectory)
            },
            newTextFileAction: { [weak self] in
                self?.createNewTextFile(in: targetDirectory)
            },
            pasteAction: { [weak self] in
                self?.pasteItemsTo(targetDirectory)
            },
            moveHereAction: { [weak self] in
                self?.moveItemsHere(to: targetDirectory)
            },
            openInNewTabAction: { [weak self] in
                guard let self = self else { return }
                NotificationCenter.default.post(name: .openInNewTab, object: self.directoryState, userInfo: ["url": targetDirectory])
            },
            addToSidebarAction: { [weak self] in
                self?.addCurrentFolderToSidebar()
            },
            viewModeAction: { [weak self] mode in
                self?.switchToViewMode(mode)
            },
            toggleHiddenAction: { [weak self] in
                self?.toggleHiddenFiles()
            },
            refreshAction: { [weak self] in
                self?.directoryState?.reload()
            },
            currentViewMode: .columns,
            showHidden: directoryState.showHiddenFiles,
            canPaste: canPaste,
            canMoveHere: canMoveHere
        )
    }

    // MARK: - Menu Actions

    @objc private func handleOpenAction() {
        if let url = selectedItem?.url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func handleOpenInNewTabAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NotificationCenter.default.post(name: .openInNewTab, object: directoryState, userInfo: ["url": url])
        }
    }

    @objc private func handleQuickLookAction(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }

        // Use shared preview panel
        if let qlPanel = QLPreviewPanel.shared() {
            quickLookURLs = [url]
            if qlPanel.isVisible {
                qlPanel.reloadData()
            } else {
                qlPanel.makeKeyAndOrderFront(nil)
            }
        }
    }

    @objc private func handleGetInfoAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL, let item = FileItem(url: url) {
            showInfo(for: item)
        }
    }

    @objc private func handleRenameAction() {
        guard let item = selectedItem else { return }

        // Find which column and row contains this item
        for (columnIndex, column) in columns.enumerated() {
            if let rowIndex = column.items.firstIndex(where: { $0.url == item.url }) {
                columnViews[columnIndex].startEditing(row: rowIndex)
                return
            }
        }
    }

    @objc private func handleCopyAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL, let item = FileItem(url: url) {
            let clipboard = FileClipboard.shared
            clipboard.write([item.url], cut: false)
        }
    }

    @objc private func handleCutAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL, let item = FileItem(url: url) {
            let clipboard = FileClipboard.shared
            clipboard.write([item.url], cut: true)
        }
    }

    @objc private func handleCopyPathAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
    }

    @objc private func handleTrashAction(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            selectedItem = nil
            directoryState?.reload()
        }
    }

    // MARK: - Background Menu Actions

    private func createNewFolder(in directory: URL) {
        guard let newURL = FileCreationUtils.createFolder(
            in: directory,
            pauseWatcherHandler: { [weak self] in self?.directoryState?.pauseWatcher() }
        ) else { return }


        // Find which column matches this directory
        if let columnIndex = columns.firstIndex(where: { $0.url == directory }) {
            // Optimistically add the new folder to the column's items
            if let newFolderItem = FileItem(url: newURL) {
                columns[columnIndex].items.append(newFolderItem)
                // Re-sort
                columns[columnIndex].items.sort { item1, item2 in
                    if item1.isDirectory != item2.isDirectory {
                        return item1.isDirectory
                    }
                    return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                }

                // Update the column view
                if columnIndex < columnViews.count {
                    columnViews[columnIndex].reload(with: columns[columnIndex].items)

                    // Select the new folder without navigation
                    if let index = columns[columnIndex].items.firstIndex(where: { $0.url == newURL }) {
                        columnViews[columnIndex].selectRowWithoutNavigation(index)
                        selectedItems = [newFolderItem]
                        selectedItem = newFolderItem

                        // Start editing the name
                        let colIndex = columnIndex
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            self.columnViews[colIndex].startEditing(row: index)
                        }
                    }
                }
            }
        }
    }

    private func createNewTextFile(in directory: URL) {
        guard let newURL = FileCreationUtils.createTextFile(
            in: directory,
            pauseWatcherHandler: { [weak self] in self?.directoryState?.pauseWatcher() }
        ) else { return }


        // Find which column matches this directory
        if let columnIndex = columns.firstIndex(where: { $0.url == directory }) {
            // Optimistically add the new file to the column's items
            if let newFileItem = FileItem(url: newURL) {
                columns[columnIndex].items.append(newFileItem)
                // Re-sort
                columns[columnIndex].items.sort { item1, item2 in
                    if item1.isDirectory != item2.isDirectory {
                        return item1.isDirectory
                    }
                    return item1.name.localizedStandardCompare(item2.name) == .orderedAscending
                }

                // Update the column view
                if columnIndex < columnViews.count {
                    columnViews[columnIndex].reload(with: columns[columnIndex].items)

                    // Select the new file without navigation
                    if let index = columns[columnIndex].items.firstIndex(where: { $0.url == newURL }) {
                        columnViews[columnIndex].selectRowWithoutNavigation(index)
                        selectedItems = [newFileItem]
                        selectedItem = newFileItem

                        // Start editing the name
                        let colIndex = columnIndex
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            self.columnViews[colIndex].startEditing(row: index)
                        }
                    }
                }
            }
        }
    }

    private func pasteItemsTo(_ directory: URL) {
        let clipboard = FileClipboard.shared
        guard clipboard.hasContent() else { return }
        let isCut = clipboard.isCut
        let sourceURLs = clipboard.urls
        clipboard.transfer(sourceURLs, to: directory, move: isCut) { _ in
            // Clear clipboard after successful transfer
            clipboard.clear()
            self.directoryState?.reload()
            // Notify other views to refresh
            NotificationCenter.default.post(name: .fileSystemDidChange, object: nil)
        }
    }

    private func moveItemsHere(to directory: URL) {
        let clipboard = FileClipboard.shared
        guard clipboard.hasContent() && clipboard.isCut else { return }
        let sourceURLs = clipboard.urls
        clipboard.transfer(sourceURLs, to: directory, move: true) { _ in
            clipboard.clear()
            self.directoryState?.reload()
            NotificationCenter.default.post(name: .fileSystemDidChange, object: nil)
        }
    }

    private func addCurrentFolderToSidebar() {
        // TODO: Implement
    }

    private func switchToViewMode(_ mode: ViewMode) {
        SettingsManager.shared.viewMode = mode
        NotificationCenter.default.post(name: .globalViewModeDidChange, object: nil)
    }

    private func toggleHiddenFiles() {
        directoryState.showHiddenFiles.toggle()
    }

    // MARK: - Quick Look

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                panel.dataSource = self
            }
        } else {
            DispatchQueue.main.sync {
                panel.dataSource = self
            }
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                panel.dataSource = nil
            }
        } else {
            DispatchQueue.main.sync {
                panel.dataSource = nil
            }
        }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                !quickLookURLs.isEmpty
            }
        } else {
            return DispatchQueue.main.sync {
                !quickLookURLs.isEmpty
            }
        }
    }

    // QLPreviewPanelDataSource
    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                quickLookURLs.count
            }
        } else {
            return DispatchQueue.main.sync {
                quickLookURLs.count
            }
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                guard index < quickLookURLs.count else { return nil }
                return quickLookURLs[index] as QLPreviewItem
            }
        } else {
            let url = DispatchQueue.main.sync {
                guard index < quickLookURLs.count else { return nil as URL? }
                return quickLookURLs[index]
            }
            return url.map { $0 as QLPreviewItem }
        }
    }
}

// MARK: - Column Cell View

/// Custom cell view that prevents automatic editing by NSTableView.
/// Does NOT set the textField property, so NSTableView won't try to edit it.
class ColumnCellView: NSTableCellView {
    let nameLabel: NSTextField
    let iconView: NSImageView
    private(set) var editField: NSTextField?
    var onEditComplete: ((String) -> Bool)?
    private var isEditing: Bool = false

    override init(frame frameRect: NSRect) {
        // Create icon
        iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Create label (NOT editable by default)
        nameLabel = NSTextField()
        nameLabel.isEditable = false
        nameLabel.isBordered = false
        nameLabel.drawsBackground = false
        nameLabel.font = NSFont.systemFont(ofSize: 12)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        super.init(frame: frameRect)

        addSubview(iconView)
        addSubview(nameLabel)

        // DO NOT set self.textField - this prevents NSTableView from auto-editing
        // self.textField = nameLabel  // <-- We intentionally do NOT do this

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Start inline editing
    func beginEditing() {
        guard !isEditing else { return }
        isEditing = true

        // Create edit field if needed
        if editField == nil {
            let field = NSTextField()
            field.isEditable = true
            field.isBordered = true
            field.bezelStyle = .roundedBezel
            field.drawsBackground = true
            field.font = nameLabel.font
            field.lineBreakMode = .byTruncatingMiddle
            field.translatesAutoresizingMaskIntoConstraints = false
            addSubview(field)

            // Match the nameLabel's constraints exactly
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                field.topAnchor.constraint(equalTo: nameLabel.topAnchor),
                field.bottomAnchor.constraint(equalTo: nameLabel.bottomAnchor),
                field.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor)
            ])
            editField = field
            field.delegate = self
        }

        guard let editField = editField else { return }

        // Hide label, show edit field
        nameLabel.isHidden = true
        editField.isHidden = false
        editField.stringValue = nameLabel.stringValue
        window?.makeFirstResponder(editField)

        // Select filename without extension (like Finder)
        if let editor = editField.currentEditor() {
            let name = nameLabel.stringValue
            if let dotRange = name.range(of: ".", options: .backwards) {
                // File has extension - select only the name part
                let nameOnly = String(name[..<dotRange.lowerBound])
                let selectRange = NSRange(location: 0, length: nameOnly.count)
                editor.selectedRange = selectRange
            } else {
                // No extension - select all
                editor.selectAll(nil)
            }
        }
    }

    /// End inline editing
    @discardableResult
    func endEditing(accept: Bool) -> Bool {
        guard isEditing, let editField = editField else { return false }
        isEditing = false

        let newName = editField.stringValue
        let oldName = nameLabel.stringValue

        // Hide edit field, show label
        editField.isHidden = true
        nameLabel.isHidden = false

        // Resign first responder
        if window?.firstResponder == editField.currentEditor() {
            window?.makeFirstResponder(nil)
        }

        if accept && !newName.isEmpty && newName != oldName {
            nameLabel.stringValue = newName
            if let success = onEditComplete?(newName), !success {
                // Rename failed, restore original name
                nameLabel.stringValue = oldName
            }
        }

        return true
    }
}

extension ColumnCellView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        // Only process if we're editing
        guard isEditing else { return }
        endEditing(accept: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            // Esc key - cancel editing
            endEditing(accept: false)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            // Enter key - accept editing
            endEditing(accept: true)
            return true
        }
        return false
    }
}

// MARK: - Column Inner Table View (handles keyboard events)

class ColumnInnerTableView: NSTableView {
    var onEnterKeyPressed: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // Enter key (keyCode 36) - trigger rename (ignore caps lock and other device flags)
        let relevantModifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 36 && relevantModifiers.isEmpty {
            onEnterKeyPressed?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Column Table View

class ColumnTableView: NSView {

    private var scrollView: NSScrollView!
    private var tableView: ColumnInnerTableView!
    private var items: [FileItem]
    private var onSelect: ([FileItem]) -> Void
    private var onDoubleClick: (FileItem) -> Void
    var onRightClick: ((Int) -> NSMenu?)?
    var onRename: ((FileItem, String) -> Bool)?

    init(items: [FileItem], selectedIndex: Int?, onSelect: @escaping ([FileItem]) -> Void, onDoubleClick: @escaping (FileItem) -> Void) {
        self.items = items
        self.onSelect = onSelect
        self.onDoubleClick = onDoubleClick
        super.init(frame: .zero)

        setupView()
        if let index = selectedIndex {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupView() {
        wantsLayer = true

        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.controlBackgroundColor

        tableView = ColumnInnerTableView()
        tableView.style = .plain
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = NSColor.controlBackgroundColor
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.target = self
        tableView.action = #selector(tableViewAction)
        tableView.doubleAction = #selector(tableViewDoubleAction)
        tableView.onEnterKeyPressed = { [weak self] in
            guard let self = self else { return }
            // Only allow rename when single item selected
            let selectedRows = self.tableView.selectedRowIndexes
            if selectedRows.count == 1, let row = selectedRows.first, row >= 0 && row < self.items.count {
                self.startEditing(row: row)
            }
        }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.title = ""
        tableView.addTableColumn(column)

        // Hide the header view
        tableView.headerView = nil

        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    @objc private func tableViewAction() {
        let selectedRows = tableView.selectedRowIndexes
        let selectedItems = selectedRows.compactMap { $0 >= 0 && $0 < items.count ? items[$0] : nil }
        guard !selectedItems.isEmpty else { return }
        onSelect(selectedItems)
    }

    @objc private func tableViewDoubleAction() {
        let row = tableView.clickedRow
        guard row >= 0, row < items.count else { return }
        onDoubleClick(items[row])
    }

    func reload(with newItems: [FileItem]) {
        items = newItems
        tableView.reloadData()
    }

    func selectRow(_ row: Int) {
        guard row >= 0, row < items.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        onSelect([items[row]])
    }

    func selectRowWithoutNavigation(_ row: Int) {
        guard row >= 0, row < items.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        // Don't call onSelect - just update UI
    }

    func deselectAll() {
        tableView.deselectAll(nil)
    }

    var selectedRow: Int {
        return tableView.selectedRow
    }

    var selectedRowIndexes: IndexSet {
        return tableView.selectedRowIndexes
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        // Check if click is on a row
        let pointInTable = convert(point, to: tableView)
        let row = tableView.row(at: pointInTable)

        var clickedRow = -1
        if row >= 0 && row < items.count {
            // Select the row first (if not already selected)
            if !tableView.selectedRowIndexes.contains(row) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                onSelect([items[row]])
            }
            clickedRow = row
        }

        // Show menu (pass row, -1 means background)
        if let menu = onRightClick?(clickedRow) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    func startEditing(row: Int) {
        guard row >= 0 && row < items.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        // Get the cell view and begin inline editing
        if let cellView = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ColumnCellView {
            cellView.beginEditing()
        }
    }
}

// MARK: - Table View Data Source & Delegate

extension ColumnTableView: NSTableViewDataSource, NSTableViewDelegate {
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        return items.count
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]

        // Use identifier for cell reuse
        let cellIdentifier = NSUserInterfaceItemIdentifier("FileCell")
        var cellView: ColumnCellView

        if let reusedView = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? ColumnCellView {
            cellView = reusedView
            // Reset state
            cellView.editField?.isHidden = true
            cellView.nameLabel.isHidden = false
        } else {
            cellView = ColumnCellView()
            cellView.identifier = cellIdentifier
        }

        // Set up edit completion handler
        let rowIndex = row
        cellView.onEditComplete = { [weak self] newName -> Bool in
            guard let self = self else { return false }
            if rowIndex >= 0 && rowIndex < self.items.count {
                let item = self.items[rowIndex]
                if newName != item.name {
                    return self.onRename?(item, newName) ?? false
                }
            }
            return true
        }

        // Update content
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.size = NSSize(width: 16, height: 16)
        cellView.iconView.image = icon
        cellView.nameLabel.stringValue = item.name

        // Remove existing chevron if any
        cellView.subviews.filter { $0 is NSImageView && $0 != cellView.iconView }.forEach { $0.removeFromSuperview() }

        // Chevron for directories
        if item.isDirectory {
            let chevron = NSImageView()
            chevron.translatesAutoresizingMaskIntoConstraints = false
            chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
            chevron.contentTintColor = NSColor.secondaryLabelColor
            cellView.addSubview(chevron)

            NSLayoutConstraint.activate([
                chevron.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
                chevron.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -8),
                chevron.widthAnchor.constraint(equalToConstant: 12),
                chevron.heightAnchor.constraint(equalToConstant: 12)
            ])
        }

        return cellView
    }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        return ColumnRowView()
    }

    func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool {
        // Always return false - editing is handled by ColumnCellView.beginEditing()
        return false
    }
}

// MARK: - Column Row View

class ColumnRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        if selectionHighlightStyle != .none {
            let selectionRect = bounds.insetBy(dx: 2, dy: 0)
            NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
            let path = NSBezierPath(roundedRect: selectionRect, xRadius: 4, yRadius: 4)
            path.fill()
        }
    }
}

// MARK: - Column Preview View

class ColumnPreviewView: NSView {

    private var currentFileItem: FileItem?
    private var imageView: NSImageView!
    private var textView: NSScrollView!
    private var textContent: NSTextView!
    private var iconView: NSImageView!
    private var detailsStack: NSStackView!

    init() {
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Preview area
        let previewContainer = NSView()
        previewContainer.wantsLayer = true
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(previewContainer)

        NSLayoutConstraint.activate([
            previewContainer.heightAnchor.constraint(equalTo: stack.heightAnchor, multiplier: 0.6),
            previewContainer.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ])

        // Image preview
        imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true
        previewContainer.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(greaterThanOrEqualTo: previewContainer.topAnchor, constant: 12),
            imageView.leadingAnchor.constraint(greaterThanOrEqualTo: previewContainer.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(lessThanOrEqualTo: previewContainer.trailingAnchor, constant: -12),
            imageView.bottomAnchor.constraint(lessThanOrEqualTo: previewContainer.bottomAnchor, constant: -12),
            imageView.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            imageView.widthAnchor.constraint(lessThanOrEqualToConstant: 200),
            imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 200)
        ])

        // Text preview
        textView = NSScrollView()
        textView.hasVerticalScroller = false
        textView.borderType = .noBorder
        textView.drawsBackground = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isHidden = true
        previewContainer.addSubview(textView)

        textContent = NSTextView()
        textContent.isEditable = false
        textContent.isSelectable = true
        textContent.font = NSFont.systemFont(ofSize: 11)
        textContent.textContainerInset = NSSize(width: 8, height: 8)
        textContent.drawsBackground = false
        textView.documentView = textContent

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 8),
            textView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 8),
            textView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -8),
            textView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -8)
        ])

        // Icon preview (fallback)
        iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.isHidden = true
        previewContainer.addSubview(iconView)

        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 128),
            iconView.heightAnchor.constraint(equalToConstant: 128)
        ])

        // Separator
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(separator)

        NSLayoutConstraint.activate([
            separator.heightAnchor.constraint(equalToConstant: 1),
            separator.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ])

        // Details
        let detailsContainer = NSView()
        detailsContainer.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(detailsContainer)

        detailsStack = NSStackView()
        detailsStack.orientation = .vertical
        detailsStack.alignment = .leading
        detailsStack.spacing = 2
        detailsStack.translatesAutoresizingMaskIntoConstraints = false
        detailsContainer.addSubview(detailsStack)

        NSLayoutConstraint.activate([
            detailsStack.topAnchor.constraint(equalTo: detailsContainer.topAnchor, constant: 12),
            detailsStack.leadingAnchor.constraint(equalTo: detailsContainer.leadingAnchor, constant: 12),
            detailsStack.trailingAnchor.constraint(equalTo: detailsContainer.trailingAnchor, constant: -12),
            detailsStack.bottomAnchor.constraint(equalTo: detailsContainer.bottomAnchor, constant: -12)
        ])
    }

    func update(with item: FileItem?) {
        currentFileItem = item

        imageView.isHidden = true
        textView.isHidden = true
        iconView.isHidden = true

        guard let item = item else { return }

        let ext = item.url.pathExtension.lowercased()
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "ico"]

        if imageExtensions.contains(ext) {
            imageView.isHidden = false
            if let image = NSImage(contentsOf: item.url) {
                imageView.image = image
            } else {
                imageView.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
        } else if ["mp4", "mov", "avi", "mkv", "m4v"].contains(ext) {
            imageView.isHidden = false
            let asset = AVAsset(url: item.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            Task.detached {
                do {
                    let cgImage = try generator.copyCGImage(at: .zero, actualTime: nil)
                    await MainActor.run {
                        self.imageView.image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                    }
                } catch {
                    await MainActor.run {
                        self.imageView.image = NSImage(systemSymbolName: "video", accessibilityDescription: nil)
                    }
                }
            }
        } else if ["txt", "md", "json", "xml", "swift", "py", "js", "ts", "css", "html"].contains(ext) {
            if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe),
               let text = String(data: data.prefix(50000), encoding: .utf8),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textView.isHidden = false
                textContent.string = text
            } else {
                iconView.isHidden = false
                let config = NSImage.SymbolConfiguration(pointSize: 64, weight: .regular)
                let docImage = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config)
                iconView.image = docImage
            }
        } else {
            iconView.isHidden = false
            let icon = NSWorkspace.shared.icon(forFile: item.url.path)
            iconView.image = IconRenderer.bitmap(icon, pixels: 256)
        }

        updateDetails(for: item)
    }

    private func updateDetails(for item: FileItem) {
        detailsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let attrs = try? FileManager.default.attributesOfItem(atPath: item.url.path)
        let size = attrs?[.size] as? Int64 ?? 0
        let created = attrs?[.creationDate] as? Date
        let modified = attrs?[.modificationDate] as? Date

        addDetail(label: "Name", value: item.name)
        addDetail(label: "Size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        if let created = created {
            addDetail(label: "Created", value: formatDate(created))
        }
        if let modified = modified {
            addDetail(label: "Modified", value: formatDate(modified))
        }
    }

    private func addDetail(label: String, value: String) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        labelField.textColor = NSColor.tertiaryLabelColor
        row.addArrangedSubview(labelField)

        let valueField = NSTextField(labelWithString: value)
        valueField.font = NSFont.systemFont(ofSize: 10)
        valueField.textColor = NSColor.tertiaryLabelColor
        row.addArrangedSubview(valueField)

        detailsStack.addArrangedSubview(row)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}