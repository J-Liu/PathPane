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
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // Setup scroll view
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.windowBackgroundColor
        // Remove default content insets
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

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

        // Scroll to top immediately after layout
        layoutSubtreeIfNeeded()
        scrollToTop()
    }

    private func scrollToTop() {
        let contentHeight = stackView.bounds.height
        let visibleHeight = scrollView.bounds.height
        if contentHeight > visibleHeight {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: contentHeight - visibleHeight))
        } else {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: 0))
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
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
    private var selectionBackgroundView: NSView!
    private var widthConstraint: NSLayoutConstraint?

    private var currentSymbol: String = ""
    private var currentIsTag: Bool = false
    private var currentTagColor: NSColor?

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

        // Selection background (rounded rectangle)
        let selectionBackgroundView = NSView()
        selectionBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        selectionBackgroundView.wantsLayer = true
        selectionBackgroundView.layer?.cornerRadius = 6
        selectionBackgroundView.isHidden = true
        addSubview(selectionBackgroundView)
        self.selectionBackgroundView = selectionBackgroundView

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)
        self.iconView = iconView

        let titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.isBezeled = false
        titleLabel.isEditable = false
        titleLabel.drawsBackground = false
        addSubview(titleLabel)
        self.titleLabel = titleLabel

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),

            // Selection background with padding (relative to row edges)
            selectionBackgroundView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            selectionBackgroundView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionBackgroundView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            selectionBackgroundView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(title: String, symbol: String, isTag: Bool, tagColor: NSColor?) {
        titleLabel.stringValue = title
        currentSymbol = symbol
        currentIsTag = isTag
        currentTagColor = tagColor

        updateIcon()
    }

    private func updateIcon() {
        let pointSize: CGFloat = currentIsTag ? 12 : 20
        let weight: NSFont.Weight = isSelected ? .bold : .medium
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)

        if let image = NSImage(systemSymbolName: currentSymbol, accessibilityDescription: titleLabel.stringValue) {
            iconView.image = image.withSymbolConfiguration(config)

            if isSelected {
                iconView.contentTintColor = NSColor.white
            } else if let color = currentTagColor {
                iconView.contentTintColor = color
            } else {
                iconView.contentTintColor = NSColor.controlAccentColor
            }
        }
    }

    private func updateSelectionState() {
        if isSelected {
            selectionBackgroundView.isHidden = false
            selectionBackgroundView.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            titleLabel.textColor = NSColor.white
            titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        } else {
            selectionBackgroundView.isHidden = true
            selectionBackgroundView.layer?.backgroundColor = nil
            titleLabel.textColor = NSColor.labelColor
            titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        }
        updateIcon()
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
            selectionBackgroundView.isHidden = false
            selectionBackgroundView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        if !isSelected {
            selectionBackgroundView.isHidden = true
            selectionBackgroundView.layer?.backgroundColor = nil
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