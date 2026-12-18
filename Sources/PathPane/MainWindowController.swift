// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
@preconcurrency import Quartz

// MARK: - Main Window Controller

class MainWindowController: NSWindowController {

    // MARK: - Properties

    private let tabManager = TabManager()
    private var toolbar: NSToolbar?
    private var tabBarView: TabBarView?
    private var dualPaneContainer: DualPaneContainerView?
    private var sidebarView: SidebarView?
    private var sidebarSplitView: NSSplitView?
    private var sidebarWidthConstraint: NSLayoutConstraint?
    private var contentSplitView: NSSplitView?
    private var statusBarView: StatusBarView?
    private var pathBarView: PathBarView?
    private var previewPanelView: PreviewPanelView?
    private var previewWidthConstraint: NSLayoutConstraint?
    
    // Toolbar views
    private var viewModeSegmentedControl: NSSegmentedControl?
    private var searchField: NSSearchField?
    
    // Key monitor
    private var keyMonitor: Any?

    // Sidebar visibility
    var isSidebarVisible: Bool {
        get { SettingsManager.shared.sidebarVisible }
        set {
            SettingsManager.shared.sidebarVisible = newValue
            updateSidebarVisibility()
        }
    }

    var isRightSidebarVisible: Bool {
        get { SettingsManager.shared.rightSidebarVisible }
        set {
            SettingsManager.shared.rightSidebarVisible = newValue
            updatePreviewVisibility()
        }
    }

    // Dual pane support
    var isDualPaneMode: Bool = false {
        didSet {
            dualPaneContainer?.isDualPaneMode = isDualPaneMode
        }
    }
    private var leftContentViewController: ContentViewController?
    private var rightContentViewController: ContentViewController?
    private var activePane: PanePosition = .left

    enum PanePosition {
        case left
        case right
    }
    
    // MARK: - Initialization
    
    init() {
        // Create window
        let windowSize = NSSize(width: 1050, height: 680)

        // Create window with unified toolbar style
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowSize.width, height: windowSize.height),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        // Set minimum size
        window.minSize = NSSize(width: 850, height: 470)

        // Configure unified toolbar
        window.toolbarStyle = .unified

        // Keep window in memory after closing to allow reopening via dock
        window.isReleasedWhenClosed = false

        super.init(window: window)

        // Set window delegate
        window.delegate = self

        // Setup toolbar
        setupToolbar(for: window)

        // Setup keyboard handlers
        setupKeyHandlers()

        // Setup notification observers
        setupNotificationObservers()

        // Restore dual pane mode
        isDualPaneMode = SettingsManager.shared.dualPaneMode

        // Setup split view with sidebar
        setupSplitView(for: window)

        // Load initial tab
        updateActiveTab()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - View Setup

    private func setupSplitView(for window: NSWindow) {
        guard let contentView = window.contentView else { return }

        // Create sidebar
        let sidebar = SidebarView()
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.onItemSelect = { [weak self] url in
            self?.navigateToURL(url)
        }
        sidebar.onRecentsSelect = { [weak self] in
            self?.showRecents()
        }
        sidebar.onTagSelect = { [weak self] tag in
            self?.showTag(tag)
        }
        self.sidebarView = sidebar

        // Set sidebar width constraint
        let sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: 150)
        sidebarWidthConstraint.priority = .defaultHigh
        sidebarWidthConstraint.isActive = true
        self.sidebarWidthConstraint = sidebarWidthConstraint

        // Create content container
        let contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // Create main content area (will contain dual pane and preview panel)
        let mainContentContainer = NSView()
        mainContentContainer.translatesAutoresizingMaskIntoConstraints = false

        // Create tab bar (only show when multiple tabs)
        let tabBar = TabBarView()
        tabBar.delegate = self
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.isHidden = true // Hidden by default, show when multiple tabs

        // Create dual pane container
        let dualPane = DualPaneContainerView()
        dualPane.translatesAutoresizingMaskIntoConstraints = false

        // Create preview panel
        let previewPanel = PreviewPanelView()
        previewPanel.translatesAutoresizingMaskIntoConstraints = false
        let previewWidthConstraint = previewPanel.widthAnchor.constraint(equalToConstant: 300)
        previewWidthConstraint.priority = .defaultHigh
        previewWidthConstraint.isActive = true
        self.previewWidthConstraint = previewWidthConstraint
        self.previewPanelView = previewPanel

        // Create split view for dual pane and preview
        let contentSplitView = NSSplitView()
        contentSplitView.translatesAutoresizingMaskIntoConstraints = false
        contentSplitView.dividerStyle = .thin
        contentSplitView.isVertical = true
        contentSplitView.addArrangedSubview(dualPane)
        contentSplitView.addArrangedSubview(previewPanel)
        self.contentSplitView = contentSplitView

        mainContentContainer.addSubview(contentSplitView)

        NSLayoutConstraint.activate([
            contentSplitView.topAnchor.constraint(equalTo: mainContentContainer.topAnchor),
            contentSplitView.leadingAnchor.constraint(equalTo: mainContentContainer.leadingAnchor),
            contentSplitView.trailingAnchor.constraint(equalTo: mainContentContainer.trailingAnchor),
            contentSplitView.bottomAnchor.constraint(equalTo: mainContentContainer.bottomAnchor)
        ])

        // Create path bar (breadcrumb navigation)
        let pathBar = PathBarView()
        pathBar.translatesAutoresizingMaskIntoConstraints = false
        pathBar.onPathClick = { [weak self] url in
            self?.navigateToURL(url)
        }
        self.pathBarView = pathBar

        // Create status bar with icon size slider
        let statusBar = StatusBarView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusBar.onIconSizeChange = { [weak self] size in
            self?.setIconSize(size)
        }

        contentContainer.addSubview(tabBar)
        contentContainer.addSubview(mainContentContainer)
        contentContainer.addSubview(pathBar)
        contentContainer.addSubview(statusBar)

        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 40),

            pathBar.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            pathBar.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            pathBar.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            pathBar.heightAnchor.constraint(equalToConstant: 28),

            statusBar.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            statusBar.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28),

            mainContentContainer.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            mainContentContainer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            mainContentContainer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            mainContentContainer.bottomAnchor.constraint(equalTo: pathBar.topAnchor)
        ])

        self.tabBarView = tabBar
        self.dualPaneContainer = dualPane
        self.statusBarView = statusBar

        // Create split view with thin divider
        let splitView = NSSplitView()
        splitView.translatesAutoresizingMaskIntoConstraints = false
        splitView.dividerStyle = .thin
        splitView.isVertical = true

        splitView.addArrangedSubview(sidebar)
        splitView.addArrangedSubview(contentContainer)

        contentView.addSubview(splitView)

        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: contentView.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        self.sidebarSplitView = splitView

        // Update tab bar
        updateTabBar()

        // Set initial sidebar visibility
        updateSidebarVisibility()
        
        // Set initial preview panel visibility based on view mode
        let initialViewMode = SettingsManager.shared.viewMode
        if initialViewMode == .gallery || initialViewMode == .columns {
            // Gallery and Columns have their own preview, hide right sidebar
            SettingsManager.shared.rightSidebarVisible = false
        }
        updatePreviewVisibility()
    }

    private func updateSidebarVisibility() {
        guard let constraint = sidebarWidthConstraint else { return }
        constraint.constant = isSidebarVisible ? 150 : 0
    }
    
    private func updatePreviewVisibility() {
        guard let constraint = previewWidthConstraint else { return }
        
        // Check if current view mode should show preview
        let currentMode = SettingsManager.shared.viewMode
        let shouldShowPreview = isRightSidebarVisible && currentMode != .gallery && currentMode != .columns
        
        if shouldShowPreview {
            constraint.constant = 300
            previewPanelView?.isHidden = false
            contentSplitView?.dividerStyle = .thin
            // Ensure preview panel is in split view
            ensurePreviewPanelInSplitView()
        } else {
            constraint.constant = 0
            previewPanelView?.isHidden = true
            // Remove from split view arrangement
            if let previewPanel = previewPanelView, let splitView = contentSplitView {
                if splitView.arrangedSubviews.contains(previewPanel) {
                    previewPanel.removeFromSuperview()
                }
            }
        }
    }
    
    private func ensurePreviewPanelInSplitView() {
        guard let splitView = contentSplitView,
              let previewPanel = previewPanelView,
              !splitView.arrangedSubviews.contains(previewPanel) else { return }
        splitView.addArrangedSubview(previewPanel)
    }

    // MARK: - Window Management

    func showWindow() {
        // Reset window position to screen center
        if let window = window {
            let screen = NSScreen.main ?? NSScreen.screens[0]
            let screenRect = screen.visibleFrame
            let windowSize = window.frame.size

            // Calculate center position
            let x = screenRect.origin.x + (screenRect.width - windowSize.width) / 2
            let y = screenRect.origin.y + (screenRect.height - windowSize.height) / 2

            window.setFrameOrigin(NSPoint(x: x, y: y))
        }
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Toolbar Setup

    private func setupToolbar(for window: NSWindow) {
        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false

        window.toolbar = toolbar
        window.toolbarStyle = .unified
        self.toolbar = toolbar
        
        // Force reload default items
        toolbar.items.forEach { _ in toolbar.removeItem(at: 0) }
        for identifier in toolbarDefaultItemIdentifiers(toolbar) {
            if identifier == .flexibleSpace || identifier == .space {
                toolbar.insertItem(withItemIdentifier: identifier, at: toolbar.items.count)
            } else if let item = self.toolbar(toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: true) {
                toolbar.insertItem(withItemIdentifier: item.itemIdentifier, at: toolbar.items.count)
            }
        }
    }

    private func createSidebarToggleToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("sidebarToggle"))
        item.label = "Sidebar"
        item.paletteLabel = "Sidebar"
        item.toolTip = "Toggle Sidebar"
        
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Sidebar")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(toggleSidebar(_:))
        
        item.view = button
        return item
    }

    private func createNavigationToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("navigation"))
        item.label = "Navigation"
        item.paletteLabel = "Navigation"
        
        let segmentedControl = NSSegmentedControl()
        segmentedControl.segmentCount = 3
        segmentedControl.trackingMode = .selectOne
        segmentedControl.segmentStyle = .rounded
        
        let backImage = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(backImage, forSegment: 0)
        segmentedControl.setToolTip("Back", forSegment: 0)
        segmentedControl.setWidth(34, forSegment: 0)
        
        let upImage = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Up")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(upImage, forSegment: 1)
        segmentedControl.setToolTip("Enclosing Folder", forSegment: 1)
        segmentedControl.setWidth(34, forSegment: 1)
        
        let forwardImage = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Forward")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(forwardImage, forSegment: 2)
        segmentedControl.setToolTip("Forward", forSegment: 2)
        segmentedControl.setWidth(34, forSegment: 2)
        
        segmentedControl.target = self
        segmentedControl.action = #selector(handleNavigationSegment(_:))
        segmentedControl.selectedSegment = -1  // No initial selection
        segmentedControl.frame = NSRect(x: 0, y: 0, width: 110, height: 28)
        
        item.view = segmentedControl
        return item
    }
    
    private func createViewModeToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("viewMode"))
        item.label = "View"
        item.paletteLabel = "View Mode"
        
        let segmentedControl = NSSegmentedControl()
        segmentedControl.segmentCount = 4
        segmentedControl.trackingMode = .selectOne
        segmentedControl.segmentStyle = .rounded
        
        for (index, mode) in ViewMode.allCases.enumerated() {
            let image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.displayName)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            segmentedControl.setImage(image, forSegment: index)
            segmentedControl.setToolTip(mode.displayName, forSegment: index)
            segmentedControl.setWidth(34, forSegment: index)
        }
        
        // Set initial selection
        updateViewModeSelection(segmentedControl)
        
        segmentedControl.target = self
        segmentedControl.action = #selector(handleViewModeSegment(_:))
        segmentedControl.frame = NSRect(x: 0, y: 0, width: 150, height: 28)
        
        viewModeSegmentedControl = segmentedControl
        item.view = segmentedControl
        return item
    }
    
    private func updateViewModeSelection(_ control: NSSegmentedControl) {
        let mode = SettingsManager.shared.viewMode
        if let index = ViewMode.allCases.firstIndex(of: mode) {
            control.selectedSegment = index
        }
    }
    
    private func createSortToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("sort"))
        item.label = "Sort"
        item.paletteLabel = "Sort"
        item.toolTip = "Sort"
        
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: "Sort")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showSortMenu(_:))
        
        item.view = button
        return item
    }
    
    @objc private func showSortMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.delegate = self
        
        // Sort By submenu
        let sortByMenu = NSMenu()
        sortByMenu.autoenablesItems = false
        
        let sortByName = NSMenuItem(title: "Name", action: #selector(sortByName(_:)), keyEquivalent: "")
        sortByName.target = self
        sortByName.tag = SortBy.name.hashValue
        sortByMenu.addItem(sortByName)
        
        let sortBySize = NSMenuItem(title: "Size", action: #selector(sortBySize(_:)), keyEquivalent: "")
        sortBySize.target = self
        sortBySize.tag = SortBy.size.hashValue
        sortByMenu.addItem(sortBySize)
        
        let sortByDate = NSMenuItem(title: "Date Modified", action: #selector(sortByDate(_:)), keyEquivalent: "")
        sortByDate.target = self
        sortByDate.tag = SortBy.dateModified.hashValue
        sortByMenu.addItem(sortByDate)
        
        let sortByKind = NSMenuItem(title: "Kind", action: #selector(sortByKind(_:)), keyEquivalent: "")
        sortByKind.target = self
        sortByKind.tag = SortBy.kind.hashValue
        sortByMenu.addItem(sortByKind)
        
        let sortByItem = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
        sortByItem.submenu = sortByMenu
        menu.addItem(sortByItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Ascending/Descending
        let ascendingItem = NSMenuItem(title: "Ascending", action: #selector(toggleSortOrder(_:)), keyEquivalent: "")
        ascendingItem.target = self
        menu.addItem(ascendingItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Show hidden files
        let showHiddenItem = NSMenuItem(title: "Show Hidden Files", action: #selector(toggleHiddenFiles(_:)), keyEquivalent: "")
        showHiddenItem.target = self
        menu.addItem(showHiddenItem)
        
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }
    
    // MARK: - Sort Actions
    
    @objc func sortByKind(_ sender: Any?) {
        tabManager.activeTab?.directoryState.sortBy = .kind
        reloadCurrentView()
    }
    
    // MARK: - Menu Delegate for Sort Menu
    
    private func updateSortMenuState(_ menu: NSMenu) {
        let directoryState = tabManager.activeTab?.directoryState
        let currentSortBy = directoryState?.sortBy ?? .name
        let isAscending = directoryState?.sortAscending ?? true
        let showHidden = directoryState?.showHiddenFiles ?? false
        
        for item in menu.items {
            if item.title == "Ascending" {
                item.state = isAscending ? .on : .off
            } else if item.title == "Show Hidden Files" {
                item.state = showHidden ? .on : .off
            } else if let submenu = item.submenu {
                for subItem in submenu.items {
                    switch subItem.title {
                    case "Name":
                        subItem.state = currentSortBy == .name ? .on : .off
                    case "Size":
                        subItem.state = currentSortBy == .size ? .on : .off
                    case "Date Modified":
                        subItem.state = currentSortBy == .dateModified ? .on : .off
                    case "Kind":
                        subItem.state = currentSortBy == .kind ? .on : .off
                    default:
                        break
                    }
                }
            }
        }
    }
    
    private func createShareToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("share"))
        item.label = "Share"
        item.paletteLabel = "Share"
        item.toolTip = "Share"
        
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showShareMenu(_:))
        
        item.view = button
        return item
    }
    
    @objc private func showShareMenu(_ sender: NSButton) {
        shareSelectedItems(sender)
    }
    
    private func createTagsToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("tags"))
        item.label = "Tags"
        item.paletteLabel = "Tags"
        item.toolTip = "Tags"
        
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "tag", accessibilityDescription: "Tags")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showTagsMenu(_:))
        
        item.view = button
        return item
    }
    
    @objc private func showTagsMenu(_ sender: NSButton) {
        let menu = NSMenu()
        
        let colors = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]
        for color in colors {
            let menuItem = NSMenuItem(title: color, action: #selector(applyTag(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = color
            menu.addItem(menuItem)
        }
        
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }
    
    private func createActionsToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("actions"))
        item.label = "Actions"
        item.paletteLabel = "Actions"
        item.toolTip = "Actions"

        // Use ellipsis.circle for circular button with 3 dots
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Actions")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showActionsMenu(_:))
        
        item.view = button
        return item
    }

    @objc private func showActionsMenu(_ sender: NSButton) {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open", action: #selector(openSelected(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(NSMenuItem.separator())

        let getInfoItem = NSMenuItem(title: "Get Info", action: #selector(getInfoSelected(_:)), keyEquivalent: "i")
        getInfoItem.target = self
        menu.addItem(getInfoItem)

        let renameItem = NSMenuItem(title: "Rename…", action: #selector(renameSelected(_:)), keyEquivalent: "")
        renameItem.target = self
        menu.addItem(renameItem)

        let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(duplicateSelected(_:)), keyEquivalent: "")
        duplicateItem.target = self
        menu.addItem(duplicateItem)

        menu.addItem(NSMenuItem.separator())

        let newItem = NSMenuItem(title: "New Folder", action: #selector(createNewFolder(_:)), keyEquivalent: "")
        newItem.target = self
        menu.addItem(newItem)

        menu.addItem(NSMenuItem.separator())

        let trashItem = NSMenuItem(title: "Move to Trash", action: #selector(trashSelected(_:)), keyEquivalent: "")
        trashItem.target = self
        menu.addItem(trashItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    private func createSearchToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("search"))
        item.label = "Search"
        item.paletteLabel = "Search"
        item.toolTip = "Search"

        let searchField = NSSearchField()
        searchField.placeholderString = "Search"
        searchField.target = self
        searchField.action = #selector(performSearch(_:))
        searchField.bezelStyle = .roundedBezel
        searchField.isBezeled = true
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 150).isActive = true

        self.searchField = searchField
        item.view = searchField
        return item
    }

    // MARK: - Tab Management
    
    private func updateTabBar() {
        guard let tabBarView = tabBarView else { return }
        tabBarView.updateTabs(tabManager.tabs, activeIndex: tabManager.activeTabIndex)
        
        // Show/hide tab bar based on tab count
        tabBarView.isHidden = tabManager.tabs.count <= 1
    }
    
    private func updateActiveTab() {
        guard let dualPane = dualPaneContainer,
              let activeTab = tabManager.activeTab else {
            return
        }

        // Update tab title
        if let tabBarView = tabBarView {
            let tabViews = tabBarView.subviews.compactMap { $0 as? TabItemView }
            for (index, tabView) in tabViews.enumerated() {
                if index == tabManager.activeTabIndex {
                    tabView.updateTitle(activeTab.directoryState.currentURL.lastPathComponent)
                }
            }
        }

        // Check if we need to create a new content view controller
        // Only create new one if:
        // 1. There is no existing controller
        // 2. The DirectoryState instance changed (different tab)
        let needsNewController = leftContentViewController == nil 
            || leftContentViewController?.directoryState !== activeTab.directoryState
        
        if needsNewController {
            // Create new left content view controller for active tab
            let leftVC = ContentViewController(directoryState: activeTab.directoryState)
            leftContentViewController = leftVC
            dualPane.leftContentView = leftVC.view

            // Create right content view controller for dual pane mode if needed
            if isDualPaneMode {
                let rightDirectoryState = DirectoryState(initialURL: activeTab.directoryState.currentURL)
                let rightVC = ContentViewController(directoryState: rightDirectoryState)
                rightContentViewController = rightVC
                dualPane.rightContentView = rightVC.view
            }
        }

        // Update tab bar
        updateTabBar()

        // Update status bar
        updateStatusBar()
        
        // Update path bar
        updatePathBar()
        
        // Update view mode selection
        if let control = viewModeSegmentedControl {
            updateViewModeSelection(control)
        }
        
        // Update sidebar selection to match current directory
        updateSidebarSelection()
    }

    private func updateStatusBar() {
        guard let statusBar = statusBarView,
              let activeTab = tabManager.activeTab else { return }
        statusBar.itemCount = activeTab.directoryState.items.count
    }
    
    private func updatePathBar() {
        guard let pathBar = pathBarView,
              let activeTab = tabManager.activeTab else { return }
        // Set directoryState to observe URL changes
        pathBar.directoryState = activeTab.directoryState
        
        // Update window title with directory name
        window?.title = activeTab.directoryState.currentURL.lastPathComponent
    }
    
    @objc func createNewTab() {
        tabManager.createNewTab()
        updateActiveTab()
    }
    
    @objc func closeCurrentTab() {
        tabManager.closeTab(at: tabManager.activeTabIndex)
        updateActiveTab()
    }
    
    @objc func selectNextTab() {
        tabManager.nextTab()
        updateActiveTab()
    }
    
    @objc func selectPreviousTab() {
        tabManager.previousTab()
        updateActiveTab()
    }

    // MARK: - Dual Pane Mode
    
    @objc func toggleDualPaneMode() {
        isDualPaneMode.toggle()
        
        if isDualPaneMode && rightContentViewController == nil {
            // Create right pane with current directory
            if let activeTab = tabManager.activeTab {
                let rightDirectoryState = DirectoryState(initialURL: activeTab.directoryState.currentURL)
                let rightVC = ContentViewController(directoryState: rightDirectoryState)
                rightContentViewController = rightVC
                dualPaneContainer?.rightContentView = rightVC.view
            }
        }
    }
    
    // MARK: - Toolbar Actions

    @objc func goBack(_ sender: Any?) {
        tabManager.activeTab?.directoryState.goBack()
        reloadCurrentView()
    }

    @objc func goForward(_ sender: Any?) {
        tabManager.activeTab?.directoryState.goForward()
        reloadCurrentView()
    }

    @objc func goUp(_ sender: Any?) {
        tabManager.activeTab?.directoryState.goUp()
        reloadCurrentView()
    }

    @objc func refresh(_ sender: Any?) {
        tabManager.activeTab?.directoryState.reload()
        reloadCurrentView()
    }
    
    @objc private func handleNavigationSegment(_ sender: NSSegmentedControl) {
        let selectedSegment = sender.selectedSegment
        sender.selectedSegment = -1  // Clear selection immediately
        
        switch selectedSegment {
        case 0:
            goBack(sender)
        case 1:
            goUp(sender)
        case 2:
            goForward(sender)
        default:
            break
        }
    }
    
    @objc private func handleViewModeSegment(_ sender: NSSegmentedControl) {
        guard ViewMode.allCases.indices.contains(sender.selectedSegment) else { return }
        let mode = ViewMode.allCases[sender.selectedSegment]
        SettingsManager.shared.viewMode = mode
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(mode)
        statusBarView?.showIconSizeSlider = (mode == .icon || mode == .gallery)
        viewModeSegmentedControl?.selectedSegment = sender.selectedSegment
        
        // Hide right preview panel in Gallery and Columns modes (they have their own preview)
        if mode == .gallery || mode == .columns {
            isRightSidebarVisible = false
        } else if isRightSidebarVisible {
            // Re-add preview panel to split view if needed
            ensurePreviewPanelInSplitView()
        }
    }

    @objc func goToFolder(_ sender: Any?) {
        // Activate breadcrumb editing via Cmd+L
        pathBarView?.enterEditMode()
    }

    @objc func toggleSidebar(_ sender: Any?) {
        isSidebarVisible.toggle()
    }

    @objc func toggleRightSidebar(_ sender: Any?) {
        isRightSidebarVisible.toggle()
    }

    @objc func showSearch(_ sender: Any?) {
        // Activate search in current content view
        if let contentVC = leftContentViewController {
            contentVC.activateSearch()
        }
    }
    
    @objc func performSearch(_ sender: NSSearchField) {
        let query = sender.stringValue
        guard let activeTab = tabManager.activeTab else { return }
        
        // Update search query in directory state
        activeTab.directoryState.searchQuery = query
        
        // Reload the view to show filtered results
        reloadCurrentView()
    }
    
    @objc func clearSearch() {
        searchField?.stringValue = ""
        tabManager.activeTab?.directoryState.searchQuery = ""
        reloadCurrentView()
    }
    
    // MARK: - Sort Actions
    
    @objc func sortByName(_ sender: Any?) {
        tabManager.activeTab?.directoryState.sortBy = .name
        reloadCurrentView()
    }
    
    @objc func sortBySize(_ sender: Any?) {
        tabManager.activeTab?.directoryState.sortBy = .size
        reloadCurrentView()
    }
    
    @objc func sortByDate(_ sender: Any?) {
        tabManager.activeTab?.directoryState.sortBy = .dateModified
        reloadCurrentView()
    }
    
    @objc func toggleSortOrder(_ sender: Any?) {
        tabManager.activeTab?.directoryState.sortAscending.toggle()
        reloadCurrentView()
    }

    // MARK: - Clipboard Actions

    @objc func copySelectedItems(_ sender: Any?) {
        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController,
              let selectedItems = contentVC.fileListViewController?.selectedItems else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let urls = selectedItems.map { $0.url }
        pasteboard.writeObjects(urls as [NSURL])
    }

    @objc func cutSelectedItems(_ sender: Any?) {
        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController,
              let selectedItems = contentVC.fileListViewController?.selectedItems else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let urls = selectedItems.map { $0.url }
        pasteboard.writeObjects(urls as [NSURL])

        // Mark as cut operation using custom type
        let cutType = NSPasteboard.PasteboardType("com.qoder.pathpane.cut")
        pasteboard.setData(Data(), forType: cutType)
    }

    @objc func pasteItems(_ sender: Any?) {
        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else { return }

        let pasteboard = NSPasteboard.general
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else { return }

        let destinationURL = contentVC.directoryState.currentURL
        let cutType = NSPasteboard.PasteboardType("com.qoder.pathpane.cut")
        let isCut = pasteboard.data(forType: cutType) != nil

        for sourceURL in urls {
            let destURL = destinationURL.appendingPathComponent(sourceURL.lastPathComponent)

            do {
                if isCut {
                    try FileManager.default.moveItem(at: sourceURL, to: destURL)
                } else {
                    try FileManager.default.copyItem(at: sourceURL, to: destURL)
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Error"
                alert.informativeText = "Failed to \(isCut ? "move" : "copy") \(sourceURL.lastPathComponent): \(error.localizedDescription)"
                alert.alertStyle = .warning
                alert.addButton(withTitle: "OK")
                if let window = window {
                    alert.beginSheetModal(for: window)
                }
            }
        }

        // Clear pasteboard after cut operation
        if isCut {
            pasteboard.clearContents()
        }

        contentVC.directoryState.reload()
    }

    private func navigateToURL(_ url: URL) {
        tabManager.activeTab?.directoryState.load(url: url) { [weak self] result in
            DispatchQueue.main.async {
                self?.updateActiveTab()
                // Also explicitly update path bar
                self?.updatePathBar()
            }
        }
    }

    private func updateSidebarSelection() {
        guard let sidebar = sidebarView else { return }
        if let activeTab = tabManager.activeTab {
            sidebar.selectItem(for: activeTab.directoryState.currentURL)
        }
    }
    
    // MARK: - View Mode Actions

    @objc func switchToListView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .list
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.list)
        statusBarView?.showIconSizeSlider = false
        viewModeSegmentedControl?.selectedSegment = 0
    }

    @objc func switchToIconView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .icon
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.icon)
        statusBarView?.showIconSizeSlider = true
        viewModeSegmentedControl?.selectedSegment = 1
    }

    @objc func switchToColumnView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .columns
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.columns)
        statusBarView?.showIconSizeSlider = false
        if let index = ViewMode.allCases.firstIndex(of: .columns) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }

    @objc func switchToGalleryView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .gallery
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.gallery)
        statusBarView?.showIconSizeSlider = true
        if let index = ViewMode.allCases.firstIndex(of: .gallery) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }
    
    private func setIconSize(_ size: Double) {
        // Update icon size in current view
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.setIconSize(size)
    }

    // MARK: - Hidden Files

    @objc func toggleHiddenFiles(_ sender: Any?) {
        tabManager.activeTab?.directoryState.showHiddenFiles.toggle()
        reloadCurrentView()
    }
    
    // MARK: - Additional Actions
    
    @objc func openSelected(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.openSelected()
    }
    
    // MARK: - Go Menu Actions
    
    @objc func goToDesktop() {
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        navigateToURL(desktopURL)
    }
    
    @objc func goToHome() {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        navigateToURL(homeURL)
    }
    
    @objc func goToDocuments() {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        navigateToURL(documentsURL)
    }
    
    @objc func goToDownloads() {
        let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        navigateToURL(downloadsURL)
    }
    
    @objc func goToApplications() {
        let applicationsURL = URL(fileURLWithPath: "/Applications")
        navigateToURL(applicationsURL)
    }
    
    @objc func goToRecentFolder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        navigateToURL(url)
    }
    
    @objc func renameSelected(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.renameSelected()
    }
    
    @objc func duplicateSelected(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.duplicateSelected()
    }
    
    @objc func getInfoSelected(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.showInfo()
    }
    
    @objc func createNewFolder(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.createNewFolder()
    }
    
    @objc func trashSelected(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.trashSelected()
    }
    
    @objc func shareSelectedItems(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        let items = contentVC?.getSelectedItems() ?? []
        if !items.isEmpty {
            let urls = items.map { $0.url }
            let sharingServicePicker = NSSharingServicePicker(items: urls)
            if let button = sender as? NSButton {
                sharingServicePicker.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
        }
    }
    
    @objc func applyTag(_ sender: NSMenuItem) {
        guard let tag = sender.representedObject as? String else { return }
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.applyTag(tag)
    }

    // MARK: - Notification Observers

    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleToggleSidebar),
            name: .toggleSidebar,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleURLDidChange),
            name: .directoryStateURLDidChange,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSelectionDidChange),
            name: .selectionDidChange,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleColumnViewSelectionChanged),
            name: .columnViewSelectionChanged,
            object: nil
        )
    }

    @objc private func handleToggleSidebar() {
        toggleSidebar(nil)
    }
    
    @objc private func handleURLDidChange(_ notification: Notification) {
        // Update window title when directory URL changes
        guard let activeTab = tabManager.activeTab,
              let directoryState = notification.object as? DirectoryState,
              directoryState === activeTab.directoryState else { return }
        window?.title = directoryState.currentURL.lastPathComponent
        updateSidebarSelection()
    }
    
    @objc private func handleItemsDidChange(_ notification: Notification) {
        // Only update if the change is from the active tab's directory state
        guard let activeTab = tabManager.activeTab,
              let directoryState = notification.object as? DirectoryState,
              directoryState === activeTab.directoryState else { return }
        updateStatusBar()
    }
    
    @objc private func handleSelectionDidChange(_ notification: Notification) {
        guard let statusBar = statusBarView,
              let count = notification.userInfo?["count"] as? Int else { return }
        statusBar.selectedCount = count
        
        // Update preview panel with selected item
        updatePreviewPanel()
    }
    
    private func updatePreviewPanel() {
        guard let previewPanel = previewPanelView else { return }
        
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        let selectedItems = contentVC?.getSelectedItems() ?? []
        
        if selectedItems.count == 1 {
            // Auto-show preview panel when a file is selected
            if !selectedItems[0].isDirectory && !isRightSidebarVisible {
                isRightSidebarVisible = true
            }
            previewPanel.update(with: selectedItems[0])
        } else {
            previewPanel.update(with: nil)
        }
    }
    
    @objc private func handleColumnViewSelectionChanged(_ notification: Notification) {
        // Handle directory name directly (from navigation)
        if let directoryName = notification.userInfo?["directoryName"] as? String {
            window?.title = directoryName
            return
        }
        
        // Handle item selection
        guard let item = notification.userInfo?["item"] as? FileItem else { return }
        if item.isDirectory {
            window?.title = item.name
        } else {
            // For files, show parent directory name
            window?.title = item.url.deletingLastPathComponent().lastPathComponent
        }
        
        // Update preview panel
        updatePreviewPanel()
    }

    private func showRecents() {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.directoryState.loadRecents()
    }

    private func showTag(_ tag: String) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.directoryState.loadTag(tag)
    }

    // MARK: - Keyboard Handlers

    private func setupKeyHandlers() {
        // Remove existing monitor if any
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.window?.isKeyWindow == true else { return event }
            
            // Check if first responder is a text field (editing)
            if self.window?.firstResponder is NSTextView {
                return event
            }
            
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            
            // Cmd+W - Close tab/window
            if modifiers == .command && event.keyCode == 13 {
                if self.tabManager.tabs.count > 1 {
                    self.closeCurrentTab()
                } else {
                    self.window?.close()
                }
                return nil
            }
            
            // Cmd+T - New tab
            if modifiers == .command && event.keyCode == 17 {
                self.createNewTab()
                return nil
            }
            
            // Cmd+N - New window
            if modifiers == .command && event.keyCode == 45 {
                AppDelegate.shared.createWindow()
                return nil
            }
            
            // Cmd+Shift+N - New folder
            if modifiers == [.command, .shift] && event.keyCode == 45 {
                self.createNewFolder(nil)
                return nil
            }
            
            // Cmd+Shift+. - Toggle hidden files
            if modifiers == [.command, .shift] && event.keyCode == 47 {
                self.toggleHiddenFiles(nil)
                return nil
            }
            
            // Cmd+R - Refresh
            if modifiers == .command && event.keyCode == 15 {
                self.refresh(nil)
                return nil
            }
            
            // Cmd+L - Go to folder / activate path bar
            if modifiers == .command && event.keyCode == 37 {
                self.goToFolder(nil)
                return nil
            }
            
            // Cmd+Option+O - Open file picker
            if modifiers == [.command, .option] && event.keyCode == 31 {
                self.showOpenPanel()
                return nil
            }
            
            // Cmd+Up - Go to parent directory
            if modifiers == .command && event.keyCode == 126 {
                self.goUp(nil)
                return nil
            }
            
            // Cmd+Down - Open selected folder
            if modifiers == .command && event.keyCode == 125 {
                self.openSelectedFolder()
                return nil
            }
            
            // Cmd+I - Get Info
            if modifiers == .command && event.keyCode == 34 {
                self.getInfoSelected(nil)
                return nil
            }
            
            // Cmd+D - Duplicate
            if modifiers == .command && event.keyCode == 2 {
                self.duplicateSelected(nil)
                return nil
            }
            
            // Delete key - Move to trash
            if modifiers.isEmpty && event.keyCode == 51 {
                self.trashSelected(nil)
                return nil
            }
            
            // Cmd+Delete - Move to trash
            if modifiers == .command && event.keyCode == 51 {
                self.trashSelected(nil)
                return nil
            }
            
            // Escape - Cancel selection / clear search / close Quick Look
            if modifiers.isEmpty && event.keyCode == 53 {
                // Clear search
                if let searchField = self.searchField, !searchField.stringValue.isEmpty {
                    searchField.stringValue = ""
                    self.performSearch(searchField)
                    return nil
                }
                
                // Close Quick Look
                if QLPreviewPanel.shared().isVisible {
                    QLPreviewPanel.shared().close()
                    return nil
                }
                
                // Deselect all
                self.clearSelection()
                return nil
            }
            
            // Space - Quick Look
            if modifiers.isEmpty && event.keyCode == 49 {
                self.toggleQuickLook()
                return nil
            }
            
            // Cmd+F - Focus search
            if modifiers == .command && event.keyCode == 3 {
                self.searchField?.window?.makeFirstResponder(self.searchField)
                return nil
            }
            
            // Cmd+[ - Back
            if modifiers == .command && event.keyCode == 33 {
                self.goBack(nil)
                return nil
            }
            
            // Cmd+] - Forward
            if modifiers == .command && event.keyCode == 30 {
                self.goForward(nil)
                return nil
            }
            
            return event
        }
    }
    
    private func clearSelection() {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.clearSelection()
    }
    
    private func openSelectedFolder() {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        if let items = contentVC?.fileListViewController?.selectedItems, let first = items.first, first.isDirectory {
            navigateToURL(first.url)
        }
    }
    
    @objc func showOpenPanel() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.message = "Choose a folder to open"
        
        if openPanel.runModal() == .OK, let url = openPanel.url {
            navigateToURL(url)
        }
    }
    
    // MARK: - Quick Look
    
    private func toggleQuickLook() {
        if QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().close()
        } else {
            QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
        }
    }

    private func activateBreadcrumbEditing() {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.activateBreadcrumbEditing()
    }

    // MARK: - Network Connections

    private var connectServerWindowController: ConnectServerWindowController?

    @objc func showConnectServerDialog() {
        let dialog = ConnectServerWindowController()
        dialog.onConnect = { [weak self] config in
            self?.connectToServer(config: config)
        }
        dialog.showWindow(nil)
        connectServerWindowController = dialog
    }

    private func connectToServer(config: FileSystemConnectionConfig) {
        Task {
            do {
                // Show loading indicator
                await MainActor.run {
                    // Could show a progress sheet here
                }

                // Connect to server
                let connection = try await NetworkManager.shared.createConnection(config: config)

                // Create new tab with the connected server and its provider
                await MainActor.run {
                    tabManager.createNewTab(url: connection.rootURL, provider: connection.provider)
                    updateActiveTab()
                }
            } catch {
                await MainActor.run {
                    ErrorHandler.shared.showError(
                        title: "Connection Failed",
                        message: "Could not connect to \(config.host): \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    private func reloadCurrentView() {
        if activePane == .left {
            leftContentViewController?.reloadCurrentView()
            leftContentViewController?.updatePathBar()
        } else {
            rightContentViewController?.reloadCurrentView()
            rightContentViewController?.updatePathBar()
        }
        updateStatusBar()
        updatePathBar()
    }
}

// MARK: - TabBarViewDelegate

extension MainWindowController: TabBarViewDelegate {
    
    func tabBarViewDidRequestNewTab() {
        createNewTab()
    }
    
    func tabBarView(_ view: TabBarView, didSelectTabAt index: Int) {
        tabManager.switchToTab(at: index)
        updateActiveTab()
    }
    
    func tabBarView(_ view: TabBarView, didRequestCloseTabAt index: Int) {
        if tabManager.tabs.count <= 1 {
            // Close window if only one tab
            window?.close()
        } else {
            tabManager.closeTab(at: index)
            updateActiveTab()
        }
    }
}

// MARK: - NSWindowDelegate

extension MainWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Save window size
        if let window = window {
            SettingsManager.shared.windowSize = window.frame.size
        }

        // Save dual pane mode
        SettingsManager.shared.dualPaneMode = isDualPaneMode

        // Do NOT save last visited directory - always start with default
    }
}

// MARK: - NSToolbarDelegate

extension MainWindowController: NSToolbarDelegate {
    
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier.rawValue {
        case "sidebarToggle":
            return createSidebarToggleToolbarItem()
        case "navigation":
            return createNavigationToolbarItem()
        case "viewMode":
            return createViewModeToolbarItem()
        case "sort":
            return createSortToolbarItem()
        case "share":
            return createShareToolbarItem()
        case "tags":
            return createTagsToolbarItem()
        case "actions":
            return createActionsToolbarItem()
        case "search":
            return createSearchToolbarItem()
        default:
            return nil
        }
    }
    
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            NSToolbarItem.Identifier("sidebarToggle"),
            .flexibleSpace,
            NSToolbarItem.Identifier("navigation"),
            .space,
            NSToolbarItem.Identifier("viewMode"),
            .space,
            NSToolbarItem.Identifier("sort"),
            .space,
            NSToolbarItem.Identifier("share"),
            .space,
            NSToolbarItem.Identifier("tags"),
            .space,
            NSToolbarItem.Identifier("actions"),
            .space,
            NSToolbarItem.Identifier("search")
        ]
    }
    
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
}

// MARK: - NSMenuDelegate

extension MainWindowController: NSMenuDelegate {
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        updateSortMenuState(menu)
    }
}

// MARK: - Quick Look Support

extension MainWindowController {
    
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }
    
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        Task { @MainActor in
            panel.dataSource = self
            panel.delegate = self
        }
    }
    
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        Task { @MainActor in
            panel.dataSource = nil
            panel.delegate = nil
        }
    }
}

// MARK: - QLPreviewPanelDataSource

extension MainWindowController: QLPreviewPanelDataSource {
    
    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                return 0
            }
            let selectedItems = contentVC.getSelectedItems()
            return selectedItems.count
        }
    }
    
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                return nil
            }
            let selectedItems = contentVC.getSelectedItems()
            guard index < selectedItems.count else { return nil }
            return selectedItems[index].url as NSURL
        }
    }
}

// MARK: - QLPreviewPanelDelegate

extension MainWindowController: QLPreviewPanelDelegate {
    
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        // Extract event values before entering MainActor context
        let isKeyDown = event.type == .keyDown
        let keyCode = event.keyCode
        
        return MainActor.assumeIsolated {
            guard isKeyDown else { return false }
            
            if keyCode == 49 || keyCode == 53 { // Space or Escape
                panel.close()
                return true
            }
            if keyCode == 123 || keyCode == 124 { // Left or Right arrow
                let currentIndex = panel.currentPreviewItemIndex
                guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                    return false
                }
                let count = contentVC.getSelectedItems().count
                let newIndex = keyCode == 123 ? max(0, currentIndex - 1) : min(count - 1, currentIndex + 1)
                if newIndex != currentIndex {
                    panel.currentPreviewItemIndex = newIndex
                }
                return true
            }
            return false
        }
    }
}