// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Sidebar Drop Action

enum SidebarDropAction {
    case moveToFolder(URL)
    case delete
    case applyTag(String)
    case addToFavorites
}

// MARK: - Sidebar Row View with Custom Selection

class SidebarRowView: NSTableRowView {
    override var isSelected: Bool {
        didSet {
            needsDisplay = true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Draw custom selection background if selected
        if isSelected {
            let selectionRect = bounds.insetBy(dx: 2, dy: 1)
            let path = NSBezierPath(roundedRect: selectionRect, xRadius: 4, yRadius: 4)
            // Use system color that adapts to dark mode
            let selectionColor: NSColor
            if effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                selectionColor = NSColor.white.withAlphaComponent(0.15)
            } else {
                selectionColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.3)
            }
            selectionColor.setFill()
            path.fill()
        }
        // Don't call super to avoid system's blue highlight
    }

    override func drawSelection(in dirtyRect: NSRect) {
        // Already handled in draw
    }

    override func drawBackground(in dirtyRect: NSRect) {
        // Don't draw default background
    }
}

// MARK: - Sidebar Cell

class SidebarCellView: NSTableCellView {
    // Simple cell - selection background handled by SidebarRowView
}

// MARK: - Sidebar Tags

enum SidebarTags {
    static let values: [(String, NSColor)] = [
        ("Red", .systemRed),
        ("Orange", .systemOrange),
        ("Yellow", .systemYellow),
        ("Green", .systemGreen),
        ("Blue", .systemBlue),
        ("Purple", .systemPurple),
        ("Gray", .systemGray),
    ]
}

// MARK: - Favorite Folders

enum FavoriteFolders {
    static let key = "sidebarFavorites"
    static let changed = Notification.Name("PathPane.sidebarFavoritesChanged")

    static func defaults(home: String = NSHomeDirectory()) -> [String] {
        ["/Applications"]
            + ["Documents", "Downloads", "Desktop", "Pictures", "Music", "Movies"]
            .map { home + "/" + $0 }
    }

    static func label(for path: String) -> (name: String, symbol: String) {
        let names = [
            "Applications", "Documents", "Downloads", "Desktop", "Pictures", "Music", "Movies",
        ]
        let symbols = [
            "a.square", "doc", "arrow.down.circle", "menubar.dock.rectangle", "photo", "music.note",
            "film",
        ]
        if let index = defaults().firstIndex(of: path) { return (names[index], symbols[index]) }
        return ((path as NSString).lastPathComponent, "folder")
    }
}

// MARK: - Sidebar Item

enum SidebarItemType {
    case header
    case item
    case dropTarget  // "Add to Favorites" drop target
    case remoteConnection  // Remote server connection
}

struct SidebarItem {
    let type: SidebarItemType
    let title: String
    let symbol: String
    let tagColor: NSColor?
    let path: String?
    let canEject: Bool
    let ejectAction: (() -> Void)?
    
    // For remote connections
    let connectionConfig: FileSystemConnectionConfig?
    let disconnectAction: (() -> Void)?
    
    // Initializers
    init(type: SidebarItemType, title: String, symbol: String, tagColor: NSColor?, path: String?, canEject: Bool, ejectAction: (() -> Void)?) {
        self.type = type
        self.title = title
        self.symbol = symbol
        self.tagColor = tagColor
        self.path = path
        self.canEject = canEject
        self.ejectAction = ejectAction
        self.connectionConfig = nil
        self.disconnectAction = nil
    }
    
    /// Initialize for remote connection
    init(remoteConfig: FileSystemConnectionConfig, isConnected: Bool, disconnectAction: @escaping () -> Void) {
        self.type = .remoteConnection
        self.title = remoteConfig.displayName
        self.symbol = Self.symbolForServerType(remoteConfig.serverType)
        self.tagColor = nil
        self.path = nil
        self.canEject = isConnected
        self.ejectAction = nil
        self.connectionConfig = remoteConfig
        self.disconnectAction = disconnectAction
    }
    
    private static func symbolForServerType(_ type: FileSystemConnectionConfig.ServerType) -> String {
        switch type {
        case .sftp:
            return "terminal"
        case .smb:
            return "server.rack"
        case .ftp:
            return "globe"
        case .local:
            return "folder"
        }
    }
}

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?
    var onTagSelect: ((String) -> Void)?
    var onRemoteConnect: ((FileSystemConnectionConfig) -> Void)?

    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let settings = SettingsManager.shared

    private var items: [SidebarItem] = []
    private var favoritePaths: [String] = []

    // Drop highlight overlay
    private var dropHighlightView: NSView?

    // Drag reorder state
    private var dragStartPoint: CGPoint?
    private var isDragging = false
    private var draggedPath: String?
    private var dragPreviewView: NSView?
    private var insertionMarkerView: NSView?

    // Drop target state
    private var showDropTarget = false  // Show "Add to Favorites" drop target
    private var isExternalDrag = false  // Track if current drag is external
    private var dropTargetRow: Int?  // Which row is being targeted

    // Event monitor stored separately for cleanup
    private nonisolated(unsafe) var dragMonitor: Any?

    // Row heights
    var itemRowHeight: CGFloat = 35 { didSet { tableView.rowHeight = itemRowHeight } }
    var headerRowHeight: CGFloat = 20

    // Flag to prevent recursive selection callbacks
    private var isProgrammaticSelection = false

    // MARK: - Initialization

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
        loadItems()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        // Remove event monitor (nonisolated access)
        if let monitor = dragMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Setup

    private func setupView() {
        wantsLayer = true

        // Setup scroll view
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        // Setup table view as source list
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.style = .sourceList
        tableView.headerView = nil
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.selectionHighlightStyle = .none
        tableView.rowHeight = itemRowHeight
        tableView.refusesFirstResponder = false
        tableView.floatsGroupRows = false

        // DO NOT register for dragged types on tableView - we handle dragging ourselves
        // This prevents NSTableView's built-in drag-drop which causes _copy issues
        // Instead, register on the SidebarView itself for external file drops
        registerForDraggedTypes([.fileURL])

        // Context menu
        tableView.menu = createContextMenu()

        // Add column
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        tableView.addTableColumn(column)

        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // Listen for volume mount/unmount
        let workspace = NSWorkspace.shared
        workspace.notificationCenter.addObserver(
            self, selector: #selector(volumeDidChange), name: NSWorkspace.didMountNotification,
            object: nil)
        workspace.notificationCenter.addObserver(
            self, selector: #selector(volumeDidChange), name: NSWorkspace.didUnmountNotification,
            object: nil)

        // Listen for favorites changes
        NotificationCenter.default.addObserver(
            self, selector: #selector(favoritesDidChange), name: FavoriteFolders.changed,
            object: nil)
        
        // Listen for saved connections changes
        NotificationCenter.default.addObserver(
            self, selector: #selector(savedConnectionsChanged), name: ConnectionManager.savedConnectionsChanged,
            object: nil)

        // Setup drag monitor for internal reordering
        setupDragMonitor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window = window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowKeyStatusChanged),
                name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowKeyStatusChanged),
                name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    @objc private func windowKeyStatusChanged(_ notification: Notification) {
        // No longer needed - we use tinted images that don't change with selection
    }

    @objc private func volumeDidChange(_ notification: Notification) {
        loadItems()
    }

    @objc private func favoritesDidChange(_ notification: Notification) {
        loadItems()
    }
    
    @objc private func savedConnectionsChanged(_ notification: Notification) {
        loadItems()
    }

    @objc private func handleEjectClick(_ sender: NSButton) {
        let location = sender.convert(sender.bounds.origin, to: tableView)
        let row = tableView.row(at: location)
        guard row >= 0 && row < items.count else { return }
        items[row].ejectAction?()
    }

    // MARK: - Drag Monitor for Internal Reordering

    private func setupDragMonitor() {
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown,
        ]) { [weak self] event in
            guard let self = self else { return event }
            return self.handleDragEvent(event) ? nil : event
        }
    }

    private func handleDragEvent(_ event: NSEvent) -> Bool {
        guard let window = window, event.window === window else {
            if event.type == .leftMouseUp { resetDrag() }
            return false
        }

        // ESC to cancel drag
        if event.type == .keyDown, event.keyCode == 53, isDragging {
            resetDrag()
            return true
        }

        switch event.type {
        case .leftMouseDown:
            resetDrag()
            guard window.attachedSheet == nil,
                NSApp.modalWindow == nil,
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                bounds.contains(convert(event.locationInWindow, from: nil))
            else { return false }

            // Check if clicking on a favorite row
            let point = convert(event.locationInWindow, from: nil)
            let tableViewPoint = scrollView.convert(point, from: self)
            let row = tableView.row(at: tableViewPoint)

            if row >= 0, row < items.count, items[row].type == .item, isFavoriteRow(row),
                let path = items[row].path
            {
                dragStartPoint = event.locationInWindow
                draggedPath = path
            }
            return false

        case .leftMouseDragged:
            guard let start = dragStartPoint, let path = draggedPath else { return false }

            let distance = hypot(
                event.locationInWindow.x - start.x, event.locationInWindow.y - start.y)
            if !isDragging && distance >= 6 {
                isDragging = true
                NSCursor.closedHand.push()
            }

            if isDragging {
                updateDragPreview(at: event.locationInWindow, path: path)
            }
            return isDragging

        case .leftMouseUp:
            let wasDragging = isDragging
            if wasDragging, let targetPath = getTargetPath(at: event.locationInWindow),
                let sourcePath = draggedPath, targetPath != sourcePath
            {
                moveFavorite(from: sourcePath, to: targetPath)
            }
            resetDrag()
            return wasDragging

        default:
            return false
        }
    }

    private func isFavoriteRow(_ row: Int) -> Bool {
        guard row >= 0 && row < items.count else { return false }
        guard items[row].type == .item else { return false }

        // Check if this row is in the favorites section
        for (index, item) in items.enumerated() {
            if item.type == .header && item.title == "Favorites" {
                // Found favorites header, now check if row is after it
                if row > index {
                    // Check if it's before the next header
                    for i in (index + 1)..<items.count {
                        if items[i].type == .header {
                            return row < i
                        }
                    }
                    return true  // No more headers, so it's a favorite
                }
                return false
            }
        }
        return false
    }

    private func getTargetPath(at point: CGPoint) -> String? {
        guard let window = window else { return nil }
        let windowPoint = window.convertPoint(
            fromScreen: window.convertToScreen(NSRect(origin: point, size: .zero)).origin)

        // Find which favorite row we're over
        for (index, item) in items.enumerated() {
            if item.type == .item, isFavoriteRow(index), let path = item.path {
                if let rowView = tableView.rowView(atRow: index, makeIfNecessary: false) {
                    let rowRect = rowView.convert(rowView.bounds, to: nil)
                    let checkRect = rowRect.insetBy(dx: 0, dy: -7)
                    if checkRect.contains(windowPoint) {
                        return path
                    }
                }
            }
        }
        return nil
    }

    private func updateDragPreview(at point: CGPoint, path: String) {
        guard let window = window else { return }

        // Create preview if needed
        if dragPreviewView == nil {
            let label = FavoriteFolders.label(for: path)
            let preview = FavoriteRowPreview(label: label)
            window.contentView?.addSubview(preview)
            dragPreviewView = preview
        }

        // Update preview position
        if let start = dragStartPoint {
            let startScreen = window.convertToScreen(NSRect(origin: start, size: .zero)).origin
            let currentScreen = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
            let offset = CGPoint(
                x: currentScreen.x - startScreen.x, y: currentScreen.y - startScreen.y)

            // Get original row rect
            if let sourceIndex = items.firstIndex(where: { $0.path == path }),
                let rowView = tableView.rowView(atRow: sourceIndex, makeIfNecessary: false)
            {
                let originalRect = rowView.convert(rowView.bounds, to: nil)
                dragPreviewView?.setFrameOrigin(
                    CGPoint(
                        x: originalRect.origin.x + offset.x,
                        y: originalRect.origin.y + offset.y
                    ))
            }
        }

        // Update insertion marker
        if let targetPath = getTargetPath(at: point), targetPath != path {
            if let targetIndex = items.firstIndex(where: { $0.path == targetPath }),
                let sourceIndex = items.firstIndex(where: { $0.path == path }),
                let targetRowView = tableView.rowView(atRow: targetIndex, makeIfNecessary: false),
                let sourceRowView = tableView.rowView(atRow: sourceIndex, makeIfNecessary: false)
            {

                let targetRect = targetRowView.convert(targetRowView.bounds, to: nil)
                let sourceRect = sourceRowView.convert(sourceRowView.bounds, to: nil)

                let isAbove = targetRect.midY > sourceRect.midY
                let yPosition = isAbove ? targetRect.maxY + 2 : targetRect.minY - 2

                if insertionMarkerView == nil {
                    let marker = FavoriteInsertionMarker()
                    window.contentView?.addSubview(marker)
                    insertionMarkerView = marker
                }

                insertionMarkerView?.isHidden = false
                insertionMarkerView?.frame = NSRect(
                    x: targetRect.minX,
                    y: yPosition,
                    width: targetRect.width,
                    height: 4
                )
            }
        } else {
            insertionMarkerView?.isHidden = true
        }
    }

    private func moveFavorite(from source: String, to target: String) {
        guard let fromIndex = favoritePaths.firstIndex(of: source),
            let toIndex = favoritePaths.firstIndex(of: target)
        else { return }

        var newFavorites = favoritePaths
        let movedItem = newFavorites.remove(at: fromIndex)
        let insertIndex = fromIndex < toIndex ? min(toIndex + 1, newFavorites.count) : toIndex
        newFavorites.insert(movedItem, at: insertIndex)

        UserDefaults.standard.set(newFavorites, forKey: FavoriteFolders.key)
        NotificationCenter.default.post(name: FavoriteFolders.changed, object: nil)
    }

    private func resetDrag() {
        if isDragging {
            NSCursor.pop()
        }
        isDragging = false
        dragStartPoint = nil
        draggedPath = nil
        dragPreviewView?.removeFromSuperview()
        dragPreviewView = nil
        insertionMarkerView?.removeFromSuperview()
        insertionMarkerView = nil
    }

    // MARK: - NSDraggingDestination (for external drops)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Check if this is an internal favorite reorder
        if isInternalFavoriteDrag(sender) {
            return []  // Let the drag monitor handle reordering
        }

        // Check if dragging files/folders
        guard isExternalFileDrag(sender) else { return [] }

        isExternalDrag = true

        guard
            let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil)
                as? [URL]
        else { return [] }

        // Check if dragging folders (for "Add to Favorites" target)
        let hasFolder = urls.contains { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                && isDirectory.boolValue
        }

        // Show drop target if dragging folders
        if hasFolder && !showDropTarget {
            showDropTarget = true
            loadItems()
        }

        // Return .generic to avoid showing the green + badge
        return .generic
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard isExternalDrag else { return [] }

        // Find which row we're over
        let point = convert(sender.draggingLocation, from: nil)
        let tableViewPoint = scrollView.convert(point, from: self)
        let row = tableView.row(at: tableViewPoint)

        // Update drop target row highlight
        if row != dropTargetRow {
            dropTargetRow = row
            tableView.reloadData()
        }

        return .generic
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isExternalDrag = false
        dropTargetRow = nil

        if showDropTarget {
            showDropTarget = false
            loadItems()
        }
        tableView.reloadData()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isExternalDrag = false

        // Save current state before clearing
        let hadHighlight = dropTargetRow != nil
        let targetRow = dropTargetRow
        let targetItem: SidebarItem? =
            (targetRow != nil && targetRow! >= 0 && targetRow! < items.count)
            ? items[targetRow!] : nil

        // Always clear drop target highlight
        dropTargetRow = nil
        if hadHighlight { tableView.reloadData() }

        guard
            let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil)
                as? [URL]
        else {
            hideDropTarget()
            return false
        }

        hideDropTarget()

        guard let item = targetItem else {
            return false
        }

        // Handle different target types
        if item.type == .dropTarget {
            // Drop on "Add to Favorites" - add folders to favorites
            return addToFavorites(urls: urls)
        } else if item.type == .item {
            if let path = item.path {
                if path.hasPrefix("tag:") {
                    // Drop on tag - apply tag to files
                    return applyTag(tagName: String(path.dropFirst(4)), to: urls)
                } else {
                    // Drop on folder - move/copy files to that folder
                    return moveFiles(urls: urls, to: URL(fileURLWithPath: path))
                }
            }
        }

        return false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isExternalDrag = false
        dropTargetRow = nil
        tableView.reloadData()
        hideDropTarget()
    }

    private func hideDropTarget() {
        if showDropTarget {
            showDropTarget = false
            loadItems()
        }
    }

    private func isInternalFavoriteDrag(_ sender: NSDraggingInfo) -> Bool {
        guard draggedPath != nil else { return false }
        return isDragging
    }

    private func isExternalFileDrag(_ sender: NSDraggingInfo) -> Bool {
        guard
            sender.draggingPasteboard.canReadItem(withDataConformingToTypes: [
                UTType.fileURL.identifier
            ])
        else {
            return false
        }

        guard
            let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil)
                as? [URL]
        else {
            return false
        }

        // External if none of the URLs are in our favoritePaths
        return !urls.contains { favoritePaths.contains($0.path) }
    }

    // MARK: - Drop Actions

    private func addToFavorites(urls: [URL]) -> Bool {
        var favorites = UserDefaults.standard.stringArray(forKey: FavoriteFolders.key) ?? []
        var added = false

        for url in urls {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            {
                if !favorites.contains(url.path) {
                    favorites.append(url.path)
                    added = true
                }
            }
        }

        if added {
            UserDefaults.standard.set(favorites, forKey: FavoriteFolders.key)
            NotificationCenter.default.post(name: FavoriteFolders.changed, object: nil)
        }

        return true
    }

    private func applyTag(tagName: String, to urls: [URL]) -> Bool {
        for url in urls {
            _ = TagManager.shared.applyTag(tagName, to: url)
        }
        return true
    }

    private func moveFiles(urls: [URL], to destination: URL) -> Bool {
        let isCopyOperation = NSEvent.modifierFlags.contains(.option)

        for sourceURL in urls {
            // Skip if source is already in destination
            guard sourceURL.deletingLastPathComponent() != destination else { continue }

            let destURL = destination.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopyOperation {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                }
            } catch {
            }
        }

        return true
    }

    private func uniqueURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let fileName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension

        var newURL = url
        var counter = 1

        while FileManager.default.fileExists(atPath: newURL.path) {
            let newFileName = counter == 1 ? "\(fileName)_copy" : "\(fileName)_copy\(counter)"
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(
                fileExtension)
            counter += 1
        }

        return newURL
    }

    // MARK: - Drop Highlight

    private func showDropHighlight() {
        hideDropHighlight()
        let highlight = NSView(frame: bounds.insetBy(dx: 4, dy: 4))
        highlight.wantsLayer = true
        highlight.layer?.borderColor = NSColor.systemBlue.cgColor
        highlight.layer?.borderWidth = 2
        highlight.layer?.cornerRadius = 8
        highlight.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.1).cgColor
        dropHighlightView = highlight
        addSubview(highlight)
    }

    private func hideDropHighlight() {
        dropHighlightView?.removeFromSuperview()
        dropHighlightView = nil
    }

    // MARK: - Load Items

    private func loadItems() {
        items.removeAll()
        favoritePaths.removeAll()

        let homeURL = FileManager.default.homeDirectoryForCurrentUser

        // Favorites Section
        items.append(
            SidebarItem(
                type: .header, title: "Favorites", symbol: "", tagColor: nil, path: nil,
                canEject: false, ejectAction: nil))

        var userFavorites =
            UserDefaults.standard.stringArray(forKey: FavoriteFolders.key)
            ?? FavoriteFolders.defaults()

        // Remove duplicates and non-existent paths
        var seen = Set<String>()
        userFavorites = userFavorites.filter { path in
            guard FileManager.default.fileExists(atPath: path) else {
                return false
            }
            return seen.insert(path).inserted
        }

        // Save cleaned favorites back to UserDefaults
        if userFavorites.count
            != (UserDefaults.standard.stringArray(forKey: FavoriteFolders.key) ?? []).count
        {
            UserDefaults.standard.set(userFavorites, forKey: FavoriteFolders.key)
        }

        for path in userFavorites {
            let label = FavoriteFolders.label(for: path)
            items.append(
                SidebarItem(
                    type: .item, title: label.name, symbol: label.symbol, tagColor: nil, path: path,
                    canEject: false, ejectAction: nil))
            favoritePaths.append(path)
        }

        // Add drop target if dragging folders
        if showDropTarget {
            items.append(
                SidebarItem(
                    type: .dropTarget, title: "Drop to add to Favorites", symbol: "plus.circle",
                    tagColor: nil, path: nil, canEject: false, ejectAction: nil))
        }

        // Locations Section
        items.append(
            SidebarItem(
                type: .header, title: "Locations", symbol: "", tagColor: nil, path: nil,
                canEject: false, ejectAction: nil))

        // iCloud Drive
        let iCloudPath = homeURL.path + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: iCloudPath) {
            items.append(
                SidebarItem(
                    type: .item, title: "iCloud Drive", symbol: "icloud", tagColor: nil,
                    path: iCloudPath, canEject: false, ejectAction: nil))
        }

        // User home
        items.append(
            SidebarItem(
                type: .item, title: (homeURL.path as NSString).lastPathComponent, symbol: "house",
                tagColor: nil, path: homeURL.path, canEject: false, ejectAction: nil))

        // Macintosh HD
        items.append(
            SidebarItem(
                type: .item, title: "Macintosh HD", symbol: "internaldrive", tagColor: nil,
                path: "/", canEject: false, ejectAction: nil))

        // Trash
        if let trashURL = try? FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        {
            items.append(
                SidebarItem(
                    type: .item, title: "Trash", symbol: "trash", tagColor: nil,
                    path: trashURL.path, canEject: false, ejectAction: nil))
        }

        // Mounted volumes
        let volumeKeys: Set<URLResourceKey> = [
            .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey,
        ]
        let mountedURLs =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: Array(volumeKeys), options: [.skipHiddenVolumes])
            ?? []

        for volumeURL in mountedURLs {
            let path = volumeURL.path
            guard path != "/" else { continue }
            guard !path.hasPrefix("/System/Volumes/") else { continue }

            let values = try? volumeURL.resourceValues(forKeys: volumeKeys)
            let canEject =
                values?.volumeIsEjectable == true || values?.volumeIsRemovable == true
                || values?.volumeIsInternal == false

            items.append(
                SidebarItem(
                    type: .item,
                    title: volumeURL.lastPathComponent,
                    symbol: "externaldrive",
                    tagColor: nil,
                    path: path,
                    canEject: canEject,
                    ejectAction: { [weak self] in
                        self?.tableView.reloadData()
                        try? NSWorkspace.shared.unmountAndEjectDevice(at: volumeURL)
                    }
                ))
        }

        // Remote connections from ConnectionManager
        for config in ConnectionManager.shared.savedConnections {
            let isConnected = ConnectionManager.shared.isConnected(for: config)
            items.append(
                SidebarItem(
                    remoteConfig: config,
                    isConnected: isConnected,
                    disconnectAction: { [weak self] in
                        Task { @MainActor in
                            // Disconnect if connected
                            if let provider = ConnectionManager.shared.getExistingProvider(for: config) {
                                await provider.disconnect()
                            }
                            // Remove from saved connections
                            ConnectionManager.shared.removeSavedConnection(config)
                            self?.loadItems()
                        }
                    }
                ))
        }

        // Tags Section
        items.append(
            SidebarItem(
                type: .header, title: "Tags", symbol: "", tagColor: nil, path: nil, canEject: false,
                ejectAction: nil))

        for (name, color) in SidebarTags.values {
            items.append(
                SidebarItem(
                    type: .item, title: name, symbol: "circle.fill", tagColor: color,
                    path: "tag:\(name)", canEject: false, ejectAction: nil))
        }

        tableView.reloadData()
    }

    func selectItem(for url: URL) {
        let path = url.path
        for (index, item) in items.enumerated() {
            if item.path == path {
                isProgrammaticSelection = true
                tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                isProgrammaticSelection = false
                return
            }
        }
        tableView.deselectAll(nil)
    }

    // MARK: - Custom Drag Support

    /// Returns the drop target info at the given point in sidebar coordinates
    func getDropTarget(at point: CGPoint) -> (row: Int, action: SidebarDropAction)? {
        // Convert point to tableView coordinates
        let tableViewPoint = scrollView.convert(point, from: self)
        let row = tableView.row(at: tableViewPoint)

        guard row >= 0 && row < items.count else { return nil }

        let item = items[row]
        guard item.type == .item || item.type == .dropTarget else { return nil }

        if item.type == .dropTarget {
            return (row, .addToFavorites)
        }

        guard let path = item.path else { return nil }

        if path.hasPrefix("tag:") {
            let tagName = String(path.dropFirst(4))
            return (row, .applyTag(tagName))
        }

        // Check if it's Trash
        if let trashURL = try? FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
            path == trashURL.path
        {
            return (row, .delete)
        }

        // Regular folder
        return (row, .moveToFolder(URL(fileURLWithPath: path)))
    }

    /// Highlights a row as drop target
    func highlightDropRow(_ row: Int?) {
        let oldRow = dropTargetRow
        dropTargetRow = row
        // Reload affected rows
        var rowsToReload: Set<Int> = []
        if let old = oldRow { rowsToReload.insert(old) }
        if let new = row { rowsToReload.insert(new) }

        if !rowsToReload.isEmpty {
            let indexes = IndexSet(rowsToReload)
            tableView.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: 0))
        }
    }

    /// Performs the drop action
    func performDropAction(_ action: SidebarDropAction, urls: [URL], isCopy: Bool) -> Bool {
        switch action {
        case .moveToFolder(let folderURL):
            return moveFiles(urls: urls, to: folderURL, isCopy: isCopy)

        case .delete:
            for url in urls {
                do {
                    var trashURL: NSURL?
                    try FileManager.default.trashItem(at: url, resultingItemURL: &trashURL)
                    // Register undo for delete
                    if let trashItemURL = trashURL as URL? {
                        FileUndoManager.shared.registerDelete(source: url, trashURL: trashItemURL)
                    }
                } catch {
                }
            }
            return true

        case .applyTag(let tagName):
            for url in urls {
                _ = TagManager.shared.applyTag(tagName, to: url)
            }
            return true

        case .addToFavorites:
            var favorites = UserDefaults.standard.stringArray(forKey: FavoriteFolders.key) ?? []
            for url in urls {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                    isDir.boolValue
                {
                    if !favorites.contains(url.path) {
                        favorites.append(url.path)
                    }
                }
            }
            UserDefaults.standard.set(favorites, forKey: FavoriteFolders.key)
            NotificationCenter.default.post(name: FavoriteFolders.changed, object: nil)
            return true
        }
    }

    private func moveFiles(urls: [URL], to destination: URL, isCopy: Bool) -> Bool {
        for sourceURL in urls {
            // Skip if source is already in destination
            guard sourceURL.deletingLastPathComponent() != destination else { continue }

            let destURL = destination.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                    // Register undo for copy
                    FileUndoManager.shared.registerCopy(
                        source: sourceURL, destination: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                    // Register undo for move
                    FileUndoManager.shared.registerMove(
                        source: sourceURL, destination: finalDestURL)
                }
            } catch {
            }
        }
        return true
    }

    /// Shows/hides the "Add to Favorites" drop target
    func setShowDropTarget(_ show: Bool) {
        if showDropTarget != show {
            showDropTarget = show
            loadItems()
        }
    }

    // MARK: - Context Menu

    private func createContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }

    @objc private func removeFromFavorites(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }

        var favorites = UserDefaults.standard.stringArray(forKey: FavoriteFolders.key) ?? []
        favorites.removeAll { $0 == path }
        UserDefaults.standard.set(favorites, forKey: FavoriteFolders.key)
        NotificationCenter.default.post(name: FavoriteFolders.changed, object: nil)
    }
}

// MARK: - Drag Preview Views

private class FavoriteRowPreview: NSView {
    private let label: (name: String, symbol: String)

    init(label: (name: String, symbol: String)) {
        self.label = label
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 28))
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.withAlphaComponent(0.95).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()

        let icon = NSImage(systemSymbolName: label.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.controlAccentColor]))
        icon?.draw(in: NSRect(x: 6, y: (bounds.height - 16) / 2, width: 16, height: 16))

        (label.name as NSString).draw(
            with: NSRect(x: 28, y: (bounds.height - 17) / 2, width: bounds.width - 34, height: 17),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.controlTextColor,
            ])
    }
}

private class FavoriteInsertionMarker: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: 0, y: 1, width: bounds.width, height: 2),
            xRadius: 1, yRadius: 1
        ).fill()
        NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 4, height: 4)).fill()
    }
}

// MARK: - NSTableView DataSource

extension SidebarView: NSTableViewDataSource {

    func numberOfRows(in tableView: NSTableView) -> Int {
        return items.count
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        return row < items.count && items[row].type == .header
    }
}

// MARK: - NSTableView Delegate

extension SidebarView: NSTableViewDelegate {

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        guard row < items.count else { return nil }
        let item = items[row]

        if item.type == .header {
            let cell = NSTableCellView()
            let textField = NSTextField()
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.isBezeled = false
            textField.isEditable = false
            textField.drawsBackground = false
            textField.font = .systemFont(ofSize: 11, weight: .semibold)
            textField.textColor = .secondaryLabelColor
            cell.textField = textField
            cell.addSubview(textField)

            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])

            cell.textField?.stringValue = item.title
            return cell
        }

        // Drop target item ("Add to Favorites")
        if item.type == .dropTarget {
            let cell = NSTableCellView()
            cell.wantsLayer = true

            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell.imageView = imageView
            cell.addSubview(imageView)

            let textField = NSTextField()
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.isBezeled = false
            textField.isEditable = false
            textField.drawsBackground = false
            textField.font = .systemFont(ofSize: 12, weight: .medium)
            textField.lineBreakMode = .byTruncatingTail
            textField.textColor = .systemBlue
            cell.textField = textField
            cell.addSubview(textField)

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 18),
                imageView.heightAnchor.constraint(equalToConstant: 18),
                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                textField.trailingAnchor.constraint(
                    lessThanOrEqualTo: cell.trailingAnchor, constant: -8),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])

            cell.textField?.stringValue = item.title

            // Highlight if this is the drop target row
            if row == dropTargetRow {
                cell.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.2).cgColor
                cell.layer?.cornerRadius = 6
            }

            if let image = NSImage(
                systemSymbolName: item.symbol, accessibilityDescription: item.title)
            {
                cell.imageView?.image = image.withSymbolConfiguration(
                    .init(pointSize: 14, weight: .medium))
                cell.imageView?.contentTintColor = .systemBlue
            }

            return cell
        }

        // Regular item
        let cell = SidebarCellView()

        let imageView = NSImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        cell.imageView = imageView
        cell.addSubview(imageView)

        let textField = NSTextField()
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.isBezeled = false
        textField.isEditable = false
        textField.drawsBackground = false
        textField.font = .systemFont(ofSize: 13, weight: .medium)
        textField.lineBreakMode = .byTruncatingTail
        cell.textField = textField
        cell.addSubview(textField)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 18),
            imageView.heightAnchor.constraint(equalToConstant: 18),
            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
            textField.trailingAnchor.constraint(
                lessThanOrEqualTo: cell.trailingAnchor, constant: -8),
            textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])

        cell.textField?.stringValue = item.title

        let pointSize: CGFloat = item.tagColor != nil ? 12 : 18
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        if let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title)
        {
            if let tagColor = item.tagColor {
                // For tag items, create a tinted image that won't be affected by selection
                // The system ignores contentTintColor for selected rows in sourceList style
                let configuredImage = image.withSymbolConfiguration(config)
                let tintedImage = configuredImage?.tinted(with: tagColor)
                tintedImage?.isTemplate = false  // Prevent system from applying its own tint
                cell.imageView?.image = tintedImage
                cell.imageView?.contentTintColor = nil
            } else {
                cell.imageView?.image = image.withSymbolConfiguration(config)
                cell.imageView?.contentTintColor = nil
            }
        }

        // Highlight if this is the drop target row
        if row == dropTargetRow {
            cell.wantsLayer = true
            cell.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.2).cgColor
            cell.layer?.cornerRadius = 6
        } else {
            // Clear highlight
            cell.layer?.backgroundColor = nil
        }

        // Eject button
        if item.canEject {
            var ejectButton = cell.viewWithTag(100) as? NSButton
            if ejectButton == nil {
                ejectButton = NSButton()
                ejectButton?.tag = 100
                ejectButton?.isBordered = false
                ejectButton?.imagePosition = .imageOnly
                ejectButton?.translatesAutoresizingMaskIntoConstraints = false
                if let ejectImage = NSImage(
                    systemSymbolName: "eject.fill", accessibilityDescription: "Eject")
                {
                    ejectButton?.image = ejectImage
                }
                ejectButton?.target = self
                cell.addSubview(ejectButton!)

                NSLayoutConstraint.activate([
                    ejectButton!.trailingAnchor.constraint(
                        equalTo: cell.trailingAnchor, constant: -8),
                    ejectButton!.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    ejectButton!.widthAnchor.constraint(equalToConstant: 24),
                    ejectButton!.heightAnchor.constraint(equalToConstant: 24),
                ])

                cell.textField?.trailingAnchor.constraint(
                    lessThanOrEqualTo: ejectButton!.leadingAnchor, constant: -4
                ).isActive = true
            }
            ejectButton?.action = #selector(handleEjectClick(_:))
            ejectButton?.isHidden = false
        } else {
            (cell.viewWithTag(100) as? NSButton)?.isHidden = true
        }

        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // Ignore if this is a programmatic selection (not user interaction)
        guard !isProgrammaticSelection else { return }

        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < items.count else { return }

        if window?.isKeyWindow == false {
            window?.makeKey()
        }

        let item = items[selectedRow]
        
        // Handle remote connection
        if item.type == .remoteConnection, let config = item.connectionConfig {
            onRemoteConnect?(config)
            return
        }
        
        if let path = item.path {
            if path.hasPrefix("tag:") {
                onTagSelect?(String(path.dropFirst(4)))
            } else {
                onItemSelect?(URL(fileURLWithPath: path))
            }
        }

        // Focus browser view for keyboard navigation
        // The selection background is handled by SidebarRowView automatically
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = SidebarRowView()
        return rowView
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return row < items.count && items[row].type == .item
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < items.count else { return tableView.rowHeight }
        if items[row].type == .header {
            return headerRowHeight
        }
        return tableView.rowHeight
    }
}

// MARK: - NSMenuDelegate

extension SidebarView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let row = tableView.clickedRow
        guard row >= 0 && row < items.count else { return }
        let item = items[row]
        
        // Handle remote connection context menu
        if item.type == .remoteConnection {
            let disconnectItem = NSMenuItem(
                title: "Disconnect", action: #selector(disconnectRemote(_:)), keyEquivalent: "")
            disconnectItem.target = self
            disconnectItem.representedObject = item
            menu.addItem(disconnectItem)
            
            let removeItem = NSMenuItem(
                title: "Remove from Sidebar", action: #selector(removeRemoteFromSidebar(_:)), keyEquivalent: "")
            removeItem.target = self
            removeItem.representedObject = item
            menu.addItem(removeItem)
            return
        }
        
        guard item.type == .item else { return }

        // Check if this is Trash
        if let path = item.path,
            let trashURL = try? FileManager.default.url(
                for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
            path == trashURL.path
        {
            let emptyTrashItem = NSMenuItem(
                title: "Empty Trash", action: #selector(emptyTrash(_:)), keyEquivalent: "")
            emptyTrashItem.target = self
            menu.addItem(emptyTrashItem)
            return
        }

        if isFavoriteRow(row), let path = item.path {
            let removeItem = NSMenuItem(
                title: "Remove from Favorites", action: #selector(removeFromFavorites(_:)),
                keyEquivalent: "")
            removeItem.target = self
            removeItem.representedObject = path
            menu.addItem(removeItem)
        }
    }
    
    @objc private func disconnectRemote(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? SidebarItem,
              let config = item.connectionConfig else { return }
        
        Task { @MainActor in
            if let provider = ConnectionManager.shared.getExistingProvider(for: config) {
                await provider.disconnect()
            }
            loadItems()
        }
    }
    
    @objc private func removeRemoteFromSidebar(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? SidebarItem,
              let config = item.connectionConfig else { return }
        
        ConnectionManager.shared.removeSavedConnection(config)
        loadItems()
    }

    @objc private func emptyTrash(_ sender: NSMenuItem) {
        // Show confirmation dialog
        let alert = NSAlert()
        alert.messageText = "Empty Trash"
        alert.informativeText =
            "Are you sure you want to permanently delete all items in the Trash? This action cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }

        // Use FileManager to empty trash without opening Finder
        if let trashURL = try? FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        {
            do {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: trashURL, includingPropertiesForKeys: nil, options: [])
                for itemURL in contents {
                    try FileManager.default.removeItem(at: itemURL)
                }
                // Register empty trash (cannot be undone)
                FileUndoManager.shared.registerEmptyTrash()
            } catch {
            }
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let toggleSidebar = Notification.Name("PathPane.toggleSidebar")
    static let showTagFiles = Notification.Name("PathPane.showTagFiles")
}
