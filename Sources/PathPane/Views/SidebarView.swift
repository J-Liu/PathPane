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
    private let stackView = NSStackView()
    private let settings = SettingsManager.shared

    // Selection tracking
    private var selectedRowView: SidebarRowView?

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
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.controlBackgroundColor

        // Setup stack view with padding
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 0
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)

        scrollView.documentView = stackView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.widthAnchor.constraint(equalTo: scrollView.widthAnchor)
        ])
    }

    // MARK: - Load Items

    private func loadItems() {
        // Clear existing content
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let homeURL = FileManager.default.homeDirectoryForCurrentUser

        // Recents (single item, no section header)
        let recentsRow = createRow(title: "Recents", symbol: "clock", isTag: false, tagColor: nil) { [weak self] in
            self?.handleRecentsSelect()
        }
        stackView.addArrangedSubview(recentsRow)

        addSpacing(4)

        // Favorites Section
        let favoritesLabel = createSectionLabel(title: "Favorites")
        stackView.addArrangedSubview(favoritesLabel)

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
            if FileManager.default.fileExists(atPath: path) {
                let label = FavoriteFolders.label(for: path)
                let url = URL(fileURLWithPath: path)
                let row = createRow(title: label.name, symbol: label.symbol, isTag: false, tagColor: nil) { [weak self] in
                    self?.handleItemSelect(url: url)
                }
                stackView.addArrangedSubview(row)
            }
        }

        // Add custom shortcuts
        for url in settings.sidebarShortcuts {
            let row = createRow(title: url.lastPathComponent, symbol: "folder", isTag: false, tagColor: nil) { [weak self] in
                self?.handleItemSelect(url: url)
            }
            stackView.addArrangedSubview(row)
        }

        addSpacing(4)

        // Locations Section
        let locationsLabel = createSectionLabel(title: "Locations")
        stackView.addArrangedSubview(locationsLabel)

        // iCloud Drive
        let iCloudPath = homeURL.path + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: iCloudPath) {
            let iCloudURL = URL(fileURLWithPath: iCloudPath)
            let iCloudRow = createRow(title: "iCloud Drive", symbol: "icloud", isTag: false, tagColor: nil) { [weak self] in
                self?.handleItemSelect(url: iCloudURL)
            }
            stackView.addArrangedSubview(iCloudRow)
        }

        // User home directory
        let homeRow = createRow(title: (homeURL.path as NSString).lastPathComponent, symbol: "house", isTag: false, tagColor: nil) { [weak self] in
            self?.handleItemSelect(url: homeURL)
        }
        stackView.addArrangedSubview(homeRow)

        // Macintosh HD
        let rootURL = URL(fileURLWithPath: "/")
        let rootRow = createRow(title: "Macintosh HD", symbol: "internaldrive", isTag: false, tagColor: nil) { [weak self] in
            self?.handleItemSelect(url: rootURL)
        }
        stackView.addArrangedSubview(rootRow)

        addSpacing(4)

        // Tags Section
        let tagsLabel = createSectionLabel(title: "Tags")
        stackView.addArrangedSubview(tagsLabel)

        // Tags items
        for (name, color) in SidebarTags.values {
            let row = createRow(title: name, symbol: "circle.fill", isTag: true, tagColor: color) { [weak self] in
                self?.handleTagSelect(tag: name)
            }
            stackView.addArrangedSubview(row)
        }
    }

    private func addSpacing(_ height: CGFloat) {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: height).isActive = true
        stackView.addArrangedSubview(spacer)
    }

    // MARK: - Create UI Elements

    private func createSectionLabel(title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func createRow(title: String, symbol: String, isTag: Bool, tagColor: NSColor?, action: @escaping () -> Void) -> SidebarRowView {
        let row = SidebarRowView()
        row.configure(title: title, symbol: symbol, isTag: isTag, tagColor: tagColor)
        row.onSelect = action
        row.onSelectionChange = { [weak self, weak row] in
            self?.updateSelection(row)
        }
        return row
    }

    // MARK: - Selection

    private func updateSelection(_ newRow: SidebarRowView?) {
        selectedRowView?.isSelected = false
        selectedRowView = newRow
        selectedRowView?.isSelected = true
    }

    func selectItem(for url: URL) {
        // Implementation for external selection
    }

    // MARK: - Actions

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

    private var titleLabel: NSTextField!
    private var iconView: NSImageView!
    private var widthConstraint: NSLayoutConstraint?

    var isSelected: Bool = false {
        didSet { updateSelectionState() }
    }

    var onSelect: (() -> Void)?
    var onSelectionChange: (() -> Void)?

    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        // Set width to match superview when added to stack view
        if let superview = superview {
            widthConstraint?.isActive = false
            widthConstraint = widthAnchor.constraint(equalTo: superview.widthAnchor)
            widthConstraint?.isActive = true
        }
    }

    private func setupView() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)
        self.iconView = iconView

        let titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.isBezeled = false
        titleLabel.isEditable = false
        titleLabel.drawsBackground = false
        addSubview(titleLabel)
        self.titleLabel = titleLabel

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(title: String, symbol: String, isTag: Bool, tagColor: NSColor?) {
        titleLabel.stringValue = title

        let pointSize: CGFloat = isTag ? 10 : 20
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)

        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            iconView.image = image.withSymbolConfiguration(config)
            // Use tag color for tags, otherwise use system blue (accent color)
            if let color = tagColor {
                iconView.contentTintColor = color
            } else {
                iconView.contentTintColor = NSColor.controlAccentColor
            }
        }
    }

    private func updateSelectionState() {
        if isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            // Invert icon color on selection for contrast
            iconView.contentTintColor = NSColor.white
            titleLabel.textColor = NSColor.white
        } else {
            layer?.backgroundColor = nil
            // Restore original colors
            titleLabel.textColor = NSColor.labelColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea = trackingArea {
            removeTrackingArea(trackingArea)
        }
        let newTrackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(newTrackingArea)
        trackingArea = newTrackingArea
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