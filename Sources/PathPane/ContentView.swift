// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Content View Controller

class ContentViewController: NSViewController {
    
    // MARK: - Properties

    let directoryState: DirectoryState
    private let settings = SettingsManager.shared

    var fileListViewController: FileListViewController?
    var iconGridViewController: IconGridViewController?
    var galleryViewController: GalleryViewController?
    var columnViewController: ColumnViewController?
    
    var currentViewMode: ViewMode { _currentViewMode }
    private var _currentViewMode: ViewMode = .list
    private var usesCustomViewMode: Bool = false
    
    private var iconSize: Double = 64
    
    // MARK: - UI Elements

    private var containerView: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    // Search scope tab
    private lazy var searchScopeContainer: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        return view
    }()
    
    private lazy var searchScopeSegment: NSSegmentedControl = {
        let seg = NSSegmentedControl(labels: ["Current Directory", "Entire Disk"], trackingMode: .selectOne, target: self, action: #selector(searchScopeChanged(_:)))
        seg.translatesAutoresizingMaskIntoConstraints = false
        seg.selectedSegment = 0
        seg.controlSize = .small
        return seg
    }()
    
    private var searchScopeContainerBottomConstraint: NSLayoutConstraint?

    // Trash info bar
    private lazy var trashInfoBar: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        view.wantsLayer = true
        return view
    }()

    private lazy var trashLabel: NSTextField = {
        let field = NSTextField(labelWithString: "Trash")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = .systemFont(ofSize: 13, weight: .semibold)
        return field
    }()

    private lazy var emptyTrashButton: NSButton = {
        let button = NSButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.title = "Empty"
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.target = self
        button.action = #selector(emptyTrashClicked(_:))
        return button
    }()

    private var trashInfoBarBottomConstraint: NSLayoutConstraint?
    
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
        setupSubviews()
        setupConstraints()

        // Check if directory has custom view mode
        let currentPath = directoryState.currentURL.path
        if let customMode = settings.viewMode(for: currentPath) {
            _currentViewMode = customMode
            usesCustomViewMode = true
        } else {
            _currentViewMode = settings.viewMode
            usesCustomViewMode = false
        }
        // Force create the initial view
        switchToViewMode(currentViewMode, force: true)

        // Observe directory changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: directoryState
        )

        // Observe directory URL changes to load custom view mode
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryURLDidChange),
            name: .directoryStateURLDidChange,
            object: directoryState
        )

        // Observe global view mode changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(globalViewModeDidChange(_:)),
            name: .globalViewModeDidChange,
            object: nil
        )
        
        // If DirectoryState already has items, load them immediately
        // (notification may have been sent before we started observing)
        if !directoryState.filteredItems.isEmpty {
            reloadCurrentView()
        }
    }
    
    // MARK: - Setup

    private func setupSubviews() {
        // Add search scope container at top
        view.addSubview(searchScopeContainer)
        searchScopeContainer.addSubview(searchScopeSegment)

        // Add trash info bar
        view.addSubview(trashInfoBar)
        trashInfoBar.addSubview(trashLabel)
        trashInfoBar.addSubview(emptyTrashButton)

        // Add container for file views
        view.addSubview(containerView)
    }

    private func setupConstraints() {
        searchScopeContainerBottomConstraint = containerView.topAnchor.constraint(equalTo: view.topAnchor)
        trashInfoBarBottomConstraint = containerView.topAnchor.constraint(equalTo: view.topAnchor)

        NSLayoutConstraint.activate([
            // Search scope container
            searchScopeContainer.topAnchor.constraint(equalTo: view.topAnchor),
            searchScopeContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchScopeContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchScopeContainer.heightAnchor.constraint(equalToConstant: 32),

            searchScopeSegment.centerXAnchor.constraint(equalTo: searchScopeContainer.centerXAnchor),
            searchScopeSegment.centerYAnchor.constraint(equalTo: searchScopeContainer.centerYAnchor),
            searchScopeSegment.widthAnchor.constraint(equalToConstant: 200),

            // Trash info bar
            trashInfoBar.topAnchor.constraint(equalTo: view.topAnchor),
            trashInfoBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            trashInfoBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            trashInfoBar.heightAnchor.constraint(equalToConstant: 36),

            trashLabel.leadingAnchor.constraint(equalTo: trashInfoBar.leadingAnchor, constant: 12),
            trashLabel.centerYAnchor.constraint(equalTo: trashInfoBar.centerYAnchor),

            emptyTrashButton.trailingAnchor.constraint(equalTo: trashInfoBar.trailingAnchor, constant: -12),
            emptyTrashButton.centerYAnchor.constraint(equalTo: trashInfoBar.centerYAnchor),

            // Container
            searchScopeContainerBottomConstraint!,
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    // MARK: - Search Scope

    func updateSearchMode(isSearching: Bool) {
        if isSearching {
            searchScopeContainer.isHidden = false
            searchScopeContainerBottomConstraint?.constant = 32
        } else {
            searchScopeContainer.isHidden = true
            searchScopeContainerBottomConstraint?.constant = 0
        }
        view.layoutSubtreeIfNeeded()
    }

    @objc private func searchScopeChanged(_ sender: NSSegmentedControl) {
        let newScope: SearchScope = sender.selectedSegment == 0 ? .currentDirectory : .entireDisk
        directoryState.searchScope = newScope
        
        // Notify to re-run search
        NotificationCenter.default.post(name: .searchScopeDidChange, object: nil)
    }
    
    func setSearchScope(_ scope: SearchScope) {
        searchScopeSegment.selectedSegment = scope == .currentDirectory ? 0 : 1
    }

    // MARK: - Trash Info Bar

    private func updateTrashInfoBar() {
        let isTrash = directoryState.isTrashDirectory
        trashInfoBar.isHidden = !isTrash

        if isTrash {
            // Ensure trash info bar is above other content
            searchScopeContainer.isHidden = true
            searchScopeContainerBottomConstraint?.constant = 36
        } else {
            searchScopeContainerBottomConstraint?.constant = 0
        }
        view.layoutSubtreeIfNeeded()
    }

    @objc private func emptyTrashClicked(_ sender: NSButton) {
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
    
    // MARK: - View Mode Switching

    func switchToViewMode(_ mode: ViewMode, force: Bool = false) {
        // Skip if mode hasn't changed and not forcing
        if mode == _currentViewMode && !force {
            return
        }

        _currentViewMode = mode

        // Save custom view mode if different from global default
        let currentPath = directoryState.currentURL.path
        if mode != settings.viewMode {
            settings.setViewMode(mode, for: currentPath)
            usesCustomViewMode = true
        } else if usesCustomViewMode {
            // User switched back to default, remove custom setting
            settings.removeViewMode(for: currentPath)
            usesCustomViewMode = false
        }

        // Remove current view
        containerView.subviews.forEach { $0.removeFromSuperview() }
        children.forEach { $0.removeFromParent() }

        // Create and add appropriate view controller
        switch mode {
        case .icon:
            let iconVC = IconGridViewController(directoryState: directoryState)
            iconVC.iconSize = iconSize
            addChild(iconVC)
            containerView.addSubview(iconVC.view)
            iconVC.view.frame = containerView.bounds
            iconVC.view.autoresizingMask = [.width, .height]
            self.iconGridViewController = iconVC

        case .list:
            let listVC = FileListViewController(directoryState: directoryState)
            addChild(listVC)
            containerView.addSubview(listVC.view)
            listVC.view.frame = containerView.bounds
            listVC.view.autoresizingMask = [.width, .height]
            self.fileListViewController = listVC

        case .columns:
            let columnVC = ColumnViewController(directoryState: directoryState)
            addChild(columnVC)
            containerView.addSubview(columnVC.view)
            columnVC.view.frame = containerView.bounds
            columnVC.view.autoresizingMask = [.width, .height]
            self.columnViewController = columnVC
            // Ensure data is loaded if already available
            if !directoryState.filteredItems.isEmpty {
                columnVC.reloadData()
            }

        case .gallery:
            let galleryVC = GalleryViewController(directoryState: directoryState)
            addChild(galleryVC)
            containerView.addSubview(galleryVC.view)
            galleryVC.view.frame = containerView.bounds
            galleryVC.view.autoresizingMask = [.width, .height]
            self.galleryViewController = galleryVC
        }

        // Reset selection count in status bar after switching view mode
        NotificationCenter.default.post(
            name: .selectionDidChange,
            object: nil,
            userInfo: ["count": 0]
        )
    }
    
    // MARK: - Public Methods

    func updatePathBar() {
        // Path bar is handled by MainWindowController
    }

    func activatePathBarForEditing() {
        // Activate breadcrumb editing in parent
    }

    func activateSearch() {
        // Focus search field in toolbar
    }
    
    func activateBreadcrumbEditing() {
        // Activate breadcrumb editing
    }
    
    // MARK: - New Actions
    
    func performSearch(query: String) {
        // Filter items by query
        directoryState.searchQuery = query
        directoryState.reload()
    }
    
    func setIconSize(_ size: Double) {
        iconSize = size
        iconGridViewController?.iconSize = size
        iconGridViewController?.reloadData()
    }
    
    func openSelected() {
        guard let selected = getSelectedItems().first else { return }
        if selected.isDirectory {
            // Navigate to directory
            directoryState.load(url: selected.url) { _ in
                DispatchQueue.main.async {
                    self.reloadCurrentView()
                }
            }
        } else if selected.fileExtension.lowercased() == "zip" {
            // Extract zip in place
            extractZip(at: selected.url)
        } else {
            // Open file
            NSWorkspace.shared.open(selected.url)
        }
    }
    
    private func extractZip(at zipURL: URL) {
        let directory = zipURL.deletingLastPathComponent()
        let archiveName = zipURL.deletingPathExtension().lastPathComponent
        let destDir = directory.appendingPathComponent(archiveName)
        
        // Ensure unique destination
        var finalDestDir = destDir
        var counter = 1
        while FileManager.default.fileExists(atPath: finalDestDir.path) {
            finalDestDir = directory.appendingPathComponent("\(archiveName) \(counter)")
            counter += 1
        }
        
        Task {
            do {
                try await unzipFile(at: zipURL, to: finalDestDir)
                await MainActor.run {
                    directoryState.reload()
                    // Navigate into extracted directory
                    directoryState.load(url: finalDestDir) { _ in
                        DispatchQueue.main.async {
                            self.reloadCurrentView()
                        }
                    }
                }
            } catch {
                print("Error extracting zip: \(error)")
            }
        }
    }
    
    private func unzipFile(at zipURL: URL, to destURL: URL) async throws {
        // Create destination directory first
        try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: true)
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        // -x extract, -k zip format, extract to destination
        process.arguments = ["-x", "-k", zipURL.path, destURL.path]
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            throw NSError(domain: "UnzipError", code: Int(process.terminationStatus), userInfo: nil)
        }
    }
    
    func renameSelected() {
        // Start inline rename
        fileListViewController?.startRenamingSelected()
        iconGridViewController?.startRenamingSelected()
        galleryViewController?.startRenamingSelected()
    }
    
    func duplicateSelected() {
        let selectedItems = getSelectedItems()
        for item in selectedItems {
            // Add " copy" before the extension
            let name = item.name
            let nameWithoutExt = name.contains(".") ? String(name.dropLast(item.fileExtension.count + 1)) : name
            let ext = item.fileExtension.isEmpty ? "" : "." + item.fileExtension
            let newName = "\(nameWithoutExt) copy\(ext)"
            let destURL = item.url.deletingLastPathComponent().appendingPathComponent(newName)
            
            // Ensure unique name
            var finalURL = destURL
            var counter = 1
            while FileManager.default.fileExists(atPath: finalURL.path) {
                let newNameWithCounter = "\(nameWithoutExt) copy \(counter)\(ext)"
                finalURL = item.url.deletingLastPathComponent().appendingPathComponent(newNameWithCounter)
                counter += 1
            }
            
            do {
                try FileManager.default.copyItem(at: item.url, to: finalURL)
            } catch {
                print("Error duplicating: \(error)")
            }
        }
        directoryState.reload()
    }
    
    func showInfo() {
        guard let item = getSelectedItems().first else { return }
        let infoController = InfoWindowController(fileItem: item)
        infoController.showInfoWindow()
    }
    
    func createNewFolder(in directory: URL? = nil) {
        let baseURL = directory ?? directoryState.currentURL
        guard let folderURL = FileCreationUtils.createFolder(
            in: baseURL,
            pauseWatcherHandler: { [weak self] in self?.directoryState.pauseWatcher() }
        ) else { return }

        setPendingSelectAndEdit(url: folderURL)
        // Optimistically add the new folder to the list
        if let newFolderItem = FileItem(url: folderURL) {
            directoryState.addItemOptimistically(newFolderItem)
            // Trigger immediate reloadData to handle pending select and edit
            reloadCurrentView()
        } else {
            directoryState.reload()
        }
    }

    func createNewTextFile(in directory: URL? = nil) {
        let baseURL = directory ?? directoryState.currentURL
        guard let fileURL = FileCreationUtils.createTextFile(
            in: baseURL,
            pauseWatcherHandler: { [weak self] in self?.directoryState.pauseWatcher() }
        ) else { return }

        setPendingSelectAndEdit(url: fileURL)
        // Optimistically add the new file to the list
        if let newFileItem = FileItem(url: fileURL) {
            directoryState.addItemOptimistically(newFileItem)
            // Trigger immediate reloadData to handle pending select and edit
            reloadCurrentView()
        } else {
            directoryState.reload()
        }
    }

    private func setPendingSelectAndEdit(url: URL) {
        switch currentViewMode {
        case .icon:
            iconGridViewController?.pendingSelectAndEditURL = url
        case .list:
            fileListViewController?.pendingSelectAndEditURL = url
        case .columns:
            columnViewController?.pendingSelectAndEditURL = url
        case .gallery:
            galleryViewController?.pendingSelectAndEditURL = url
        }
    }

    func trashSelected() {
        // Delegate to the appropriate view controller
        switch currentViewMode {
        case .columns:
            columnViewController?.trashSelected()
        case .icon:
            iconGridViewController?.trashSelected()
        case .list:
            fileListViewController?.trashSelected()
        case .gallery:
            galleryViewController?.trashSelected()
        }
    }
    
    func applyTag(_ tag: String) {
        let selectedItems = getSelectedItems()
        
        // Get URLs for update
        let urls = selectedItems.map { $0.url }
        
        // Immediately update UI (optimistically) before blocking operation
        switch currentViewMode {
        case .icon:
            iconGridViewController?.updateTagIndicators(for: urls, tagName: tag)
        case .list:
            fileListViewController?.updateTagIndicators(for: urls, tagName: tag)
        case .gallery:
            galleryViewController?.updateTagIndicators(for: urls, tagName: tag)
        case .columns:
            columnViewController?.updateTagIndicators(for: urls, tagName: tag)
        }
        
        // Perform tag operation in background to avoid blocking main thread
        DispatchQueue.global(qos: .userInitiated).async {
            for item in selectedItems {
                _ = TagManager.shared.applyTag(tag, to: item.url)
            }
        }
    }
    
    func clearTags() {
        let selectedItems = getSelectedItems()
        
        // Get URLs for update
        let urls = selectedItems.map { $0.url }
        
        // Immediately clear tag indicators in current view (optimistically)
        switch currentViewMode {
        case .icon:
            iconGridViewController?.updateTagIndicators(for: urls, tagName: nil)
        case .list:
            fileListViewController?.updateTagIndicators(for: urls, tagName: nil)
        case .gallery:
            galleryViewController?.updateTagIndicators(for: urls, tagName: nil)
        case .columns:
            columnViewController?.updateTagIndicators(for: urls, tagName: nil)
        }
        
        // Perform tag operation in background to avoid blocking main thread
        DispatchQueue.global(qos: .userInitiated).async {
            for item in selectedItems {
                _ = TagManager.shared.removeTags(from: item.url)
            }
        }
    }
    
    func getSelectedItems() -> [FileItem] {
        if let listVC = fileListViewController {
            let selected = listVC.selectedItems
            if !selected.isEmpty {
                return selected
            }
        }
        if let iconVC = iconGridViewController, let selected = iconVC.selectedItems, !selected.isEmpty {
            return selected
        }
        if let galleryVC = galleryViewController {
            let selected = galleryVC.selectedItems
            if !selected.isEmpty {
                return selected
            }
        }
        if let columnVC = columnViewController {
            let selected = columnVC.selectedItems
            if !selected.isEmpty {
                return selected
            }
        }
        return []
    }

    /// Get the current browse URL - for Column View this is the selected directory
    /// For other views, this is the current directory
    func getCurrentBrowseURL() -> URL {
        // For Column View, get the directory of the selected item or the last column
        if let columnVC = columnViewController, _currentViewMode == .columns {
            return columnVC.getCurrentBrowseURL()
        }
        return directoryState.currentURL
    }
    
    func clearSelection() {
        switch currentViewMode {
        case .icon:
            iconGridViewController?.clearSelection()
        case .list:
            fileListViewController?.clearSelection()
        case .columns:
            columnViewController?.clearSelection()
        case .gallery:
            galleryViewController?.clearSelection()
        }
    }

    func selectAll() {
        switch currentViewMode {
        case .icon:
            iconGridViewController?.selectAll()
        case .list:
            fileListViewController?.selectAll()
        case .columns:
            columnViewController?.selectAll()
        case .gallery:
            galleryViewController?.selectAll()
        }
    }

    /// Get all items in the current directory
    func getAllItems() -> [FileItem] {
        return directoryState.filteredItems
    }

    /// Get the index of the first selected item in the directory
    func getSelectedIndex() -> Int? {
        let items = directoryState.filteredItems
        let selected = getSelectedItems()
        guard let firstSelected = selected.first else {
            return nil
        }
        let index = items.firstIndex { $0.url == firstSelected.url }
        return index
    }

    /// Get the target index for arrow key navigation
    /// - Parameters:
    ///   - keyCode: The arrow key code (123=Left, 124=Right, 125=Down, 126=Up)
    /// - Returns: The target index, or nil if no navigation possible
    func getNavigationIndex(forKeyCode keyCode: UInt16) -> Int? {
        let items = directoryState.filteredItems
        guard !items.isEmpty else { return nil }
        let currentIndex = getSelectedIndex()

        // If no item is selected, select the first item (index 0)
        if currentIndex == nil {
            return 0
        }

        let resolvedIndex = currentIndex ?? 0

        switch currentViewMode {
        case .list, .columns:
            // List and column view: Up/Down navigate, Left/Right not used
            switch keyCode {
            case 126: // Up
                let target = max(0, resolvedIndex - 1)
                return target
            case 125: // Down
                return min(items.count - 1, resolvedIndex + 1)
            default:
                return nil
            }

        case .icon:
            return iconGridViewController?.navigationIndex(forKeyCode: keyCode, currentIndex: resolvedIndex, totalItems: items.count)

        case .gallery:
            return galleryViewController?.navigationIndex(forKeyCode: keyCode, currentIndex: resolvedIndex, totalItems: items.count)
        }
    }

    /// Select item at specific index and scroll to make it visible
    func selectItemAtIndex(_ index: Int) {
        let items = directoryState.filteredItems
        guard index >= 0 && index < items.count else {
            return
        }


        switch currentViewMode {
        case .list:
            fileListViewController?.selectItemAtIndex(index)
        case .icon:
            iconGridViewController?.selectItemAtIndex(index)
        case .columns:
            columnViewController?.selectItemAtIndex(index)
        case .gallery:
            galleryViewController?.selectItemAtIndex(index)
        }
    }

    // MARK: - Notification Handlers

    @objc private func directoryURLDidChange() {
        // Directory changed, check if it has custom view mode
        let currentPath = directoryState.currentURL.path
        let newMode: ViewMode
        var newUsesCustomViewMode: Bool

        if let customMode = settings.viewMode(for: currentPath) {
            newMode = customMode
            newUsesCustomViewMode = true
        } else {
            newMode = settings.viewMode
            newUsesCustomViewMode = false
        }

        // Only update if mode actually changed
        if newMode != _currentViewMode || newUsesCustomViewMode != usesCustomViewMode {
            _currentViewMode = newMode
            usesCustomViewMode = newUsesCustomViewMode
            switchToViewMode(_currentViewMode, force: true)
        }

        // Update trash info bar visibility
        updateTrashInfoBar()
    }

    @objc private func globalViewModeDidChange(_ notification: Notification) {
        // Check if notification contains a specific viewMode
        if let viewMode = notification.userInfo?["viewMode"] as? ViewMode {
            _currentViewMode = viewMode
            switchToViewMode(viewMode, force: true)
            return
        }
        
        // Global view mode changed, update if we're using the default
        if !usesCustomViewMode {
            _currentViewMode = settings.viewMode
            switchToViewMode(_currentViewMode, force: true)
        }
    }

    // MARK: - Navigation

    @objc private func directoryItemsDidChange() {
        reloadCurrentView()
        // Restore saved selection (e.g., when navigating back/up, select the previous directory)
        restoreSavedSelection()
    }

    func reloadCurrentView() {
        switch currentViewMode {
        case .icon:
            iconGridViewController?.reloadData()
        case .list:
            fileListViewController?.reloadData()
        case .columns:
            columnViewController?.reloadData()
        case .gallery:
            galleryViewController?.reloadData()
        }
    }

    /// Restore saved selection after navigation
    private func restoreSavedSelection() {
        let currentURL = directoryState.currentURL
        guard let itemName = directoryState.getSavedSelection(for: currentURL) else {
            return
        }
        // Clear the saved selection after using it
        directoryState.saveSelection(for: currentURL, itemName: nil)

        // Find the item index
        let items = directoryState.filteredItems
        guard let index = items.firstIndex(where: { $0.name == itemName }) else {
            return
        }

        // Select and scroll to the item
        selectItemAtIndex(index)
    }

    /// Save current selection for the current URL (call before navigating away)
    func saveCurrentSelection() {
        let currentURL = directoryState.currentURL
        if let selectedItem = getSelectedItems().first {
            directoryState.saveSelection(for: currentURL, itemName: selectedItem.name)
        } else {
            // No selection, clear any saved selection for this URL
            directoryState.saveSelection(for: currentURL, itemName: nil)
        }
    }

    /// Make the browser view (list/grid/column/gallery) the first responder
    func focusBrowserView() {
        switch _currentViewMode {
        case .list:
            fileListViewController?.makeTableViewFirstResponder()
        case .icon:
            iconGridViewController?.makeCollectionViewFirstResponder()
        case .gallery:
            galleryViewController?.view.window?.makeFirstResponder(galleryViewController?.view)
        case .columns:
            columnViewController?.view.window?.makeFirstResponder(columnViewController?.view)
        }
    }
    
    // MARK: - Disconnected State
    
    private var disconnectedOverlayView: NSView?
    
    /// Show disconnected overlay for remote connections
    func showDisconnectedOverlay(lastPath: String) {
        // Remove any existing overlay
        disconnectedOverlayView?.removeFromSuperview()
        
        // Create overlay view
        let overlay = NSView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.wantsLayer = true
        
        // Light red background
        overlay.layer?.backgroundColor = NSColor(red: 1.0, green: 0.95, blue: 0.95, alpha: 1.0).cgColor
        
        // Create diagonal stripe pattern
        let stripePattern = createDiagonalStripePattern()
        overlay.layer?.contents = stripePattern
        
        // Add message
        let messageLabel = NSTextField(labelWithString: "Connection Disconnected")
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.font = NSFont.systemFont(ofSize: 18, weight: .medium)
        messageLabel.textColor = NSColor.systemGray
        messageLabel.alignment = .center
        
        let hintLabel = NSTextField(labelWithString: "Press ⇧⌘K to reconnect  •  ⌘D to close pane")
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = NSFont.systemFont(ofSize: 13)
        hintLabel.textColor = NSColor.secondaryLabelColor
        hintLabel.alignment = .center
        
        let pathLabel = NSTextField(labelWithString: "Last location: \(lastPath)")
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.font = NSFont.systemFont(ofSize: 11)
        pathLabel.textColor = NSColor.tertiaryLabelColor
        pathLabel.alignment = .center
        
        overlay.addSubview(messageLabel)
        overlay.addSubview(hintLabel)
        overlay.addSubview(pathLabel)
        
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: overlay.centerYAnchor, constant: -20),
            hintLabel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            hintLabel.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 8),
            pathLabel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            pathLabel.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 4)
        ])
        
        // Add overlay to container
        containerView.addSubview(overlay)
        
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: containerView.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])
        
        disconnectedOverlayView = overlay
    }
    
    /// Create diagonal stripe pattern for disconnected state
    private func createDiagonalStripePattern() -> CGImage? {
        let size = CGSize(width: 8, height: 8)
        let bitmapRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmapRep)!.cgContext
        
        // Fill with transparent
        context.clear(NSRect(origin: .zero, size: size))
        
        // Draw diagonal stripe
        context.setStrokeColor(NSColor.systemGray.withAlphaComponent(0.15).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 0, y: 0))
        context.addLine(to: CGPoint(x: size.width, y: size.height))
        context.strokePath()
        
        NSGraphicsContext.restoreGraphicsState()
        
        return bitmapRep.cgImage
    }
    
    /// Hide disconnected overlay
    func hideDisconnectedOverlay() {
        disconnectedOverlayView?.removeFromSuperview()
        disconnectedOverlayView = nil
    }
}