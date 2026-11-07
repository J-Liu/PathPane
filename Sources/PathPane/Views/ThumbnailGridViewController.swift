// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
@preconcurrency import QuickLookThumbnailing

// MARK: - Thumbnail Grid View Controller

@MainActor
class ThumbnailGridViewController: NSViewController {
    
    // MARK: - Properties
    
    let directoryState: DirectoryState
    private let settings = SettingsManager.shared
    private var thumbnailRequests: [URL: QLThumbnailGenerator.Request] = [:]
    
    // MARK: - UI Elements
    
    private lazy var scrollView: NSScrollView = {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        return scrollView
    }()
    
    private lazy var collectionView: NSCollectionView = {
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.itemSize = NSSize(width: 160, height: 140)
        layout.minimumInteritemSpacing = 16
        layout.minimumLineSpacing = 16
        layout.sectionInset = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)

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
        dropTargetView.wantsLayer = true
        dropTargetView.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        view = dropTargetView

        setupSubviews()
        setupConstraints()
        loadInitialData()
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

        // Add single-click gesture for editing selected item
        let singleClickGesture = NSClickGestureRecognizer(target: self, action: #selector(handleSingleClick(_:)))
        singleClickGesture.numberOfClicksRequired = 1
        collectionView.addGestureRecognizer(singleClickGesture)
    }

    @objc private func handleDoubleClick(_ gesture: NSClickGestureRecognizer) {
        let point = gesture.location(in: collectionView)
        guard let indexPath = collectionView.indexPathForItem(at: point) else { return }
        openSelectedItem(at: indexPath.item)
    }

    @objc private func handleSingleClick(_ gesture: NSClickGestureRecognizer) {
        let point = gesture.location(in: collectionView)
        guard let indexPath = collectionView.indexPathForItem(at: point),
              let item = collectionView.item(at: indexPath) as? ThumbnailGridItem else { return }

        // If clicked on already selected item, start editing
        if collectionView.selectionIndexPaths.contains(indexPath) {
            item.startEditing()
        }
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
    }

    // MARK: - Context Menu

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        menu.addItem(
            NSMenuItem(
                title: "Open",
                action: #selector(openSelectedItems),
                keyEquivalent: "o"
            )
        )
        menu.items.last?.keyEquivalentModifierMask = .command

        let openWithItem = NSMenuItem(
            title: "Open With",
            action: nil,
            keyEquivalent: ""
        )
        openWithItem.submenu = NSMenu()
        menu.addItem(openWithItem)

        menu.addItem(NSMenuItem.separator())

        menu.addItem(
            NSMenuItem(
                title: "Cut",
                action: #selector(cutSelectedItems),
                keyEquivalent: "x"
            )
        )
        menu.items.last?.keyEquivalentModifierMask = .command

        menu.addItem(
            NSMenuItem(
                title: "Copy",
                action: #selector(copySelectedItems),
                keyEquivalent: "c"
            )
        )
        menu.items.last?.keyEquivalentModifierMask = .command

        menu.addItem(
            NSMenuItem(
                title: "Paste",
                action: #selector(pasteItems),
                keyEquivalent: "v"
            )
        )
        menu.items.last?.keyEquivalentModifierMask = .command

        menu.addItem(NSMenuItem.separator())

        menu.addItem(
            NSMenuItem(
                title: "Rename",
                action: #selector(renameSelectedItem),
                keyEquivalent: ""
            )
        )

        menu.addItem(
            NSMenuItem(
                title: "Move to Trash",
                action: #selector(moveToTrash),
                keyEquivalent: ""
            )
        )

        menu.addItem(NSMenuItem.separator())

        menu.addItem(
            NSMenuItem(
                title: "Get Info",
                action: #selector(getInfoForSelectedItem),
                keyEquivalent: "i"
            )
        )
        menu.items.last?.keyEquivalentModifierMask = .command

        return menu
    }

    @objc private func openSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.items.count else { continue }
            let item = directoryState.items[indexPath.item]

            if item.isDirectory {
                directoryState.load(url: item.url) { [weak self] result in
                    Task { @MainActor in
                        self?.collectionView.reloadData()
                    }
                }
                break
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    private func openSelectedItem(at index: Int) {
        guard index >= 0 && index < directoryState.items.count else { return }
        let item = directoryState.items[index]

        if item.isDirectory {
            directoryState.load(url: item.url) { [weak self] result in
                Task { @MainActor in
                    self?.collectionView.reloadData()
                }
            }
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    @objc private func cutSelectedItems() {
        copySelectedItems()
        UserDefaults.standard.set(true, forKey: "PathPane_IsCutOperation")
    }

    @objc private func copySelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.items.count else { continue }
            urls.append(directoryState.items[indexPath.item].url)
        }

        pasteboard.writeObjects(urls as [NSURL])
        UserDefaults.standard.set(false, forKey: "PathPane_IsCutOperation")
    }

    @objc private func pasteItems() {
        let pasteboard = NSPasteboard.general
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return
        }

        let isCut = UserDefaults.standard.bool(forKey: "PathPane_IsCutOperation")
        let destinationDir = directoryState.currentURL

        for sourceURL in urls {
            var destinationURL = destinationDir.appendingPathComponent(sourceURL.lastPathComponent)

            // Handle name conflicts
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                destinationURL = uniqueURL(for: destinationURL)
            }

            do {
                if isCut {
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                } else {
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                }
            } catch {
                print("Error pasting \(sourceURL): \(error)")
            }
        }

        if isCut {
            pasteboard.clearContents()
            UserDefaults.standard.set(false, forKey: "PathPane_IsCutOperation")
        }

        directoryState.reload()
        collectionView.reloadData()
    }

    private func uniqueURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let fileName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension

        var newURL = url
        var counter = 1

        while FileManager.default.fileExists(atPath: newURL.path) {
            let newFileName = counter == 1 ? "\(fileName) copy" : "\(fileName) copy \(counter)"
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(fileExtension)
            counter += 1
        }

        return newURL
    }

    @objc private func renameSelectedItem() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.items.count else { return }

        let item = directoryState.items[indexPath.item]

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
            guard indexPath.item < directoryState.items.count else { continue }
            let item = directoryState.items[indexPath.item]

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
        guard let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.items.count else { return }

        let item = directoryState.items[indexPath.item]
        let infoWindow = InfoWindowController(fileItem: item)
        infoWindow.showWindow(nil)
        infoWindow.window?.center()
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
        directoryState.items.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        guard let item = collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("ThumbnailGridItem"), for: indexPath) as? ThumbnailGridItem else {
            return NSCollectionViewItem()
        }

        if indexPath.item < directoryState.items.count {
            let fileItem = directoryState.items[indexPath.item]
            item.configure(with: fileItem, thumbnailProvider: self, directoryState: directoryState)
        }

        return item
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard indexPath.item < directoryState.items.count else { return nil }
        let item = directoryState.items[indexPath.item]
        return item.url as NSURL
    }
}

// MARK: - NSCollectionViewDelegate

extension ThumbnailGridViewController: NSCollectionViewDelegate {

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        // Selection is automatic
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 { // Return key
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
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var editField: NSTextField = {
        let field = NSTextField()
        field.isEditable = true
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.alignment = .center
        field.translatesAutoresizingMaskIntoConstraints = false
        field.isHidden = true
        field.delegate = self
        return field
    }()

    private var thumbnailSelectionView: NSView?
    private var labelSelectionView: NSView?
    private var currentURL: URL?
    private weak var directoryState: DirectoryState?

    // MARK: - Lifecycle

    override func loadView() {
        let containerView = NSView()
        containerView.wantsLayer = true

        containerView.addSubview(thumbnailView)
        containerView.addSubview(nameLabel)
        containerView.addSubview(editField)

        NSLayoutConstraint.activate([
            thumbnailView.topAnchor.constraint(equalTo: containerView.topAnchor),
            thumbnailView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            thumbnailView.widthAnchor.constraint(equalToConstant: 96),
            thumbnailView.heightAnchor.constraint(equalToConstant: 96),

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
    }

    // MARK: - Selection State

    override var isSelected: Bool {
        didSet {
            updateSelectionAppearance()
        }
    }

    private func updateSelectionAppearance() {
        thumbnailSelectionView?.removeFromSuperview()
        labelSelectionView?.removeFromSuperview()

        if isSelected {
            // Thumbnail selection background
            let thumbnailSelection = NSView()
            thumbnailSelection.wantsLayer = true
            thumbnailSelection.layer?.backgroundColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.3).cgColor
            thumbnailSelection.layer?.cornerRadius = 12
            thumbnailSelection.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(thumbnailSelection, positioned: .below, relativeTo: thumbnailView)

            NSLayoutConstraint.activate([
                thumbnailSelection.topAnchor.constraint(equalTo: thumbnailView.topAnchor, constant: -4),
                thumbnailSelection.leadingAnchor.constraint(equalTo: thumbnailView.leadingAnchor, constant: -4),
                thumbnailSelection.trailingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: 4),
                thumbnailSelection.bottomAnchor.constraint(equalTo: thumbnailView.bottomAnchor, constant: 4)
            ])

            // Label selection background
            let labelSelection = NSView()
            labelSelection.wantsLayer = true
            labelSelection.layer?.backgroundColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.3).cgColor
            labelSelection.layer?.cornerRadius = 4
            labelSelection.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(labelSelection, positioned: .below, relativeTo: nameLabel)

            NSLayoutConstraint.activate([
                labelSelection.topAnchor.constraint(equalTo: nameLabel.topAnchor, constant: -2),
                labelSelection.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor, constant: -2),
                labelSelection.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 2),
                labelSelection.bottomAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2)
            ])

            thumbnailSelectionView = thumbnailSelection
            labelSelectionView = labelSelection
        }
    }

    // MARK: - Configuration

    func configure(with item: FileItem, thumbnailProvider: ThumbnailProvider?, directoryState: DirectoryState) {
        nameLabel.stringValue = FileNameFormatter.format(item.name, maxLength: 20)
        editField.stringValue = item.name
        currentURL = item.url
        self.directoryState = directoryState

        // Start with placeholder icon
        let placeholderIcon = NSWorkspace.shared.icon(forFile: item.url.path)
        placeholderIcon.size = NSSize(width: 64, height: 64)
        thumbnailView.image = placeholderIcon

        // Generate thumbnail for images, videos, PDFs
        if isThumbnailable(item) {
            thumbnailProvider?.generateThumbnail(for: item) { [weak self] image in
                if let image = image {
                    self?.thumbnailView.image = image
                }
            }
        }
    }

    private func isThumbnailable(_ item: FileItem) -> Bool {
        let thumbnailExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "heic", "pdf", "mp4", "mov", "avi", "mkv"]
        return thumbnailExtensions.contains(item.fileExtension.lowercased())
    }

    func startEditing() {
        nameLabel.isHidden = true
        editField.isHidden = false
        view.window?.makeFirstResponder(editField)
        editField.currentEditor()?.selectAll(nil)
    }

    func stopEditing(save: Bool) {
        if save && !editField.stringValue.isEmpty && !editField.stringValue.contains("/") {
            let newURL = currentURL?.deletingLastPathComponent().appendingPathComponent(editField.stringValue)
            if let newURL = newURL, !FileManager.default.fileExists(atPath: newURL.path) {
                if let oldURL = currentURL {
                    try? FileManager.default.moveItem(at: oldURL, to: newURL)
                    directoryState?.reload()
                }
            }
        }

        nameLabel.isHidden = false
        editField.isHidden = true
    }
}

// MARK: - NSTextFieldDelegate

extension ThumbnailGridItem: NSTextFieldDelegate {

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(cancelOperation(_:)) {
            // Escape - cancel editing
            stopEditing(save: false)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // Editing ended - save changes
        stopEditing(save: true)
    }
}

// MARK: - NSMenuDelegate

extension ThumbnailGridViewController: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        let hasSelection = !selectedIndexPaths.isEmpty
        let hasSingleSelection = selectedIndexPaths.count == 1

        for item in menu.items {
            switch item.title {
            case "Open":
                item.isEnabled = hasSelection
            case "Open With":
                item.isEnabled = hasSingleSelection && !selectedIndexPaths.contains(where: { $0.item < directoryState.items.count && directoryState.items[$0.item].isDirectory })
                if item.isEnabled, let submenu = item.submenu {
                    submenu.removeAllItems()
                    if let indexPath = selectedIndexPaths.first, indexPath.item < directoryState.items.count {
                        let fileItem = directoryState.items[indexPath.item]
                        buildOpenWithMenu(for: fileItem, in: submenu)
                    }
                }
            case "Cut", "Copy":
                item.isEnabled = hasSelection
            case "Paste":
                let pasteboard = NSPasteboard.general
                item.isEnabled = pasteboard.canReadItem(withDataConformingToTypes: [NSPasteboard.PasteboardType.fileURL.rawValue])
            case "Rename":
                item.isEnabled = hasSingleSelection
            case "Move to Trash":
                item.isEnabled = hasSelection
            case "Get Info":
                item.isEnabled = hasSingleSelection
            default:
                break
            }
        }
    }

    private func buildOpenWithMenu(for item: FileItem, in menu: NSMenu) {
        guard !item.isDirectory else { return }

        let urls = NSWorkspace.shared.urlsForApplications(toOpen: item.url)

        if urls.isEmpty {
            let item = NSMenuItem(title: "No Applications Available", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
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
    }

    @objc private func openWithApplication(_ sender: NSMenuItem) {
        guard let appURL = sender.representedObject as? URL else { return }

        let selectedIndexPaths = collectionView.selectionIndexPaths
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.items.count else { continue }
            let item = directoryState.items[indexPath.item]
            NSWorkspace.shared.open([item.url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - DropTargetViewDelegate

extension ThumbnailGridViewController: DropTargetViewDelegate {

    func dropTargetView(_ view: DropTargetView, draggingEntered sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSourceOperationMask.contains(.copy) || sender.draggingSourceOperationMask.contains(.move) {
            return .copy
        }
        return []
    }

    func dropTargetView(_ view: DropTargetView, draggingUpdated sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSourceOperationMask.contains(.copy) || sender.draggingSourceOperationMask.contains(.move) {
            return .copy
        }
        return []
    }

    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        let isCopy = !sender.draggingSourceOperationMask.contains(.move) ||
                     sender.draggingSourceOperationMask.contains(.copy)

        let destinationDir = directoryState.currentURL

        for sourceURL in urls {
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
            } catch {
                print("Error dragging \(sourceURL): \(error)")
            }
        }

        directoryState.reload()
        collectionView.reloadData()
        return true
    }
}