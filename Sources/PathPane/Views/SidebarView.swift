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

// MARK: - Sidebar View

@MainActor
class SidebarView: NSView {

    // MARK: - Properties

    var onItemSelect: ((URL) -> Void)?
    var onRecentsSelect: (() -> Void)?
    var onTagSelect: ((String) -> Void)?

    private let scrollView = NSScrollView()
    private let contentView = NSView()
    private let settings = SettingsManager.shared

    // Selection tracking
    private var selectedRowView: SidebarRowView?
    private var selectedSection: String?
    private var selectedIdentifier: String?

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
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = contentView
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
        // Clear existing content
        contentView.subviews.forEach { $0.removeFromSuperview() }

        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        var yOffset: CGFloat = 0

        // Top toolbar with hide button
        let toolbar = createToolbar()
        toolbar.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 38)
        contentView.addSubview(toolbar)
        yOffset += 38

        // Recents (single item, no section header)
        let recentsRow = createRow(title: "Recents", symbol: "clock", identifier: "recents") { [weak self] in
            self?.handleRecentsSelect()
        }
        recentsRow.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
        recentsRow.section = "recents"
        recentsRow.itemIdentifier = "recents"
        contentView.addSubview(recentsRow)
        yOffset += 28

        // Favorites Section
        let favoritesLabel = createSectionLabel(title: "Favorites")
        favoritesLabel.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 20)
        contentView.addSubview(favoritesLabel)
        yOffset += 24

        // Favorites items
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
            let label = FavoriteFolders.label(for: path)
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                let row = createRow(title: label.name, symbol: label.symbol, identifier: path) { [weak self] in
                    self?.handleItemSelect(url: url)
                }
                row.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
                row.section = "favorites"
                row.itemIdentifier = path
                contentView.addSubview(row)
                yOffset += 24
            }
        }

        // Add custom shortcuts
        for url in settings.sidebarShortcuts {
            let row = createRow(title: url.lastPathComponent, symbol: "folder", identifier: url.path) { [weak self] in
                self?.handleItemSelect(url: url)
            }
            row.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
            row.section = "favorites"
            row.itemIdentifier = url.path
            contentView.addSubview(row)
            yOffset += 24
        }

        yOffset += 4 // Spacing between sections

        // Locations Section
        let locationsLabel = createSectionLabel(title: "Locations")
        locationsLabel.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 20)
        contentView.addSubview(locationsLabel)
        yOffset += 24

        // iCloud Drive
        let iCloudURL = homeURL.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: iCloudURL.path) {
            let row = createRow(title: "iCloud Drive", symbol: "icloud", identifier: iCloudURL.path) { [weak self] in
                self?.handleItemSelect(url: iCloudURL)
            }
            row.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
            row.section = "locations"
            row.itemIdentifier = iCloudURL.path
            contentView.addSubview(row)
            yOffset += 24
        }

        // Home
        let homeRow = createRow(title: homeURL.lastPathComponent, symbol: "house", identifier: homeURL.path) { [weak self] in
            self?.handleItemSelect(url: homeURL)
        }
        homeRow.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
        homeRow.section = "locations"
        homeRow.itemIdentifier = homeURL.path
        contentView.addSubview(homeRow)
        yOffset += 24

        // Macintosh HD
        let rootURL = URL(fileURLWithPath: "/")
        let rootRow = createRow(title: "Macintosh HD", symbol: "internaldrive", identifier: "/") { [weak self] in
            self?.handleItemSelect(url: rootURL)
        }
        rootRow.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
        rootRow.section = "locations"
        rootRow.itemIdentifier = "/"
        contentView.addSubview(rootRow)
        yOffset += 24

        // External drives
        let volumeURLs = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [])
        for volumeURL in volumeURLs ?? [] {
            if volumeURL.path == "/" || volumeURL.path == homeURL.path { continue }

            if let resourceValues = try? volumeURL.resourceValues(forKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey]),
               resourceValues.volumeIsRemovable == true || resourceValues.volumeIsEjectable == true {
                let volumeName = volumeURL.lastPathComponent
                let row = createRow(title: volumeName, symbol: "externaldrive", identifier: volumeURL.path) { [weak self] in
                    self?.handleItemSelect(url: volumeURL)
                }
                row.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
                row.section = "locations"
                row.itemIdentifier = volumeURL.path
                contentView.addSubview(row)
                yOffset += 24
            }
        }

        yOffset += 4 // Spacing between sections

        // Tags Section
        let tagsLabel = createSectionLabel(title: "Tags")
        tagsLabel.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 20)
        contentView.addSubview(tagsLabel)
        yOffset += 24

        // Tags items
        for (name, color) in SidebarTags.values {
            let row = createTagRow(title: name, color: color, identifier: "tag:\(name)") { [weak self] in
                self?.handleTagSelect(tag: name)
            }
            row.frame = NSRect(x: 0, y: yOffset, width: bounds.width, height: 24)
            row.section = "tags"
            row.itemIdentifier = "tag:\(name)"
            contentView.addSubview(row)
            yOffset += 24
        }

        // Update content view height
        let heightConstraint = contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: yOffset)
        heightConstraint.priority = .defaultHigh
        heightConstraint.isActive = true
    }

    // MARK: - Create UI Elements

    private func createToolbar() -> NSView {
        let toolbar = NSView()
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

        return toolbar
    }

    private func createSectionLabel(title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func createRow(title: String, symbol: String, identifier: String, action: @escaping () -> Void) -> SidebarRowView {
        let row = SidebarRowView()
        row.title = title
        row.symbol = symbol
        row.onSelect = action
        row.onSelectionChange = { [weak self, weak row] in
            self?.updateSelection(row)
        }
        return row
    }

    private func createTagRow(title: String, color: NSColor, identifier: String, action: @escaping () -> Void) -> SidebarRowView {
        let row = SidebarRowView()
        row.title = title
        row.symbol = "circle.fill"
        row.tagColor = color
        row.isTag = true
        row.onSelect = action
        row.onSelectionChange = { [weak self, weak row] in
            self?.updateSelection(row)
        }
        return row
    }

    // MARK: - Selection

    private func updateSelection(_ newRow: SidebarRowView?) {
        // Deselect previous
        selectedRowView?.isSelected = false
        selectedRowView = newRow
        selectedRowView?.isSelected = true
    }

    func selectItem(for url: URL) {
        let identifier = url.path
        for view in contentView.subviews {
            if let row = view as? SidebarRowView, row.itemIdentifier == identifier {
                updateSelection(row)
                return
            }
        }
    }

    // MARK: - Actions

    @objc private func handleHideSidebar() {
        NotificationCenter.default.post(name: .toggleSidebar, object: nil)
    }

    private func handleRecentsSelect() {
        onRecentsSelect?()
    }

    private func handleItemSelect(url: URL) {
        onItemSelect?(url)
    }

    private func handleTagSelect(tag: String) {
        onTagSelect?(tag)
    }
}

// MARK: - Sidebar Row View

class SidebarRowView: NSView {

    var title: String = "" {
        didSet { titleLabel?.stringValue = title }
    }

    var symbol: String = "" {
        didSet { updateIcon() }
    }

    var tagColor: NSColor?
    var isTag: Bool = false
    var section: String?
    var itemIdentifier: String?

    var isSelected: Bool = false {
        didSet { updateSelectionState() }
    }

    var onSelect: (() -> Void)?
    var onSelectionChange: (() -> Void)?

    private var titleLabel: NSTextField?
    private var iconView: NSImageView?
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)
        self.iconView = iconView

        let titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)
        self.titleLabel = titleLabel

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: isTag ? 10 : 16),
            iconView.heightAnchor.constraint(equalToConstant: isTag ? 10 : 16),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    private func updateIcon() {
        guard let iconView = iconView else { return }
        let config = NSImage.SymbolConfiguration(pointSize: isTag ? 10 : 16, weight: .regular)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(config)
        if let color = tagColor {
            iconView.contentTintColor = color
        }
    }

    private func updateSelectionState() {
        if isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            titleLabel?.textColor = .labelColor
        } else {
            layer?.backgroundColor = nil
            titleLabel?.textColor = .labelColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea = trackingArea {
            removeTrackingArea(trackingArea)
        }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        if !isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        if !isSelected {
            layer?.backgroundColor = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        onSelectionChange?()
        onSelect?()
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let toggleSidebar = Notification.Name("PathPane.toggleSidebar")
    static let showRecents = Notification.Name("PathPane.showRecents")
    static let showTagFiles = Notification.Name("PathPane.showTagFiles")
}