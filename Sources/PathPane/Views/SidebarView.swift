// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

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

    init(type: SidebarItemType, title: String, symbol: String = "", tagColor: NSColor? = nil, action: (() -> Void)? = nil) {
        self.type = type
        self.title = title
        self.symbol = symbol
        self.tagColor = tagColor
        self.action = action
    }
}

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?
    var onRecentsSelect: (() -> Void)?
    var onTagSelect: ((String) -> Void)?

    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let settings = SettingsManager.shared

    private var items: [SidebarItem] = []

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

        // Setup table view as source list
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.style = .sourceList
        tableView.headerView = nil
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.rowHeight = 28
        tableView.intercellSpacing = NSSize(width: 0, height: 4)

        // Add column
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.width = 200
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
    }

    // MARK: - Load Items

    private func loadItems() {
        items.removeAll()

        let homeURL = FileManager.default.homeDirectoryForCurrentUser

        // Recents
        items.append(SidebarItem(type: .item, title: "Recents", symbol: "clock", action: { [weak self] in
            self?.onRecentsSelect?()
        }))

        // Favorites Section
        items.append(SidebarItem(type: .header, title: "Favorites"))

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
            }
        }

        // Custom shortcuts
        for url in settings.sidebarShortcuts {
            items.append(SidebarItem(type: .item, title: url.lastPathComponent, symbol: "folder", action: { [weak self] in
                self?.onItemSelect?(url)
            }))
        }

        // Locations Section
        items.append(SidebarItem(type: .header, title: "Locations"))

        // iCloud Drive
        let iCloudPath = homeURL.path + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: iCloudPath) {
            let iCloudURL = URL(fileURLWithPath: iCloudPath)
            items.append(SidebarItem(type: .item, title: "iCloud Drive", symbol: "icloud", action: { [weak self] in
                self?.onItemSelect?(iCloudURL)
            }))
        }

        // User home
        items.append(SidebarItem(type: .item, title: (homeURL.path as NSString).lastPathComponent, symbol: "house", action: { [weak self] in
            self?.onItemSelect?(homeURL)
        }))

        // Macintosh HD
        let rootURL = URL(fileURLWithPath: "/")
        items.append(SidebarItem(type: .item, title: "Macintosh HD", symbol: "internaldrive", action: { [weak self] in
            self?.onItemSelect?(rootURL)
        }))

        // Tags Section
        items.append(SidebarItem(type: .header, title: "Tags"))

        for (name, color) in SidebarTags.values {
            items.append(SidebarItem(type: .item, title: name, symbol: "circle.fill", tagColor: color, action: { [weak self] in
                self?.onTagSelect?(name)
            }))
        }

        tableView.reloadData()
    }

    func selectItem(for url: URL) {
        // Find and select the item for this URL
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
                    textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor),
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
            textField.font = .systemFont(ofSize: 14, weight: .medium)
            cell?.textField = textField
            cell?.addSubview(textField)

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 8),
                imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 20),
                imageView.heightAnchor.constraint(equalToConstant: 20),

                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }

        cell?.textField?.stringValue = item.title

        // Configure icon
        let pointSize: CGFloat = item.tagColor != nil ? 14 : 20
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        if let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title) {
            cell?.imageView?.image = image.withSymbolConfiguration(config)
            cell?.imageView?.contentTintColor = item.tagColor ?? NSColor.controlAccentColor
        }

        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowIdentifier = NSUserInterfaceItemIdentifier("RowView")
        var rowView = tableView.makeView(withIdentifier: rowIdentifier, owner: self) as? SidebarRowView

        if rowView == nil {
            rowView = SidebarRowView()
            rowView?.identifier = rowIdentifier
        }

        rowView?.isGroupRow = items[row].type == .header
        return rowView
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < items.count else { return }
        items[selectedRow].action?()
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard row < items.count else { return false }
        return items[row].type == .item
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < items.count else { return 28 }
        if items[row].type == .header {
            return 20
        }
        return 28
    }
}

// MARK: - Sidebar Row View

class SidebarRowView: NSTableRowView {

    var isGroupRow: Bool = false
    private var storedTagColor: NSColor?

    override func drawSelection(in dirtyRect: NSRect) {
        if isGroupRow { return }

        let selectionRect = NSRect(x: 4, y: 2, width: bounds.width - 8, height: bounds.height - 4)
        let path = NSBezierPath(roundedRect: selectionRect, xRadius: 6, yRadius: 6)
        NSColor.controlAccentColor.setFill()
        path.fill()
    }

    override var isSelected: Bool {
        didSet {
            updateAppearance()
        }
    }

    private func updateAppearance() {
        guard let cell = subviews.first as? NSTableCellView else { return }

        if isSelected {
            cell.textField?.textColor = .white
            cell.textField?.font = .systemFont(ofSize: 14, weight: .bold)
            cell.imageView?.contentTintColor = .white
        } else {
            cell.textField?.textColor = .labelColor
            cell.textField?.font = .systemFont(ofSize: 14, weight: .medium)
        }
    }

    func setTagColor(_ color: NSColor?) {
        storedTagColor = color
        if !isSelected, let color = color {
            subviews.first?.subviews.compactMap { $0 as? NSImageView }.first?.contentTintColor = color
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let toggleSidebar = Notification.Name("PathPane.toggleSidebar")
    static let showRecents = Notification.Name("PathPane.showRecents")
    static let showTagFiles = Notification.Name("PathPane.showTagFiles")
}