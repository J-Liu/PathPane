// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Sidebar Item

struct SidebarItem {
    let title: String
    let url: URL
    let icon: NSImage?
    let isSeparator: Bool
    let isShortcut: Bool

    init(title: String, url: URL, icon: NSImage? = nil, isShortcut: Bool = false) {
        self.title = title
        self.url = url
        self.icon = icon
        self.isSeparator = false
        self.isShortcut = isShortcut
    }

    private init(separator: Bool) {
        self.title = ""
        self.url = URL(fileURLWithPath: "/__separator__")
        self.icon = nil
        self.isSeparator = true
        self.isShortcut = false
    }

    static func separator() -> SidebarItem {
        return SidebarItem(separator: true)
    }

    static func isSeparator(_ item: SidebarItem) -> Bool {
        return item.isSeparator
    }
}

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?

    private var items: [SidebarItem] = []
    private let tableView = NSTableView()
    private let settings = SettingsManager.shared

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

        // Setup scroll view
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        // Setup table view
        tableView.style = .sourceList
        tableView.dataSource = self
        tableView.delegate = self
        tableView.selectionHighlightStyle = .regular
        tableView.allowsEmptySelection = true
        tableView.headerView = nil
        tableView.registerForDraggedTypes([.fileURL])

        // Setup context menu
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Item"))
        column.width = 200
        tableView.addTableColumn(column)

        scrollView.documentView = tableView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Enable drag and drop on the view itself
        registerForDraggedTypes([.fileURL])
    }

    // MARK: - Load Items

    private func loadItems() {
        items.removeAll()

        // Favorites
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        items.append(SidebarItem(title: "Desktop", url: desktopURL, icon: NSImage(systemSymbolName: "folder", accessibilityDescription: nil)))

        let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        items.append(SidebarItem(title: "Downloads", url: downloadsURL, icon: NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)))

        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        items.append(SidebarItem(title: "Documents", url: documentsURL, icon: NSImage(systemSymbolName: "doc", accessibilityDescription: nil)))

        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        items.append(SidebarItem(title: "Home", url: homeURL, icon: NSImage(systemSymbolName: "house", accessibilityDescription: nil)))

        let applicationsURL = URL(fileURLWithPath: "/Applications")
        items.append(SidebarItem(title: "Applications", url: applicationsURL, icon: NSImage(systemSymbolName: "app", accessibilityDescription: nil)))

        // Separator
        items.append(SidebarItem.separator())

        // iCloud Drive
        if let iCloudURL = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents") {
            items.append(SidebarItem(title: "iCloud Drive", url: iCloudURL, icon: NSImage(systemSymbolName: "icloud", accessibilityDescription: nil)))
            items.append(SidebarItem.separator())
        }

        // Network
        let networkURL = URL(fileURLWithPath: "/Network")
        items.append(SidebarItem(title: "Network", url: networkURL, icon: NSImage(systemSymbolName: "network", accessibilityDescription: nil)))

        // Root
        let rootURL = URL(fileURLWithPath: "/")
        items.append(SidebarItem(title: "Root", url: rootURL, icon: NSImage(systemSymbolName: "internaldrive", accessibilityDescription: nil)))

        // Separator before shortcuts
        let shortcuts = settings.sidebarShortcuts
        if !shortcuts.isEmpty {
            items.append(SidebarItem.separator())

            // Add shortcuts
            for url in shortcuts {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                items.append(SidebarItem(title: url.lastPathComponent, url: url, icon: icon, isShortcut: true))
            }
        }

        tableView.reloadData()
    }

    // MARK: - Selection

    func selectItem(for url: URL) {
        if let index = items.firstIndex(where: { !$0.isSeparator && $0.url == url }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    // MARK: - Drag and Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.canReadItem(withDataConformingToTypes: [NSPasteboard.PasteboardType.fileURL.rawValue]) {
            return .copy
        }
        return []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        for url in urls {
            // Add to shortcuts
            settings.addSidebarShortcut(url)
        }

        loadItems()
        return true
    }
}

// MARK: - NSTableViewDataSource

extension SidebarView: NSTableViewDataSource {

    func numberOfRows(in tableView: NSTableView) -> Int {
        return items.count
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        // Allow dropping to create shortcuts
        return .copy
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let pasteboard = info.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        for url in urls {
            settings.addSidebarShortcut(url)
        }

        loadItems()
        return true
    }
}

// MARK: - NSTableViewDelegate

extension SidebarView: NSTableViewDelegate {

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return !items[row].isSeparator
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]

        if item.isSeparator {
            // Create separator view
            let cell = NSTableCellView()
            let separator = NSView()
            separator.translatesAutoresizingMaskIntoConstraints = false
            separator.wantsLayer = true
            separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
            cell.addSubview(separator)

            NSLayoutConstraint.activate([
                separator.heightAnchor.constraint(equalToConstant: 1),
                separator.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
                separator.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -12),
                separator.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

            return cell
        }

        let identifier = NSUserInterfaceItemIdentifier("SidebarCell")
        var cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView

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
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 8),
                imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),

                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 8),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }

        cell?.imageView?.image = item.icon
        cell?.imageView?.image?.size = NSSize(width: 16, height: 16)
        cell?.textField?.stringValue = item.title

        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0 && selectedRow < items.count else { return }

        let item = items[selectedRow]
        if !item.isSeparator {
            onItemSelect?(item.url)
        }
    }
}

// MARK: - NSMenuDelegate

extension SidebarView: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Clear existing items
        menu.removeAllItems()

        // Get the row under mouse
        let point = tableView.window?.mouseLocationOutsideOfEventStream ?? NSPoint.zero
        let tablePoint = tableView.convert(point, from: nil)
        let row = tableView.row(at: tablePoint)

        guard row >= 0 && row < items.count else { return }

        let item = items[row]
        if item.isSeparator || !item.isShortcut {
            return
        }

        // Add remove item
        let removeItem = NSMenuItem(title: "Remove", action: #selector(removeShortcut(_:)), keyEquivalent: "")
        removeItem.representedObject = item.url
        menu.addItem(removeItem)
    }

    @objc private func removeShortcut(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        settings.removeSidebarShortcut(url)
        loadItems()
    }
}