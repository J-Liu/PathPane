// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Quartz
@preconcurrency import QuickLookThumbnailing

// MARK: - Thumbnail Grid View Controller

@MainActor
class ThumbnailGridViewController: NSViewController {
    
    // MARK: - Properties
    
    let directoryState: DirectoryState
    private let settings = SettingsManager.shared
    private var thumbnailRequests: [URL: QLThumbnailGenerator.Request] = [:]

    // Pending selection and edit after reload
    var pendingSelectAndEditURL: URL?

    var iconSize: Double = 96 {
        didSet {
            updateLayout()
        }
    }
    
    var selectedItems: [FileItem]? {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        return selectedIndexPaths.compactMap { indexPath in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item]
        }
    }
    
    // MARK: - UI Elements
    
    private lazy var scrollView: NSScrollView = {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        return scrollView
    }()
    
    private lazy var collectionView: NSCollectionView = {
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.itemSize = NSSize(width: 120, height: 130)
        layout.minimumInteritemSpacing = 14
        layout.minimumLineSpacing = 18
        layout.sectionInset = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)

        let collectionView = NSCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.backgroundColors = [NSColor.clear]
        return collectionView
    }()
    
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
        dropTargetView.showHighlight = false
        view = dropTargetView

        setupSubviews()
        setupConstraints()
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
        view.window?.makeFirstResponder(view)
    }
    
    deinit {
        // Cancel all thumbnail requests on main actor
        Task { @MainActor [thumbnailRequests] in
            thumbnailRequests.values.forEach { request in
                QLThumbnailGenerator.shared.cancel(request)
            }
        }
    }
    
    // MARK: - Setup
    
    private func setupSubviews() {
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(ThumbnailGridItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("ThumbnailGridItem"))
        
        // Enable dragging to other apps (Dock trash, Desktop, Finder)
        collectionView.setDraggingSourceOperationMask([.copy, .move, .delete], forLocal: false)

        // Setup context menu
        collectionView.menu = buildContextMenu()

        scrollView.documentView = collectionView
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        // Register for drag and drop
        view.registerForDraggedTypes([.fileURL])

        // Add double-click gesture
        let doubleClickGesture = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleClick(_:)))
        doubleClickGesture.numberOfClicksRequired = 2
        collectionView.addGestureRecognizer(doubleClickGesture)
    }

    @objc private func handleDoubleClick(_ gesture: NSClickGestureRecognizer) {
        let point = gesture.location(in: collectionView)
        guard let indexPath = collectionView.indexPathForItem(at: point) else { return }
        // Post pane activation before opening
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: directoryState)
        openSelectedItem(at: indexPath.item)
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    private func loadInitialData() {
        collectionView.reloadData()
    }
    
    // MARK: - Public Methods
    
    func reloadData() {
        cancelAllThumbnailRequests()
        collectionView.reloadData()

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            if let index = directoryState.filteredItems.firstIndex(where: { $0.url == url }) {
                pendingSelectAndEditURL = nil
                // Don't resume watcher yet - wait for rename to complete
                let indexPath = IndexPath(item: index, section: 0)
                collectionView.selectItems(at: [indexPath], scrollPosition: .centeredVertically)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    if let item = self?.collectionView.item(at: indexPath) as? ThumbnailGridItem {
                        item.startEditing()
                    }
                }
            } else {
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        }
    }
    
    func updateLayout() {
        if let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout {
            let itemSize = iconSize + 24
            layout.itemSize = NSSize(width: itemSize, height: itemSize + 34)
            layout.invalidateLayout()
        }
        for item in collectionView.visibleItems() {
            if let thumbnailItem = item as? ThumbnailGridItem {
                thumbnailItem.updateThumbnailSize(iconSize)
            }
        }
    }
    
    func startRenamingSelected() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first else { return }
        if let item = collectionView.item(at: indexPath) as? ThumbnailGridItem {
            item.startEditing()
        }
    }
    
    func clearSelection() {
        collectionView.deselectAll(nil)
    }

    func selectAll() {
        let itemCount = directoryState.filteredItems.count
        var indexPaths = Set<IndexPath>()
        for i in 0..<itemCount {
            indexPaths.insert(IndexPath(item: i, section: 0))
        }
        collectionView.selectItems(at: indexPaths, scrollPosition: [])
    }
    
    func startRenamingFile(at url: URL) {
        // Find the index for this URL
        for (index, item) in directoryState.filteredItems.enumerated() {
            if item.url == url {
                let indexPath = IndexPath(item: index, section: 0)
                collectionView.selectItems(at: [indexPath], scrollPosition: .centeredVertically)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if let item = self.collectionView.item(at: indexPath) as? ThumbnailGridItem {
                        item.startEditing()
                    }
                }
                return
            }
        }
    }
    
    // MARK: - Clipboard
    
    @objc private func clipboardDidChange() {
        // Update cut appearance for visible items
        for item in collectionView.visibleItems() {
            if let thumbnailItem = item as? ThumbnailGridItem {
                thumbnailItem.updateCutAppearance()
            }
        }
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
        guard let selectedIndexPaths = collectionView.selectionIndexPaths.first,
              selectedIndexPaths.item < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[selectedIndexPaths.item]
        if item.isDirectory {
            NotificationCenter.default.post(name: .openInNewTab, object: directoryState, userInfo: ["url": item.url])
        }
    }

    @objc private func quickLookSelectedItem() {
        // Use Quick Look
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
        let selectedIndexPaths = collectionView.selectionIndexPaths
        previewURLs = selectedIndexPaths.compactMap { indexPath in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item].url
        }
    }
    
    private var previewURLs: [URL] = []

    @objc private func openEnclosingFolder() {
        let parentURL = directoryState.currentURL.deletingLastPathComponent()
        directoryState.load(url: parentURL) { [weak self] result in
            Task { @MainActor in
                self?.collectionView.reloadData()
            }
        }
    }

    @objc private func compressSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }
        
        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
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
        guard let selectedIndexPaths = collectionView.selectionIndexPaths.first,
              selectedIndexPaths.item < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[selectedIndexPaths.item]
        guard item.fileExtension.lowercased() == "zip" else { return }
        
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

    @objc private func duplicateSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]
            let destinationURL = uniqueURL(for: item.url)
            do {
                try FileManager.default.copyItem(at: item.url, to: destinationURL)
            } catch {
                print("Error duplicating \(item.url): \(error)")
            }
        }
        directoryState.reload()
        collectionView.reloadData()
    }

    @objc private func copyPath() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first,
              indexPath.item < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[indexPath.item]
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.url.path, forType: .string)
    }

    @objc private func tagSelectedItems(_ sender: NSMenuItem) {
        let tagName = sender.title
        let selectedIndexPaths = collectionView.selectionIndexPaths
        
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]
            
            // Use xattr to set Finder tags
            setFinderTag(url: item.url, tagName: tagName)
        }
        
        directoryState.reload()
    }
    
    private func setFinderTag(url: URL, tagName: String) {
        // For now, just print the tag
        print("Setting tag '\(tagName)' for \(url.path)")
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
        do {
            directoryState.pauseWatcher()
            try FileManager.default.createDirectory(at: newFolderURL, withIntermediateDirectories: false)
            pendingSelectAndEditURL = newFolderURL
            // Optimistically add the new folder to the list
            if let newFolderItem = FileItem(url: newFolderURL) {
                directoryState.addItemOptimistically(newFolderItem)
            } else {
                directoryState.reload()
            }
        } catch {
            directoryState.resumeWatcher()
            print("Failed to create folder: \(error)")
        }
    }

    @objc private func openSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]

            // Applications should be launched, not opened as directories
            if item.isApplication {
                NSWorkspace.shared.open(item.url)
            } else if item.isDirectory {
                directoryState.load(url: item.url) { [weak self] result in
                    Task { @MainActor in
                        self?.collectionView.reloadData()
                    }
                }
                break
            } else if item.fileExtension.lowercased() == "zip" {
                // Use the existing extractZip method for zip files
                extractZip()
                break
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    private func openSelectedItem(at index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[index]

        // Applications should be launched, not opened as directories
        if item.isApplication {
            NSWorkspace.shared.open(item.url)
        } else if item.isDirectory {
            directoryState.load(url: item.url) { [weak self] result in
                Task { @MainActor in
                    self?.collectionView.reloadData()
                }
            }
        } else if item.fileExtension.lowercased() == "zip" {
            extractZip()
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    @objc private func cutSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
        }
        FileClipboard.shared.write(urls, cut: true)
        collectionView.reloadData()
    }

    @objc private func copySelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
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
            self.collectionView.reloadData()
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
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.filteredItems.count else { return }

        let item = directoryState.filteredItems[indexPath.item]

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
                collectionView.reloadData()
            } catch {
                print("Error renaming \(item.url): \(error)")
                NSSound.beep()
            }
        }
    }

    @objc private func moveToTrash() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        var errors: [String] = []

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]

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
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.filteredItems.count else { return }

        let item = directoryState.filteredItems[indexPath.item]
        let infoWindow = InfoWindowController(fileItem: item)
        infoWindow.showInfoWindow()
    }

    // MARK: - Thumbnail Generation
    
    func generateThumbnail(for item: FileItem, completion: @escaping (NSImage?) -> Void) {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: NSSize(width: 96, height: 96),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        
        thumbnailRequests[item.url] = request
        
        QLThumbnailGenerator.shared.generateRepresentations(for: request) { [weak self] thumbnail, type, error in
            DispatchQueue.main.async {
                self?.thumbnailRequests.removeValue(forKey: item.url)

                if let thumbnail = thumbnail {
                    completion(thumbnail.nsImage)
                } else {
                    completion(nil)
                }
            }
        }
    }
    
    private func cancelAllThumbnailRequests() {
        thumbnailRequests.values.forEach { request in
            QLThumbnailGenerator.shared.cancel(request)
        }
        thumbnailRequests.removeAll()
    }
}

// MARK: - NSCollectionViewDataSource

extension ThumbnailGridViewController: NSCollectionViewDataSource {

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        directoryState.filteredItems.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        guard let item = collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("ThumbnailGridItem"), for: indexPath) as? ThumbnailGridItem else {
            return NSCollectionViewItem()
        }

        guard indexPath.item < directoryState.filteredItems.count else {
            // Clear stale data from reused cell
            item.clearConfiguration()
            return item
        }

        let fileItem = directoryState.filteredItems[indexPath.item]
        item.configure(with: fileItem, thumbnailProvider: self, directoryState: directoryState)

        return item
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard indexPath.item < directoryState.filteredItems.count else { return nil }
        let item = directoryState.filteredItems[indexPath.item]
        return FileDragSource(url: item.url)
    }
    
    func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // If dragged to trash, operation will be .delete
        // System does NOT auto-delete, we must do it manually
        if operation == .delete {
            let selectedIndexPaths = collectionView.selectionIndexPaths
            for indexPath in selectedIndexPaths {
                guard indexPath.item < directoryState.filteredItems.count else { continue }
                let item = directoryState.filteredItems[indexPath.item]
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            }
            directoryState.reload()
            collectionView.reloadData()
        }
    }
}

// MARK: - NSDraggingSource

extension ThumbnailGridViewController: NSDraggingSource {
    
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

// MARK: - NSCollectionViewDelegate

extension ThumbnailGridViewController: NSCollectionViewDelegate {

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        // Selection is automatic
        NotificationCenter.default.post(name: .selectionDidChange, object: self, userInfo: ["count": collectionView.selectionIndexPaths.count])
    }
    
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        NotificationCenter.default.post(name: .selectionDidChange, object: self, userInfo: ["count": collectionView.selectionIndexPaths.count])
    }

    override func keyDown(with event: NSEvent) {
        let keyCode = event.keyCode
        let isArrowKey = keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126

        // Handle arrow keys - check if nothing is selected
        if isArrowKey {
            let hasSelection = !collectionView.selectionIndexPaths.isEmpty
            if !hasSelection {
                // Nothing selected - select first item
                let items = directoryState.filteredItems
                if !items.isEmpty {
                    collectionView.selectItems(at: [IndexPath(item: 0, section: 0)], scrollPosition: .centeredVertically)
                }
                return
            }
        }

        if keyCode == 36 { // Return key
            let selectedIndexPaths = collectionView.selectionIndexPaths
            if let indexPath = selectedIndexPaths.first,
               let item = collectionView.item(at: indexPath) as? ThumbnailGridItem {
                item.startEditing()
            }
        } else {
            super.keyDown(with: event)
        }
    }
}

// MARK: - Thumbnail Provider

@MainActor
protocol ThumbnailProvider {
    func generateThumbnail(for item: FileItem, completion: @escaping (NSImage?) -> Void)
}

extension ThumbnailGridViewController: ThumbnailProvider {}

// MARK: - Thumbnail Grid Item

class ThumbnailGridItem: NSCollectionViewItem {

    // MARK: - UI Elements

    private lazy var thumbnailView: NSImageView = {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 8
        imageView.layer?.borderWidth = 0.5
        imageView.layer?.borderColor = NSColor.separatorColor.cgColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()

    private lazy var nameLabel: NSTextField = {
        let label = NSTextField()
        label.isEditable = false
        label.isBordered = false
        label.backgroundColor = .clear
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2
        label.cell?.wraps = true
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var editField: RenameTextField = {
        let field = RenameTextField(labelWithString: "")
        field.font = .systemFont(ofSize: 12)
        field.alignment = .center
        field.translatesAutoresizingMaskIntoConstraints = false
        field.isHidden = true
        return field
    }()

    private var thumbnailSelectionView: NSView?
    private var labelSelectionView: NSView?
    private var currentURL: URL?
    private weak var directoryState: DirectoryState?
    private var pendingSelection = false
    private var isDirectory = false
    
    private var thumbnailWidthConstraint: NSLayoutConstraint?
    private var thumbnailHeightConstraint: NSLayoutConstraint?

    // MARK: - Lifecycle

    override func loadView() {
        let containerView = NSView()
        containerView.wantsLayer = true

        containerView.addSubview(thumbnailView)
        containerView.addSubview(nameLabel)
        containerView.addSubview(editField)
        
        thumbnailWidthConstraint = thumbnailView.widthAnchor.constraint(equalToConstant: 96)
        thumbnailHeightConstraint = thumbnailView.heightAnchor.constraint(equalToConstant: 96)

        NSLayoutConstraint.activate([
            thumbnailView.topAnchor.constraint(equalTo: containerView.topAnchor),
            thumbnailView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            thumbnailWidthConstraint!,
            thumbnailHeightConstraint!,

            nameLabel.topAnchor.constraint(equalTo: thumbnailView.bottomAnchor, constant: 4),
            nameLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 4),
            nameLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -4),
            nameLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            editField.topAnchor.constraint(equalTo: nameLabel.topAnchor),
            editField.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            editField.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
            editField.heightAnchor.constraint(equalTo: nameLabel.heightAnchor)
        ])

        view = containerView

        if pendingSelection {
            updateSelectionAppearance()
        }
    }

    // MARK: - Selection State

    override var isSelected: Bool {
        didSet {
            if isViewLoaded {
                updateSelectionAppearance()
            } else {
                pendingSelection = isSelected
            }
        }
    }

    private func updateSelectionAppearance() {
        guard isViewLoaded else { return }

        thumbnailSelectionView?.removeFromSuperview()
        labelSelectionView?.removeFromSuperview()
        thumbnailSelectionView = nil
        labelSelectionView = nil

        if isSelected {
            // Unified selection background
            let selection = NSView()
            selection.wantsLayer = true
            selection.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            selection.layer?.cornerRadius = 5
            selection.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(selection, positioned: .below, relativeTo: nil)

            NSLayoutConstraint.activate([
                selection.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
                selection.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
                selection.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                selection.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4)
            ])

            thumbnailSelectionView = selection
        }
        
        updateCutAppearance()
    }
    
    // MARK: - Cut Appearance
    
    func updateCutAppearance() {
        guard let url = currentURL else { return }
        let opacity = FileClipboard.shared.opacity(for: url.path)
        view.layer?.opacity = Float(opacity)
    }

    // MARK: - Configuration

    func configure(with item: FileItem, thumbnailProvider: ThumbnailProvider?, directoryState: DirectoryState) {
        nameLabel.stringValue = FileNameFormatter.format(item.name, maxLength: 20)
        editField.stringValue = item.name
        currentURL = item.url
        isDirectory = item.isDirectory
        self.directoryState = directoryState

        // Start with placeholder icon (rendered as bitmap for composite icons)
        let placeholderIcon = NSWorkspace.shared.icon(forFile: item.url.path)
        thumbnailView.image = IconRenderer.bitmap(placeholderIcon, pixels: 128) // 2x for retina

        // Generate thumbnail for images, videos, PDFs
        let currentItemURL = item.url
        if isThumbnailable(item) {
            thumbnailProvider?.generateThumbnail(for: item) { [weak self] image in
                guard let self = self, let image = image else { return }
                // Only update if cell still represents the same item
                guard self.currentURL == currentItemURL else { return }
                self.thumbnailView.image = image
            }
        }
        
        updateCutAppearance()
    }

    /// Clear configuration when cell is reused without valid data
    func clearConfiguration() {
        nameLabel.stringValue = ""
        nameLabel.isHidden = false
        editField.stringValue = ""
        editField.isHidden = true
        editField.end()
        thumbnailView.image = nil
        currentURL = nil
        isDirectory = false
        directoryState = nil
    }

    func updateThumbnailSize(_ size: Double) {
        thumbnailWidthConstraint?.constant = size
        thumbnailHeightConstraint?.constant = size
        if let image = thumbnailView.image {
            thumbnailView.image = nil
            thumbnailView.image = image
        }
    }

    private func isThumbnailable(_ item: FileItem) -> Bool {
        let thumbnailExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "heic", "pdf", "mp4", "mov", "avi", "mkv"]
        return thumbnailExtensions.contains(item.fileExtension.lowercased())
    }

    func startEditing() {
        guard let url = currentURL else { return }
        nameLabel.isHidden = true
        editField.isHidden = false
        editField.begin(
            path: url.path,
            name: url.lastPathComponent,
            isDirectory: isDirectory,
            commit: { [weak self] newName in
                guard let self, let oldURL = self.currentURL else { return false }
                let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(newName)
                guard !newName.isEmpty,
                      !newName.contains("/"),
                      !FileManager.default.fileExists(atPath: newURL.path)
                else { return false }
                // Stop editing BEFORE reload to ensure cell state is clean
                self.stopEditing()
                do {
                    try FileManager.default.moveItem(at: oldURL, to: newURL)
                    self.directoryState?.resumeWatcher()
                    self.directoryState?.reload()
                    return true
                } catch {
                    self.directoryState?.resumeWatcher()
                    return false
                }
            },
            cancel: { [weak self] in
                self?.stopEditing()
                self?.directoryState?.resumeWatcher()
            }
        )
    }

    func stopEditing() {
        editField.end()
        nameLabel.isHidden = false
        editField.isHidden = true
    }
}

// MARK: - NSMenuDelegate

extension ThumbnailGridViewController: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        let hasSelection = !selectedIndexPaths.isEmpty
        let hasSingleSelection = selectedIndexPaths.count == 1
        let selectedItems = selectedIndexPaths.compactMap { indexPath -> FileItem? in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item]
        }
        let hasFolder = selectedItems.contains { $0.isDirectory }
        let hasZip = selectedItems.contains { $0.fileExtension.lowercased() == "zip" }

        for item in menu.items {
            switch item.title {
            case "Open":
                item.isEnabled = hasSelection
            case "Open With":
                item.isEnabled = hasSingleSelection && !hasFolder
                if item.isEnabled, let submenu = item.submenu {
                    submenu.removeAllItems()
                    if let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.filteredItems.count {
                        let fileItem = directoryState.filteredItems[indexPath.item]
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

        let selectedIndexPaths = collectionView.selectionIndexPaths
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]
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

// MARK: - DropTargetViewDelegate

extension ThumbnailGridViewController: DropTargetViewDelegate {

    func dropTargetView(_ view: DropTargetView, draggingEntered sender: NSDraggingInfo) -> NSDragOperation {
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, draggingUpdated sender: NSDraggingInfo) -> NSDragOperation {
        // Check if we're hovering over an item
        let location = sender.draggingLocation
        let localLocation = collectionView.convert(location, from: nil)
        
        // Find the item under the mouse
        if let indexPath = collectionView.indexPathForItem(at: localLocation),
           indexPath.item < directoryState.filteredItems.count {
            let fileItem = directoryState.filteredItems[indexPath.item]
            
            // If it's an application, allow drop for "Open With"
            if fileItem.isApplication {
                return .copy  // Use copy to indicate "open with"
            }
            
            // If it's a directory, allow drop for move/copy
            if fileItem.isDirectory {
                return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
            }
        }
        
        // Background drop
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool {
        // Get the dragged URLs
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }
        
        // Check if we're dropping on an application (open with)
        let location = sender.draggingLocation
        let localLocation = collectionView.convert(location, from: nil)
        
        if let indexPath = collectionView.indexPathForItem(at: localLocation),
           indexPath.item < directoryState.filteredItems.count {
            let fileItem = directoryState.filteredItems[indexPath.item]
            
            if fileItem.isApplication {
                // Open files with this application
                FileDragOperations.openFiles(urls, withApplication: fileItem.url)
                return true
            }
            
            if fileItem.isDirectory {
                // Drop into directory
                guard directoryState.isWritable else { return false }
                let isCopy = NSEvent.modifierFlags.contains(.option)
                FileClipboard.shared.transfer(urls, to: fileItem.url, move: !isCopy) { [weak self] _ in
                    self?.directoryState.reload()
                    self?.collectionView.reloadData()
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
            self.directoryState.reload()
            self.collectionView.reloadData()
        }

        return true
    }
}