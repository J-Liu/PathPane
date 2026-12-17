// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Sidebar Section

enum SidebarSection: Int, CaseIterable {
    case recents = 0
    case favorites = 1
    case locations = 2
    case tags = 3
    
    var title: String {
        switch self {
        case .recents: return ""
        case .favorites: return "Favorites"
        case .locations: return "Locations"
        case .tags: return "Tags"
        }
    }
}

// MARK: - Mounted Volume

struct MountedVolume: Identifiable {
    let id: String
    let name: String
    let url: URL
    let canEject: Bool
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
        ("Gray", .systemGray)
    ]
}

// MARK: - File Tag Helper

enum FileTag {
    static func color(for name: String) -> NSColor {
        switch name {
        case "Red": return .systemRed
        case "Orange": return .systemOrange
        case "Yellow": return .systemYellow
        case "Green": return .systemGreen
        case "Blue": return .systemBlue
        case "Purple": return .systemPurple
        case "Gray": return .systemGray
        default: return .systemGray
        }
    }
    
    static func labelNumber(for name: String) -> Int {
        // Finder label numbers: 0=none, 1=Orange, 2=Red, 3=Yellow, 4=Blue, 5=Purple, 6=Green, 7=Gray
        switch name {
        case "Red": return 2
        case "Orange": return 1
        case "Yellow": return 3
        case "Green": return 6
        case "Blue": return 4
        case "Purple": return 5
        case "Gray": return 7
        default: return 0
        }
    }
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

    static func load(from defaults: UserDefaults) -> [String] {
        let paths =
            defaults.stringArray(forKey: key)
            ?? (Self.defaults() + (defaults.stringArray(forKey: "favorites") ?? []))
        var seen = Set<String>()
        return paths.filter { $0.hasPrefix("/") }.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }
        .filter { seen.insert($0).inserted }
    }

    static func existingDirectories(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.compactMap { url in
            guard url.isFileURL else { return nil }
            let url = url.standardizedFileURL
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                values.isDirectory == true, values.isPackage != true,
                seen.insert(url.path).inserted
            else { return nil }
            return url
        }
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

struct SidebarItem {
    let title: String
    let url: URL?
    let icon: NSImage?
    let section: SidebarSection
    let iconName: String
    let tagColor: NSColor?
    
    init(title: String, url: URL?, section: SidebarSection, iconName: String, tagColor: NSColor? = nil) {
        self.title = title
        self.url = url
        self.icon = NSImage(systemSymbolName: iconName, accessibilityDescription: title)
        self.section = section
        self.iconName = iconName
        self.tagColor = tagColor
    }
}

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?
    var onAddFavorite: ((URL) -> Void)?
    var onRemoveFavorite: ((URL) -> Void)?
    
    private var items: [SidebarItem] = []
    private let outlineView = NSOutlineView()
    private let scrollView = NSScrollView()
    private let settings = SettingsManager.shared
    
    // Section items
    private var recentsItems: [SidebarItem] = []
    private var favoritesItems: [SidebarItem] = []
    private var locationsItems: [SidebarItem] = []
    private var tagsItems: [SidebarItem] = []
    
    // Drop tracking
    private var dropTargetRow: Int = -1
    private var dropHighlightView: NSView?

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
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        // Create top toolbar with hide sidebar button
        let toolbar = NSView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        let hideButton = NSButton()
        hideButton.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Hide Sidebar")
        hideButton.bezelStyle = .inline
        hideButton.isBordered = false
        hideButton.imagePosition = .imageOnly
        hideButton.translatesAutoresizingMaskIntoConstraints = false
        hideButton.target = self
        hideButton.action = #selector(handleHideSidebar)
        hideButton.toolTip = "Hide Sidebar"

        toolbar.addSubview(hideButton)

        NSLayoutConstraint.activate([
            hideButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            hideButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            hideButton.widthAnchor.constraint(equalToConstant: 28),
            hideButton.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Setup scroll view
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder

        // Setup outline view with source list style
        outlineView.style = .sourceList
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.selectionHighlightStyle = .regular
        outlineView.allowsEmptySelection = true
        outlineView.headerView = nil
        outlineView.allowsMultipleSelection = false
        outlineView.floatsGroupRows = false
        outlineView.rowHeight = 24

        // Register for dragged types on outline view
        outlineView.registerForDraggedTypes([.fileURL])

        // Setup context menu
        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Item"))
        column.width = 200
        outlineView.addTableColumn(column)

        scrollView.documentView = outlineView
        addSubview(toolbar)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 38),

            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @objc private func handleHideSidebar() {
        NotificationCenter.default.post(name: .toggleSidebar, object: nil)
    }

    // MARK: - Load Items

    private func loadItems() {
        recentsItems.removeAll()
        favoritesItems.removeAll()
        locationsItems.removeAll()
        tagsItems.removeAll()
        
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        
        // Recents
        recentsItems.append(SidebarItem(
            title: "Recents",
            url: URL(string: "recents://"),
            section: .recents,
            iconName: "clock"
        ))
        
        // Favorites
        favoritesItems.append(SidebarItem(
            title: "Applications",
            url: URL(fileURLWithPath: "/Applications"),
            section: .favorites,
            iconName: "a.square"
        ))
        
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        favoritesItems.append(SidebarItem(
            title: "Documents",
            url: documentsURL,
            section: .favorites,
            iconName: "doc"
        ))
        
        let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        favoritesItems.append(SidebarItem(
            title: "Downloads",
            url: downloadsURL,
            section: .favorites,
            iconName: "arrow.down.circle"
        ))
        
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        favoritesItems.append(SidebarItem(
            title: "Desktop",
            url: desktopURL,
            section: .favorites,
            iconName: "menubar.dock.rectangle"
        ))
        
        let picturesURL = homeURL.appendingPathComponent("Pictures")
        if FileManager.default.fileExists(atPath: picturesURL.path) {
            favoritesItems.append(SidebarItem(
                title: "Pictures",
                url: picturesURL,
                section: .favorites,
                iconName: "photo"
            ))
        }
        
        let musicURL = homeURL.appendingPathComponent("Music")
        if FileManager.default.fileExists(atPath: musicURL.path) {
            favoritesItems.append(SidebarItem(
                title: "Music",
                url: musicURL,
                section: .favorites,
                iconName: "music.note"
            ))
        }
        
        let moviesURL = homeURL.appendingPathComponent("Movies")
        if FileManager.default.fileExists(atPath: moviesURL.path) {
            favoritesItems.append(SidebarItem(
                title: "Movies",
                url: moviesURL,
                section: .favorites,
                iconName: "film"
            ))
        }
        
        // Add custom shortcuts
        let shortcuts = settings.sidebarShortcuts
        for url in shortcuts {
            favoritesItems.append(SidebarItem(
                title: url.lastPathComponent,
                url: url,
                section: .favorites,
                iconName: "folder"
            ))
        }
        
        // Locations
        // iCloud Drive
        let iCloudURL = homeURL.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: iCloudURL.path) {
            locationsItems.append(SidebarItem(
                title: "iCloud Drive",
                url: iCloudURL,
                section: .locations,
                iconName: "icloud"
            ))
        }

        // Home
        locationsItems.append(SidebarItem(
            title: homeURL.lastPathComponent,
            url: homeURL,
            section: .locations,
            iconName: "house"
        ))

        // Macintosh HD (root volume)
        let rootURL = URL(fileURLWithPath: "/")
        locationsItems.append(SidebarItem(
            title: "Macintosh HD",
            url: rootURL,
            section: .locations,
            iconName: "internaldrive"
        ))

        // External drives - dynamically show mounted volumes
        let volumeURLs = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [])
        for volumeURL in volumeURLs ?? [] {
            // Skip root and home
            if volumeURL.path == "/" || volumeURL.path == homeURL.path { continue }

            let volumeName = volumeURL.lastPathComponent
            // Check if it's a removable/external volume
            if let resourceValues = try? volumeURL.resourceValues(forKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey]),
               resourceValues.volumeIsRemovable == true || resourceValues.volumeIsEjectable == true {
                locationsItems.append(SidebarItem(
                    title: volumeName,
                    url: volumeURL,
                    section: .locations,
                    iconName: "externaldrive"
                ))
            }
        }
        
        // Tags - using SidebarTags
        for (name, color) in SidebarTags.values {
            tagsItems.append(SidebarItem(
                title: name,
                url: URL(string: "tag://\(name)"),
                section: .tags,
                iconName: "circle.fill",
                tagColor: color
            ))
        }
        
        outlineView.reloadData()

        // Expand all sections
        for section in SidebarSection.allCases {
            outlineView.expandItem(section)
        }
    }

    // MARK: - Selection

    func selectItem(for url: URL) {
        // Find the item index
        var foundIndex: Int?
        var row = 0
        
        for section in SidebarSection.allCases {
            // Count section header row
            if section != .recents {
                row += 1
            }
            
            let sectionItems: [SidebarItem]
            switch section {
            case .recents: sectionItems = recentsItems
            case .favorites: sectionItems = favoritesItems
            case .locations: sectionItems = locationsItems
            case .tags: sectionItems = tagsItems
            }
            
            for item in sectionItems {
                if item.url == url {
                    foundIndex = row
                    break
                }
                row += 1
            }
            
            if foundIndex != nil { break }
        }
        
        if let index = foundIndex {
            outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }
}

// MARK: - NSOutlineViewDataSource

extension SidebarView: NSOutlineViewDataSource {
    
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let section = item as? SidebarSection {
            switch section {
            case .recents: return recentsItems.count
            case .favorites: return favoritesItems.count
            case .locations: return locationsItems.count
            case .tags: return tagsItems.count
            }
        }
        
        // Root level - all sections
        // Recents doesn't show as a section header
        return SidebarSection.allCases.count - (recentsItems.isEmpty ? 1 : 0)
    }
    
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let section = item as? SidebarSection {
            switch section {
            case .recents: return recentsItems[index]
            case .favorites: return favoritesItems[index]
            case .locations: return locationsItems[index]
            case .tags: return tagsItems[index]
            }
        }
        
        // Root level - return sections
        var sectionIndex = index
        if recentsItems.isEmpty {
            sectionIndex += 1
        }
        return SidebarSection.allCases[sectionIndex]
    }
    
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        // Section headers are not expandable (they act as labels)
        if item is SidebarSection {
            return false
        }
        return false
    }
    
    // MARK: - Drag and Drop
    
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        // Allow dragging sidebar items to reorder
        guard let sidebarItem = item as? SidebarItem else { return nil }
        guard sidebarItem.section == .favorites else { return nil }
        
        let data = try? NSKeyedArchiver.archivedData(withRootObject: ["title": sidebarItem.title, "url": sidebarItem.url?.path ?? ""], requiringSecureCoding: true)
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(data ?? Data(), forType: .string)
        return pasteboardItem
    }
    
    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems items: [Any]) {
        // Start drag session
    }
    
    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        // Check if dropping a file URL to add as favorite
        if let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            // Check if all URLs are directories
            let allDirectories = urls.allSatisfy { url in
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                return isDirectory
            }
            
            if allDirectories {
                // Show copy indicator
                if let section = item as? SidebarSection, section == .favorites {
                    return .copy
                }
                // Drop on favorites section
                if index == -1 {
                    return .copy
                }
            }
        }
        
        return []
    }
    
    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }
        
        // Check if dropping on favorites section
        if let section = item as? SidebarSection, section == .favorites {
            for url in urls {
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                if isDirectory {
                    settings.addSidebarShortcut(url)
                    onAddFavorite?(url)
                }
            }
            loadItems()
            return true
        }
        
        return false
    }
}

// MARK: - NSOutlineViewDelegate

extension SidebarView: NSOutlineViewDelegate {
    
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let section = item as? SidebarSection {
            // Section header
            let view = NSTableCellView()
            
            let textField = NSTextField(labelWithString: section.title)
            textField.font = .systemFont(ofSize: 11, weight: .semibold)
            textField.textColor = .secondaryLabelColor
            textField.translatesAutoresizingMaskIntoConstraints = false
            
            view.addSubview(textField)
            
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
                textField.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            ])
            
            return view
        }
        
        if let sidebarItem = item as? SidebarItem {
            let identifier = NSUserInterfaceItemIdentifier("SidebarCell")
            var cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView
            
            if cell == nil {
                cell = NSTableCellView()
                cell?.identifier = identifier
                
                let imageView = NSImageView()
                imageView.translatesAutoresizingMaskIntoConstraints = false
                cell?.addSubview(imageView)
                cell?.imageView = imageView
                
                let textField = NSTextField()
                textField.isEditable = false
                textField.isBordered = false
                textField.backgroundColor = .clear
                textField.font = .systemFont(ofSize: 12)
                textField.translatesAutoresizingMaskIntoConstraints = false
                cell?.addSubview(textField)
                cell?.textField = textField
                
                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 4),
                    imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 18),
                    imageView.heightAnchor.constraint(equalToConstant: 18),
                    
                    textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                    textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                    textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
                ])
            }
            
            // Set icon
            if let tagColor = sidebarItem.tagColor {
                // Create colored icon for tags - 10pt size with proper color
                if let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: sidebarItem.title) {
                    let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
                    let symbolImage = image.withSymbolConfiguration(config)
                    // Apply color using contentTintColor
                    cell?.imageView?.image = symbolImage
                    cell?.imageView?.contentTintColor = tagColor
                }
            } else {
                // Regular items - 16pt size
                let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
                cell?.imageView?.image = sidebarItem.icon?.withSymbolConfiguration(config)
            }
            
            cell?.textField?.stringValue = sidebarItem.title
            
            return cell
        }
        
        return nil
    }
    
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        // Don't select section headers
        if item is SidebarSection {
            return false
        }
        return true
    }
    
    func outlineViewSelectionDidChange(_ notification: Notification) {
        let selectedRow = outlineView.selectedRow
        guard selectedRow >= 0 else { return }
        
        if let item = outlineView.item(atRow: selectedRow) as? SidebarItem {
            if let url = item.url {
                // Handle special URLs
                if url.scheme == "recents" {
                    // Show recents - use a special notification
                    NotificationCenter.default.post(
                        name: .sidebarShowRecents,
                        object: nil
                    )
                    return
                }
                if url.scheme == "tag" {
                    // Show tagged items
                    let tagName = url.host ?? url.lastPathComponent
                    NotificationCenter.default.post(
                        name: .sidebarShowTag,
                        object: nil,
                        userInfo: ["tagName": tagName]
                    )
                    return
                }
                onItemSelect?(url)
            }
        }
    }
    
    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if item is SidebarSection {
            return 24
        }
        return 24
    }
}

// MARK: - Sidebar Notifications

extension Notification.Name {
    static let sidebarShowRecents = Notification.Name("PathPane.sidebarShowRecents")
    static let sidebarShowTag = Notification.Name("PathPane.sidebarShowTag")
    static let toggleSidebar = Notification.Name("PathPane.toggleSidebar")
}

// MARK: - NSMenuDelegate

extension SidebarView: NSMenuDelegate {
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        
        let row = outlineView.clickedRow
        guard row >= 0 else { return }
        
        guard let item = outlineView.item(atRow: row) as? SidebarItem else { return }
        
        // Open
        let openItem = NSMenuItem(title: "Open", action: #selector(openSidebarItem(_:)), keyEquivalent: "")
        openItem.target = self
        openItem.representedObject = item
        menu.addItem(openItem)
        
        // Open in New Tab
        let newTabItem = NSMenuItem(title: "Open in New Tab", action: #selector(openInNewTab(_:)), keyEquivalent: "")
        newTabItem.target = self
        newTabItem.representedObject = item
        menu.addItem(newTabItem)
        
        // Only show remove for custom shortcuts
        if item.section == .favorites {
            let shortcuts = settings.sidebarShortcuts
            if let url = item.url, shortcuts.contains(url) {
                menu.addItem(NSMenuItem.separator())
                let removeItem = NSMenuItem(title: "Remove from Sidebar", action: #selector(removeShortcut(_:)), keyEquivalent: "")
                removeItem.target = self
                removeItem.representedObject = url
                menu.addItem(removeItem)
            }
        }
        
        // Show in Finder
        if item.url != nil && item.url?.isFileURL == true {
            menu.addItem(NSMenuItem.separator())
            let revealItem = NSMenuItem(title: "Reveal in Finder", action: #selector(revealInFinder(_:)), keyEquivalent: "")
            revealItem.target = self
            revealItem.representedObject = item.url
            menu.addItem(revealItem)
        }
    }
    
    @objc private func openSidebarItem(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? SidebarItem,
              let url = item.url else { return }
        onItemSelect?(url)
    }
    
    @objc private func openInNewTab(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? SidebarItem,
              let url = item.url,
              url.isFileURL else { return }
        // TODO: Implement open in new tab
        onItemSelect?(url)
    }
    
    @objc private func removeShortcut(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        settings.removeSidebarShortcut(url)
        onRemoveFavorite?(url)
        loadItems()
    }
    
    @objc private func revealInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

