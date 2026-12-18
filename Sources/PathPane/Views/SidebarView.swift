// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Sidebar Tags

enum SidebarTags {
    static let values: [(String, NSColor)] = [
        ("Red", .systemRed),
        ("Orange", .systemOrange),
        ("Yellow", .systemYellow),
        ("Green", .systemGreen),
        ("Blue", .systemBlue),
        ("Purple", .systemPurple),
        ("Gray", .systemGray)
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
}

struct SidebarItem {
    let type: SidebarItemType
    let title: String
    let symbol: String
    let tagColor: NSColor?
    let action: (() -> Void)?
    let canEject: Bool
    let ejectAction: (() -> Void)?

    init(type: SidebarItemType, title: String, symbol: String = "", tagColor: NSColor? = nil, action: (() -> Void)? = nil, canEject: Bool = false, ejectAction: (() -> Void)? = nil) {
        self.type = type
        self.title = title
        self.symbol = symbol
        self.tagColor = tagColor
        self.action = action
        self.canEject = canEject
        self.ejectAction = ejectAction
    }
}

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?
    var onTagSelect: ((String) -> Void)?

    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let settings = SettingsManager.shared

    private var items: [SidebarItem] = []
    private var itemURLs: [URL] = []
    private var eventMonitor: Any?
    
    // Row heights - customize these
    var itemRowHeight: CGFloat = 35 { didSet { tableView.rowHeight = itemRowHeight } }
    var headerRowHeight: CGFloat = 20

    // MARK: - Initialization

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
        loadItems()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

        // Setup table view as source list - system handles selection automatically
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.style = .sourceList
        tableView.headerView = nil
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.rowHeight = itemRowHeight
        tableView.refusesFirstResponder = false
        tableView.floatsGroupRows = false // Don't pin group headers
        
        // Register for dragged types on table view
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([], forLocal: false)

        // Add column with proper width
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
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        // Listen for volume mount/unmount notifications
        let workspace = NSWorkspace.shared
        workspace.notificationCenter.addObserver(self, selector: #selector(volumeDidChange), name: NSWorkspace.didMountNotification, object: nil)
        workspace.notificationCenter.addObserver(self, selector: #selector(volumeDidChange), name: NSWorkspace.didUnmountNotification, object: nil)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window = window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyStatusChanged), name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyStatusChanged), name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    @objc private func windowKeyStatusChanged(_ notification: Notification) {
        // Selection color updates automatically based on window key status
    }
    
    @objc private func volumeDidChange(_ notification: Notification) {
        loadItems()
    }
    
    @objc private func handleEjectClick(_ sender: NSButton) {
        // Find the row for this button
        let location = sender.convert(sender.bounds.origin, to: tableView)
        let row = tableView.row(at: location)
        guard row >= 0 && row < items.count else { return }
        items[row].ejectAction?()
    }

    func cleanupEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    // MARK: - Load Items

    private func loadItems() {
        items.removeAll()
        itemURLs.removeAll()

        let homeURL = FileManager.default.homeDirectoryForCurrentUser

        // Favorites Section
        items.append(SidebarItem(type: .header, title: "Favorites"))
        itemURLs.append(URL(fileURLWithPath: "header"))

        let favoritePaths = [
            "/Applications",
            homeURL.appendingPathComponent("Documents").path,
            homeURL.appendingPathComponent("Downloads").path,
            homeURL.appendingPathComponent("Desktop").path,
            homeURL.appendingPathComponent("Pictures").path,
            homeURL.appendingPathComponent("Music").path,
            homeURL.appendingPathComponent("Movies").path
        ]

        for path in favoritePaths {
            if FileManager.default.fileExists(atPath: path) {
                let label = FavoriteFolders.label(for: path)
                let url = URL(fileURLWithPath: path)
                items.append(SidebarItem(type: .item, title: label.name, symbol: label.symbol, action: { [weak self] in
                    self?.onItemSelect?(url)
                }))
                itemURLs.append(url)
            }
        }

        // Custom shortcuts
        for url in settings.sidebarShortcuts {
            items.append(SidebarItem(type: .item, title: url.lastPathComponent, symbol: "folder", action: { [weak self] in
                self?.onItemSelect?(url)
            }))
            itemURLs.append(url)
        }

        // Locations Section
        items.append(SidebarItem(type: .header, title: "Locations"))
        itemURLs.append(URL(fileURLWithPath: "header"))

        // iCloud Drive
        let iCloudPath = homeURL.path + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: iCloudPath) {
            let iCloudURL = URL(fileURLWithPath: iCloudPath)
            items.append(SidebarItem(type: .item, title: "iCloud Drive", symbol: "icloud", action: { [weak self] in
                self?.onItemSelect?(iCloudURL)
            }))
            itemURLs.append(iCloudURL)
        }

        // User home
        items.append(SidebarItem(type: .item, title: (homeURL.path as NSString).lastPathComponent, symbol: "house", action: { [weak self] in
            self?.onItemSelect?(homeURL)
        }))
        itemURLs.append(homeURL)

        // Macintosh HD
        let rootURL = URL(fileURLWithPath: "/")
        items.append(SidebarItem(type: .item, title: "Macintosh HD", symbol: "internaldrive", action: { [weak self] in
            self?.onItemSelect?(rootURL)
        }))
        itemURLs.append(rootURL)
        
        // Trash
        if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            items.append(SidebarItem(type: .item, title: "Trash", symbol: "trash", action: { [weak self] in
                self?.onItemSelect?(trashURL)
            }))
            itemURLs.append(trashURL)
        }
        
        // Mounted volumes (DMGs, external drives, etc.)
        let volumeKeys: Set<URLResourceKey> = [
            .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey
        ]
        let mountedURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(volumeKeys),
            options: [.skipHiddenVolumes]
        ) ?? []
        
        for volumeURL in mountedURLs {
            let path = volumeURL.path
            // Skip root and system volumes
            guard path != "/" else { continue }
            guard !path.hasPrefix("/System/Volumes/") else { continue }
            
            // Check if ejectable
            let values = try? volumeURL.resourceValues(forKeys: volumeKeys)
            let canEject = values?.volumeIsEjectable == true
                || values?.volumeIsRemovable == true
                || values?.volumeIsInternal == false
            
            let volumeName = volumeURL.lastPathComponent
            items.append(SidebarItem(
                type: .item,
                title: volumeName,
                symbol: "externaldrive",
                action: { [weak self] in
                    self?.onItemSelect?(volumeURL)
                },
                canEject: canEject,
                ejectAction: {
                    try? NSWorkspace.shared.unmountAndEjectDevice(at: volumeURL)
                }
            ))
            itemURLs.append(volumeURL)
        }

        // Tags Section
        items.append(SidebarItem(type: .header, title: "Tags"))
        itemURLs.append(URL(fileURLWithPath: "header"))

        for (name, color) in SidebarTags.values {
            items.append(SidebarItem(type: .item, title: name, symbol: "circle.fill", tagColor: color, action: { [weak self] in
                self?.onTagSelect?(name)
            }))
            itemURLs.append(URL(fileURLWithPath: "tag:\(name)"))
        }

        tableView.reloadData()
    }

    func selectItem(for url: URL) {
        for (index, itemURL) in itemURLs.enumerated() {
            if itemURL == url {
                tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                return
            }
        }
        // No match, clear selection
        tableView.deselectAll(nil)
    }
}

// MARK: - NSTableView DataSource

extension SidebarView: NSTableViewDataSource {

    func numberOfRows(in tableView: NSTableView) -> Int {
        return items.count
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        guard row < items.count else { return false }
        return items[row].type == .header
    }
}

// MARK: - NSTableView Delegate

extension SidebarView: NSTableViewDelegate {

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]

        if item.type == .header {
            let headerIdentifier = NSUserInterfaceItemIdentifier("HeaderCell")
            var cell = tableView.makeView(withIdentifier: headerIdentifier, owner: self) as? NSTableCellView

            if cell == nil {
                cell = NSTableCellView()
                cell?.identifier = headerIdentifier

                let textField = NSTextField()
                textField.translatesAutoresizingMaskIntoConstraints = false
                textField.isBezeled = false
                textField.isEditable = false
                textField.drawsBackground = false
                textField.font = .systemFont(ofSize: 11, weight: .semibold)
                textField.textColor = .secondaryLabelColor
                cell?.textField = textField
                cell?.addSubview(textField)

                NSLayoutConstraint.activate([
                    textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 8),
                    textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                    textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
                ])
            }

            cell?.textField?.stringValue = item.title
            return cell
        }

        // Regular item cell
        let cellIdentifier = NSUserInterfaceItemIdentifier("ItemCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: self) as? NSTableCellView

        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier

            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell?.imageView = imageView
            cell?.addSubview(imageView)

            let textField = NSTextField()
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.isBezeled = false
            textField.isEditable = false
            textField.drawsBackground = false
            textField.font = .systemFont(ofSize: 13, weight: .medium)
            textField.lineBreakMode = .byTruncatingTail
            cell?.textField = textField
            cell?.addSubview(textField)

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 8),
                imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 18),
                imageView.heightAnchor.constraint(equalToConstant: 18),

                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                textField.trailingAnchor.constraint(lessThanOrEqualTo: cell!.trailingAnchor, constant: -8),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }

        cell?.textField?.stringValue = item.title

        // Configure icon
        let pointSize: CGFloat = item.tagColor != nil ? 12 : 18
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        if let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title) {
            cell?.imageView?.image = image.withSymbolConfiguration(config)
            // IMPORTANT: Clear contentTintColor for non-tag items so sourceList can handle selection color
            // Tag items keep their custom color
            if let tagColor = item.tagColor {
                cell?.imageView?.contentTintColor = tagColor
            } else {
                cell?.imageView?.contentTintColor = nil
            }
        }
        
        // Add eject button for ejectable volumes
        if item.canEject {
            // Find or create eject button
            var ejectButton = cell?.viewWithTag(100) as? NSButton
            
            if ejectButton == nil {
                ejectButton = NSButton()
                ejectButton?.tag = 100
                ejectButton?.isBordered = false
                ejectButton?.imagePosition = .imageOnly
                ejectButton?.translatesAutoresizingMaskIntoConstraints = false
                if let ejectImage = NSImage(systemSymbolName: "eject.fill", accessibilityDescription: "Eject") {
                    ejectButton?.image = ejectImage
                }
                ejectButton?.target = self
                cell?.addSubview(ejectButton!)
                
                NSLayoutConstraint.activate([
                    ejectButton!.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                    ejectButton!.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                    ejectButton!.widthAnchor.constraint(equalToConstant: 24),
                    ejectButton!.heightAnchor.constraint(equalToConstant: 24)
                ])
                
                // Update text field constraint
                cell?.textField?.trailingAnchor.constraint(lessThanOrEqualTo: ejectButton!.leadingAnchor, constant: -4).isActive = true
            }
            
            ejectButton?.action = #selector(handleEjectClick(_:))
            ejectButton?.isHidden = false
        } else {
            // Hide eject button if exists
            if let ejectButton = cell?.viewWithTag(100) as? NSButton {
                ejectButton.isHidden = true
            }
        }

        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < items.count else { return }

        // Force the window to be key if needed (selection color depends on key state)
        if window?.isKeyWindow == false {
            window?.makeKey()
        }

        // Execute the action
        items[selectedRow].action?()

        // Force refresh of the selected row's appearance after action
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let rowView = self.tableView.rowView(atRow: selectedRow, makeIfNecessary: false) {
                rowView.needsDisplay = true
            }
        }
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
    
    // MARK: - Drag Destination
    
    func tableView(_ tableView: NSTableView, validateDrop proposedInfo: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        // Only accept drops on items (not between)
        guard dropOperation == .on else { return [] }
        guard row >= 0 && row < items.count && items[row].type == .item else { return [] }
        
        // Check if it's a file URL
        guard proposedInfo.draggingPasteboard.canReadItem(withDataConformingToTypes: [UTType.fileURL.identifier]) else {
            return []
        }
        
        // Check if the item is a directory or trash
        let itemURL = itemURLs[row]
        guard itemURL.scheme == "file" else { return [] }
        guard !itemURL.path.hasPrefix("tag:") else { return [] }
        
        // Special handling for Trash - always allow delete
        if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
           itemURL == trashURL {
            return .delete
        }
        
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: itemURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return []
        }
        
        return NSEvent.modifierFlags.contains(.option) ? .copy : .move
    }
    
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard row >= 0 && row < items.count && items[row].type == .item else { return false }
        
        let pasteboard = info.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }
        
        let itemURL = itemURLs[row]
        guard itemURL.scheme == "file" && !itemURL.path.hasPrefix("tag:") else { return false }
        
        // Special handling for Trash - move files to trash
        if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
           itemURL == trashURL {
            var success = false
            for sourceURL in urls {
                do {
                    try FileManager.default.trashItem(at: sourceURL, resultingItemURL: nil)
                    success = true
                } catch {
                    print("Error moving file to trash: \(error)")
                }
            }
            return success
        }
        
        let isCopy = NSEvent.modifierFlags.contains(.option)
        
        var success = false
        for sourceURL in urls {
            var destURL = itemURL.appendingPathComponent(sourceURL.lastPathComponent)
            
            // Handle name conflicts
            if FileManager.default.fileExists(atPath: destURL.path) {
                destURL = uniqueURL(for: destURL)
            }
            
            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: destURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: destURL)
                }
                success = true
            } catch {
                print("Error dragging file to sidebar: \(error)")
            }
        }
        
        return success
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
}

// MARK: - Notifications

extension Notification.Name {
    static let toggleSidebar = Notification.Name("PathPane.toggleSidebar")
    static let showTagFiles = Notification.Name("PathPane.showTagFiles")
}