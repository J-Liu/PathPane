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
    private var tabBarHeightConstraint: NSLayoutConstraint?
    private var dualPaneContainer: DualPaneContainerView?
    private var sidebarView: SidebarView?
    private var sidebarSplitView: NSSplitView?
    private var sidebarWidthConstraint: NSLayoutConstraint?

    // Toolbar views
    private var viewModeSegmentedControl: NSSegmentedControl?
    private var searchField: NSSearchField?
    private var shareButton: NSButton?
    private var tagsButton: NSButton?
    private var actionsButton: NSButton?
    private var dualPaneButton: NSButton?
    
    // Search
    private let fileSearcher = FileSearcher()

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
    
    // Connection menu handler
    private let serverMenuHandler = ServerMenuHandler()

    // Dual pane support
    var isDualPaneMode: Bool = false {
        didSet {
            dualPaneContainer?.isDualPaneMode = isDualPaneMode
            updateDualPaneButtonState()
        }
    }
    /// Whether we're in single-pane remote mode (left pane hidden, right pane shows remote)
    private var isSinglePaneRemoteMode: Bool = false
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

        // Disable system tab bar (we use our own custom tab implementation)
        window.tabbingMode = .disallowed

        // Configure unified toolbar
        window.toolbarStyle = .unified

        // Keep window in memory after closing to allow reopening via dock
        window.isReleasedWhenClosed = false

        super.init(window: window)

        // Set window delegate
        window.delegate = self

        // Setup connection menu handler
        serverMenuHandler.onConnect = { [weak self] profile in
            self?.connectToServer(profile)
        }
        serverMenuHandler.onOpenConnectionDialog = { [weak self] in
            self?.showConnectionDialog()
        }

        // Setup toolbar
        setupToolbar(for: window)

        // Setup keyboard handlers
        setupKeyHandlers()

        // Setup notification observers
        setupNotificationObservers()

        // Setup split view with sidebar (creates dualPaneContainer)
        setupSplitView(for: window)

        // Restore dual pane mode AFTER dualPaneContainer is created
        isDualPaneMode = SettingsManager.shared.dualPaneMode
        dualPaneContainer?.isDualPaneMode = isDualPaneMode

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
        sidebar.onTagSelect = { [weak self] tag in
            self?.showTag(tag)
        }
        sidebar.onRemoteConnect = { [weak self] config in
            self?.connectToRemoteFromSidebar(config: config)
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

        // Create tab bar (only show when multiple tabs)
        let tabBar = TabBarView()
        tabBar.delegate = self
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.isHidden = true // Hidden by default, show when multiple tabs

        // Create dual pane container
        let dualPane = DualPaneContainerView()
        dualPane.translatesAutoresizingMaskIntoConstraints = false

        contentContainer.addSubview(tabBar)
        contentContainer.addSubview(dualPane)

        // Tab bar height constraint - set to 0 when hidden
        let tabBarHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        tabBarHeight.isActive = true
        self.tabBarHeightConstraint = tabBarHeight

        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),

            dualPane.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            dualPane.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            dualPane.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            dualPane.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
        ])

        self.tabBarView = tabBar
        self.dualPaneContainer = dualPane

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
    }

    private func updateSidebarVisibility() {
        guard let constraint = sidebarWidthConstraint else { return }
        constraint.constant = isSidebarVisible ? 150 : 0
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

    // MARK: - Connection Actions
    
    private func connectToServer(_ profile: ServerProfile?) {
        guard let profile = profile else { return }
        connectToServerProfile(profile)
    }
    
    private func showConnectionDialog() {
        let dialog = ConnectionDialogController(mode: .connect)
        dialog.onConnect = { [weak self] profile, password in
            self?.handleConnection(profile: profile, password: password)
        }
        window?.beginSheet(dialog.window!, completionHandler: nil)
    }
    
    private func handleConnection(profile: ServerProfile, password: String?) {
        // Save profile to ServerProfileManager
        ServerProfileManager.shared.addProfile(profile)
        
        // Save as last connected profile for reconnection
        lastConnectedProfile = profile
        
        // Use last remote path if this is a reconnection
        var connectionPath = profile.defaultPath
        if let lastPath = lastRemotePath {
            // Always use last path on reconnection, ignore profile default
            connectionPath = lastPath
        }
        
        // Set default path based on server type
        if connectionPath == nil || connectionPath!.isEmpty {
            let serverType = FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp
            switch serverType {
            case .sftp:
                connectionPath = "~"
            case .smb, .ftp, .local:
                connectionPath = nil
            }
        }
        
        // Create connection config and connect
        let config = FileSystemConnectionConfig(
            serverType: FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp,
            host: profile.host,
            port: profile.port,
            username: profile.username,
            password: password,
            path: connectionPath
        )
        
        // Clear last remote path after using it
        lastRemotePath = nil
        lastRemotePathServerType = nil
        lastSMBShareName = nil
        
        connectToRemotePane(config: config)
    }
    
    private func connectToRemotePane(config: FileSystemConnectionConfig, initialPath: String? = nil) {
        Task {
            do {
                // Get provider from ConnectionManager (registers the connection)
                let provider = try ConnectionManager.shared.getProvider(for: config)
                
                // Connect to server
                try await ConnectionManager.shared.connect(provider)
                
                await MainActor.run {
                    // Determine the initial URL for the remote pane
                    let initialURL: URL
                    if let path = initialPath, !path.isEmpty {
                        initialURL = URL(fileURLWithPath: path)
                    } else {
                        initialURL = provider.rootURL
                    }
                    
                    // Create remote pane with the correct initial URL
                    let remotePane = RemotePaneContainerView(provider: provider, initialURL: initialURL)
                    
                    // Store config in remote pane for connection sharing
                    remotePane.connectionConfig = config
                    remotePane.isRemote = true
                    
                    // Check if currently in single-pane remote mode
                    if isSinglePaneRemoteMode {
                        // Exit single-pane remote mode first, keep existing remote in ConnectionManager
                        isSinglePaneRemoteMode = false
                        dualPaneContainer?.isLeftPaneHidden = false
                        // The old remote pane is replaced, but connection stays in ConnectionManager
                    }
                    
                    // Enter dual-pane mode (left local + right new remote)
                    isDualPaneMode = true
                    isSinglePaneRemoteMode = false
                    dualPaneContainer?.isDualPaneMode = true
                    
                    // Ensure left pane exists and is local
                    if dualPaneContainer?.leftPaneContainer == nil {
                        let leftPane = PaneContainerView(initialURL: FileManager.default.homeDirectoryForCurrentUser)
                        leftPane.isRemote = false
                        dualPaneContainer?.setLeftPane(leftPane)
                    }
                    dualPaneContainer?.leftPaneContainer?.isRemote = false
                    dualPaneContainer?.isLeftPaneHidden = false
                    
                    // Set right pane
                    dualPaneContainer?.setRightPane(remotePane)
                    
                    // Update right content view controller reference
                    rightContentViewController = remotePane.contentViewController
                    
                    // Focus on right pane with highlight
                    activePane = .right
                    dualPaneContainer?.leftPaneContainer?.isActive = false
                    dualPaneContainer?.rightPaneContainer?.isActive = true
                    updateDualPaneButtonState()
                    updateTabBar()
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

    private func createConnectToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("connect"))
        item.label = L("toolbar.connect")
        item.paletteLabel = L("toolbar.connect")
        item.toolTip = L("toolbar.connect")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "network", accessibilityDescription: L("toolbar.connect"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showConnectMenu(_:))
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        item.view = button
        return item
    }
    
    @objc private func showConnectMenu(_ sender: NSButton) {
        let menu = serverMenuHandler.createMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    private func createSidebarToggleToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("sidebarToggle"))
        item.label = L("toolbar.sidebar")
        item.paletteLabel = L("toolbar.sidebar")
        item.toolTip = L("toolbar.toggleSidebar")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: L("toolbar.sidebar"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(toggleSidebar(_:))
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        item.view = button
        return item
    }

    private func createNavigationToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("navigation"))
        item.label = L("toolbar.navigation")
        item.paletteLabel = L("toolbar.navigation")

        let segmentedControl = NSSegmentedControl()
        segmentedControl.segmentCount = 3
        segmentedControl.trackingMode = .selectOne
        segmentedControl.segmentStyle = .rounded

        let backImage = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L("menu.back"))?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(backImage, forSegment: 0)
        segmentedControl.setToolTip(L("menu.back"), forSegment: 0)
        segmentedControl.setWidth(34, forSegment: 0)

        let upImage = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("menu.enclosingFolder"))?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(upImage, forSegment: 1)
        segmentedControl.setToolTip(L("menu.enclosingFolder"), forSegment: 1)
        segmentedControl.setWidth(34, forSegment: 1)

        let forwardImage = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: L("menu.forward"))?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        segmentedControl.setImage(forwardImage, forSegment: 2)
        segmentedControl.setToolTip(L("menu.forward"), forSegment: 2)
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
        item.label = L("menu.view")
        item.paletteLabel = L("toolbar.viewMode")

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

    private func createDualPaneToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("dualPane"))
        item.label = L("menu.dualPane")
        item.paletteLabel = L("menu.dualPane")
        item.toolTip = L("menu.dualPane")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: L("menu.dualPane"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(toggleDualPaneMode)
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        
        if isDualPaneMode {
            button.contentTintColor = .controlAccentColor
        }

        self.dualPaneButton = button
        item.view = button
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
        item.label = L("toolbar.sort")
        item.paletteLabel = L("toolbar.sort")
        item.toolTip = L("toolbar.sort")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: L("toolbar.sort"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showSortMenu(_:))
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        item.view = button
        return item
    }

    @objc private func showSortMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.delegate = self

        // Sort By submenu
        let sortByMenu = NSMenu()
        sortByMenu.autoenablesItems = false

        let sortByRelevance = NSMenuItem(title: L("menu.sortByRelevance"), action: #selector(sortByRelevance(_:)), keyEquivalent: "")
        sortByRelevance.target = self
        sortByRelevance.representedObject = "relevance"
        sortByMenu.addItem(sortByRelevance)

        let sortByName = NSMenuItem(title: L("menu.sortByName"), action: #selector(sortByName(_:)), keyEquivalent: "")
        sortByName.target = self
        sortByName.representedObject = "name"
        sortByMenu.addItem(sortByName)

        let sortBySize = NSMenuItem(title: L("menu.sortBySize"), action: #selector(sortBySize(_:)), keyEquivalent: "")
        sortBySize.target = self
        sortBySize.representedObject = "size"
        sortByMenu.addItem(sortBySize)

        let sortByDateModified = NSMenuItem(title: L("menu.sortByDate"), action: #selector(sortByDate(_:)), keyEquivalent: "")
        sortByDateModified.target = self
        sortByDateModified.representedObject = "dateModified"
        sortByMenu.addItem(sortByDateModified)

        let sortByDateCreated = NSMenuItem(title: L("menu.sortByDateCreated"), action: #selector(sortByDateCreated(_:)), keyEquivalent: "")
        sortByDateCreated.target = self
        sortByDateCreated.representedObject = "dateCreated"
        sortByMenu.addItem(sortByDateCreated)

        let sortByKind = NSMenuItem(title: L("menu.sortByKind"), action: #selector(sortByKind(_:)), keyEquivalent: "")
        sortByKind.target = self
        sortByKind.representedObject = "kind"
        sortByMenu.addItem(sortByKind)

        let sortByItem = NSMenuItem(title: L("menu.sortBy"), action: nil, keyEquivalent: "")
        sortByItem.submenu = sortByMenu
        menu.addItem(sortByItem)

        menu.addItem(NSMenuItem.separator())

        // Ascending/Descending
        let ascendingItem = NSMenuItem(title: L("menu.ascending"), action: #selector(setSortAscending(_:)), keyEquivalent: "")
        ascendingItem.target = self
        ascendingItem.representedObject = "ascending"
        menu.addItem(ascendingItem)

        let descendingItem = NSMenuItem(title: L("menu.descending"), action: #selector(setSortDescending(_:)), keyEquivalent: "")
        descendingItem.target = self
        descendingItem.representedObject = "descending"
        menu.addItem(descendingItem)

        menu.addItem(NSMenuItem.separator())

        // Show hidden files
        let showHiddenItem = NSMenuItem(title: L("menu.showHiddenFiles"), action: #selector(toggleHiddenFiles(_:)), keyEquivalent: "")
        showHiddenItem.target = self
        showHiddenItem.representedObject = "hidden"
        menu.addItem(showHiddenItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    // MARK: - Sort Actions

    @objc func sortByRelevance(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .relevance
        reloadCurrentView()
    }

    @objc func sortByKind(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .kind
        reloadCurrentView()
    }

    @objc func sortByDateCreated(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .dateCreated
        reloadCurrentView()
    }

    @objc func setSortAscending(_ sender: Any?) {
        getActiveDirectoryState()?.sortAscending = true
        reloadCurrentView()
    }

    @objc func setSortDescending(_ sender: Any?) {
        getActiveDirectoryState()?.sortAscending = false
        reloadCurrentView()
    }

    // MARK: - Menu Delegate for Sort Menu

    private func updateSortMenuState(_ menu: NSMenu) {
        let directoryState = getActiveDirectoryState()
        let currentSortBy = directoryState?.sortBy ?? .relevance
        let isAscending = directoryState?.sortAscending ?? true
        let showHidden = directoryState?.showHiddenFiles ?? false

        for item in menu.items {
            // Use representedObject for language-independent identification
            if let representedObject = item.representedObject as? String {
                switch representedObject {
                case "ascending":
                    item.state = isAscending ? .on : .off
                case "descending":
                    item.state = !isAscending ? .on : .off
                case "hidden":
                    item.state = showHidden ? .on : .off
                default:
                    break
                }
            }
            
            // Check submenu items for sort by options
            if let submenu = item.submenu {
                for subItem in submenu.items {
                    if let representedObject = subItem.representedObject as? String {
                        switch representedObject {
                        case "relevance":
                            subItem.state = currentSortBy == .relevance ? .on : .off
                        case "name":
                            subItem.state = currentSortBy == .name ? .on : .off
                        case "size":
                            subItem.state = currentSortBy == .size ? .on : .off
                        case "dateModified":
                            subItem.state = currentSortBy == .dateModified ? .on : .off
                        case "dateCreated":
                            subItem.state = currentSortBy == .dateCreated ? .on : .off
                        case "kind":
                            subItem.state = currentSortBy == .kind ? .on : .off
                        default:
                            break
                        }
                    }
                }
            }
        }
    }

    private func createShareToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("share"))
        item.label = L("toolbar.share")
        item.paletteLabel = L("toolbar.share")
        item.toolTip = L("toolbar.share")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: L("toolbar.share"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showShareMenu(_:))
        button.isEnabled = false
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        self.shareButton = button
        item.view = button
        return item
    }

    @objc private func showShareMenu(_ sender: NSButton) {
        shareSelectedItems(sender)
    }

    private func createTagsToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("tags"))
        item.label = L("menu.tags")
        item.paletteLabel = L("menu.tags")
        item.toolTip = L("menu.tags")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "tag", accessibilityDescription: L("menu.tags"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showTagsMenu(_:))
        button.isEnabled = false
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        self.tagsButton = button
        item.view = button
        return item
    }

    @objc private func showTagsMenu(_ sender: NSButton) {
        let menu = NSMenu()

        let colors = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]
        for color in colors {
            let localizedKey = "tag.color.\(color.lowercased())"
            let menuItem = NSMenuItem(title: L(localizedKey), action: #selector(applyTag(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = color
            menu.addItem(menuItem)
        }

        // Add separator and Clear Tag option
        menu.addItem(NSMenuItem.separator())
        let clearItem = NSMenuItem(title: L("menu.clearTag"), action: #selector(clearTag), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func clearTag() {
        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else { return }
        contentVC.clearTags()
    }

    private func createActionsToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("actions"))
        item.label = L("toolbar.actions")
        item.paletteLabel = L("toolbar.actions")
        item.toolTip = L("toolbar.actions")

        let button = NSButton()
        button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: L("toolbar.actions"))
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(showActionsMenu(_:))
        button.isEnabled = true
        button.frame = NSRect(x: 0, y: 0, width: 36, height: 28)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown

        self.actionsButton = button
        item.view = button
        return item
    }

    @objc private func showActionsMenu(_ sender: NSButton) {
        let menu = NSMenu()

        let selectedItems = getSelectedItems()
        let hasSelection = !selectedItems.isEmpty
        let selectedIsDirectory = selectedItems.first?.isDirectory ?? false
        let isColumnView = (activePane == .left ? leftContentViewController : rightContentViewController)?.currentViewMode == .columns

        // Open / Open With
        // In column view, disable Open for directories
        let openEnabled = hasSelection && !(isColumnView && selectedIsDirectory)
        let openItem = NSMenuItem(title: L("menu.open"), action: openEnabled ? #selector(openSelected(_:)) : nil, keyEquivalent: "o")
        openItem.target = self
        openItem.isEnabled = openEnabled
        menu.addItem(openItem)
        
        let openWithItem = NSMenuItem(title: L("menu.openWith"), action: nil, keyEquivalent: "")
        openWithItem.target = self
        openWithItem.submenu = createOpenWithMenu()
        openWithItem.isEnabled = hasSelection
        menu.addItem(openWithItem)

        menu.addItem(NSMenuItem.separator())

        // Quick Look
        let quickLookItem = NSMenuItem(title: L("menu.quickLook"), action: hasSelection ? #selector(quickLookSelected(_:)) : nil, keyEquivalent: "y")
        quickLookItem.target = self
        menu.addItem(quickLookItem)
        
        // Get Info
        let getInfoItem = NSMenuItem(title: L("menu.getInfo"), action: hasSelection ? #selector(getInfoSelected(_:)) : nil, keyEquivalent: "i")
        getInfoItem.target = self
        menu.addItem(getInfoItem)

        menu.addItem(NSMenuItem.separator())

        // Rename
        let renameItem = NSMenuItem(title: L("menu.rename"), action: hasSelection ? #selector(renameSelected(_:)) : nil, keyEquivalent: "")
        renameItem.target = self
        menu.addItem(renameItem)
        
        // Duplicate
        let duplicateItem = NSMenuItem(title: L("menu.duplicate"), action: hasSelection ? #selector(duplicateSelected(_:)) : nil, keyEquivalent: "")
        duplicateItem.target = self
        menu.addItem(duplicateItem)
        
        // Make Alias
        let aliasItem = NSMenuItem(title: L("menu.makeAlias"), action: hasSelection ? #selector(makeAliasSelected(_:)) : nil, keyEquivalent: "")
        aliasItem.target = self
        menu.addItem(aliasItem)
        
        // Compress
        let compressItem = NSMenuItem(title: L("menu.compress"), action: hasSelection ? #selector(compressSelected(_:)) : nil, keyEquivalent: "")
        compressItem.target = self
        menu.addItem(compressItem)

        menu.addItem(NSMenuItem.separator())

        // Copy
        let copyItem = NSMenuItem(title: L("menu.copy"), action: hasSelection ? #selector(copySelectedItems(_:)) : nil, keyEquivalent: "c")
        copyItem.target = self
        menu.addItem(copyItem)

        // Cut
        let cutItem = NSMenuItem(title: L("menu.cut"), action: hasSelection ? #selector(cutSelectedItems(_:)) : nil, keyEquivalent: "x")
        cutItem.target = self
        menu.addItem(cutItem)

        // Paste
        let pasteItem = NSMenuItem(title: L("menu.paste"), action: #selector(pasteItems(_:)), keyEquivalent: "v")
        pasteItem.target = self
        pasteItem.isEnabled = FileClipboard.shared.hasContent()
        menu.addItem(pasteItem)

        menu.addItem(NSMenuItem.separator())

        // New Folder
        let newFolderItem = NSMenuItem(title: L("menu.newFolder"), action: #selector(createNewFolder(_:)), keyEquivalent: "n")
        newFolderItem.keyEquivalentModifierMask = [.shift, .command]
        newFolderItem.target = self
        menu.addItem(newFolderItem)

        // New Text File
        let newTextFileItem = NSMenuItem(title: L("menu.newTextFile"), action: #selector(createNewTextFile(_:)), keyEquivalent: "t")
        newTextFileItem.keyEquivalentModifierMask = [.shift, .command]
        newTextFileItem.target = self
        menu.addItem(newTextFileItem)

        // New Folder with Selection
        let newFolderWithSelectionItem = NSMenuItem(title: L("menu.newFolderWithSelection"), action: hasSelection ? #selector(createNewFolderWithSelection(_:)) : nil, keyEquivalent: "")
        newFolderWithSelectionItem.target = self
        menu.addItem(newFolderWithSelectionItem)

        menu.addItem(NSMenuItem.separator())

        // Move to Trash
        let trashItem = NSMenuItem(title: L("menu.moveToTrash"), action: hasSelection ? #selector(trashSelected(_:)) : nil, keyEquivalent: "")
        trashItem.target = self
        menu.addItem(trashItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }
    
    private func createOpenWithMenu() -> NSMenu {
        let menu = NSMenu()

        guard let selectedItem = getSelectedItems().first,
              !selectedItem.isDirectory else {
            let defaultItem = NSMenuItem(title: L("menu.noApplications"), action: nil, keyEquivalent: "")
            defaultItem.isEnabled = false
            menu.addItem(defaultItem)
            return menu
        }

        // Get applications that can open this file
        let url = selectedItem.url
        let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: url)

        if appURLs.isEmpty {
            let defaultItem = NSMenuItem(title: L("menu.noApplications"), action: nil, keyEquivalent: "")
            defaultItem.isEnabled = false
            menu.addItem(defaultItem)
        } else {
            for appURL in appURLs {
                // Get application name from bundle
                let appName: String
                if let bundle = Bundle(url: appURL) {
                    appName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                        ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                        ?? appURL.deletingPathExtension().lastPathComponent
                } else {
                    appName = appURL.deletingPathExtension().lastPathComponent
                }

                let item = NSMenuItem(title: appName, action: #selector(openWithApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = appURL

                // Get application icon
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon

                menu.addItem(item)
            }
        }

        // Add "Other..." option
        menu.addItem(NSMenuItem.separator())
        let otherItem = NSMenuItem(title: L("menu.other"), action: #selector(chooseApplicationForOpenWith(_:)), keyEquivalent: "")
        otherItem.target = self
        menu.addItem(otherItem)

        return menu
    }

    @objc private func chooseApplicationForOpenWith(_ sender: NSMenuItem) {
        guard let selectedItem = getSelectedItems().first else { return }

        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.message = String(format: L("menu.selectAppToOpen"), selectedItem.name)

        if panel.runModal() == .OK, let appURL = panel.url {
            NSWorkspace.shared.open([selectedItem.url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
    
    @objc private func openWithApp(_ sender: NSMenuItem) {
        guard let appURL = sender.representedObject as? URL,
              let selectedItem = getSelectedItems().first else { return }
        NSWorkspace.shared.open([selectedItem.url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
    
    // MARK: - Helper Methods
    
    /// Returns a display-friendly name for a directory URL.
    /// Special cases like .Trash are shown as "Trash".
    static func displayName(for url: URL) -> String {
        displayName(for: url.lastPathComponent)
    }
    
    /// Returns a display-friendly name from a string.
    static func displayName(for name: String) -> String {
        if name == ".Trash" {
            return "Trash"
        }
        return name
    }
    
    private func getSelectedItems() -> [FileItem] {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        return contentVC?.getSelectedItems() ?? []
    }

    private func createSearchToolbarItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("search"))
        item.label = L("toolbar.search")
        item.paletteLabel = L("toolbar.search")
        item.toolTip = L("toolbar.search")

        // Create search field
        let searchField = NSSearchField()
        searchField.placeholderString = L("toolbar.search")
        searchField.target = self
        searchField.action = #selector(performSearch(_:))
        searchField.bezelStyle = .roundedBezel
        searchField.isBezeled = true
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.sendsSearchStringImmediately = true
        self.searchField = searchField
        
        // Set delegate for live search
        searchField.delegate = self

        self.searchField = searchField
        item.view = searchField
        
        // Setup searcher callback
        fileSearcher.onResultsUpdated = { [weak self] in
            self?.updateSearchResults()
        }
        
        return item
    }

    // MARK: - Helper Methods
    
    /// Get the directory state for the active pane
    private func getActiveDirectoryState() -> DirectoryState? {
        if isDualPaneMode {
            let result: DirectoryState?
            if activePane == .right {
                result = dualPaneContainer?.rightPaneContainer?.contentViewController?.directoryState
            } else {
                result = dualPaneContainer?.leftPaneContainer?.contentViewController?.directoryState
            }
            return result
        }
        return tabManager.activeTab?.directoryState
    }

    // MARK: - Tab Management

    private func updateTabBar() {
        guard let tabBarView = tabBarView else { return }

        // Hide window-level tab bar in dual-pane mode
        if isDualPaneMode {
            tabBarView.isHidden = true
            tabBarHeightConstraint?.constant = 0
            return
        }
        
        let showTabBar = tabManager.tabs.count > 1
        tabBarView.updateTabs(tabManager.tabs, activeIndex: tabManager.activeTabIndex)
        tabBarView.isHidden = !showTabBar
        tabBarHeightConstraint?.constant = showTabBar ? 25 : 0
    }

    private func updateActiveTab() {
        guard let dualPane = dualPaneContainer,
              let activeTab = tabManager.activeTab else {
            return
        }

        // Update tab title (only for single-pane mode)
        if let tabBarView = tabBarView, !isDualPaneMode {
            let tabViews = tabBarView.subviews.compactMap { $0 as? TabItemView }
            for (index, tabView) in tabViews.enumerated() {
                if index == tabManager.activeTabIndex {
                    tabView.updateTitle(activeTab.directoryState.currentURL.lastPathComponent)
                }
            }
        }

        // Check if the current tab is remote
        let isTabRemote = activeTab.isRemote
        
        // In single-pane remote mode, handle tab switching
        if isSinglePaneRemoteMode {
            if !isTabRemote {
                // Tab switched to local, update the pane
                dualPaneContainer?.leftPaneContainer?.isRemote = false
                
                // Update content view controller
                let leftVC = ContentViewController(directoryState: activeTab.directoryState)
                leftContentViewController = leftVC
                dualPaneContainer?.leftPaneContainer?.setContentViewController(leftVC)
                
                updateTabBar()
                updateStatusBar()
                updatePathBar()
                updateSidebarSelection()
            } else {
                // Still remote, update content for the new tab
                dualPaneContainer?.leftPaneContainer?.isRemote = true
                
                // Update content view controller
                let leftVC = ContentViewController(directoryState: activeTab.directoryState)
                leftContentViewController = leftVC
                dualPaneContainer?.leftPaneContainer?.setContentViewController(leftVC)
                
                updateTabBar()
                updateStatusBar()
                updatePathBar()
                updateSidebarSelection()
            }
            return
        }
        
        // If tab is remote but we're not in single-pane remote mode, we need to switch to remote mode
        if isTabRemote && !isSinglePaneRemoteMode {
            updateActiveTabForRemote(activeTab)
            return
        }
        
        // Check if we need to create a new content view controller
        // Only create new one if:
        // 1. There is no existing controller
        // 2. The DirectoryState instance changed (different tab)
        let needsNewController = leftContentViewController == nil
            || leftContentViewController?.directoryState !== activeTab.directoryState

        if needsNewController {
            if isDualPaneMode {
                // Dual-pane mode: left pane is local
                let leftPane = PaneContainerView(initialURL: activeTab.directoryState.currentURL)
                leftPane.isRemote = false
                dualPane.setLeftPane(leftPane)

                // Right pane: check if there's an existing remote pane
                if dualPaneContainer?.rightPaneContainer is RemotePaneContainerView {
                    // Keep existing remote pane
                    // isRemote is already set correctly
                } else {
                    // Create local right pane for dual-pane mode
                    let rightPane = PaneContainerView(initialURL: activeTab.directoryState.currentURL)
                    rightPane.isRemote = false
                    dualPane.setRightPane(rightPane)
                }
                
                // Set active pane
                if dualPaneContainer?.rightPaneContainer is RemotePaneContainerView {
                    activePane = .right
                    leftPane.isActive = false
                    dualPaneContainer?.rightPaneContainer?.isActive = true
                } else {
                    activePane = .left
                    leftPane.isActive = true
                    dualPaneContainer?.rightPaneContainer?.isActive = false
                }

                // No window-level content view controllers in dual-pane mode
                leftContentViewController = nil
                rightContentViewController = nil
            } else {
                // Single-pane mode: use window-level tab manager
                let leftVC = ContentViewController(directoryState: activeTab.directoryState)
                leftContentViewController = leftVC

                let leftPane = PaneContainerView(tabManager: tabManager)
                leftPane.isActive = false  // No highlight in single-pane mode
                leftPane.setContentViewController(leftVC)  // Use external content VC
                dualPane.setLeftPane(leftPane)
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
        guard let activeTab = tabManager.activeTab else { return }
        let leftPane = dualPaneContainer?.leftPaneContainer
        leftPane?.updateItemCount(activeTab.directoryState.items.count)
        leftPane?.updateSelectedCount(0)
    }

    private func updatePathBar() {
        guard let activeTab = tabManager.activeTab else { return }
        let leftPane = dualPaneContainer?.leftPaneContainer
        leftPane?.pathBarView?.directoryState = activeTab.directoryState

        // Update window title with directory name
        window?.title = Self.displayName(for: activeTab.directoryState.currentURL)
    }

    @objc func createNewTab() {
        // In dual pane mode, create tab in the active pane
        if isDualPaneMode, let dualPane = dualPaneContainer {
            let activePane = dualPane.rightPaneContainer?.isActive == true
                ? dualPane.rightPaneContainer
                : dualPane.leftPaneContainer
            activePane?.createNewTab()
            return
        }

        // Single pane mode - inherit connection from current tab
        tabManager.createNewTabInheritingConnection()
        updateActiveTab()
    }

    @objc func closeCurrentTab() {
        if tabManager.tabs.count <= 1 {
            // Close window if only one tab
            window?.close()
        } else {
            tabManager.closeTab(at: tabManager.activeTabIndex)
            updateActiveTab()
        }
    }

    @objc func closeWindow(_ sender: Any?) {
        window?.close()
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
        // If currently in dual pane mode with remote, just exit without disconnecting
        if isDualPaneMode {
            // Clear single-pane remote mode flag
            isSinglePaneRemoteMode = false
        }
        
        isDualPaneMode.toggle()

        if isDualPaneMode {
            // Create right pane with current directory
            let currentURL = getActiveDirectoryState()?.currentURL ?? FileManager.default.homeDirectoryForCurrentUser
            let rightPane = PaneContainerView(initialURL: currentURL)
            dualPaneContainer?.setRightPane(rightPane)

            // Need to recreate panes with their own tab managers
            updateActiveTab()
            
            // Set active pane to left by default for local dual-pane mode
            activePane = .left
            dualPaneContainer?.leftPaneContainer?.isActive = true
            dualPaneContainer?.rightPaneContainer?.isActive = false
        } else {
            // Switching from dual-pane to single-pane
            dualPaneContainer?.setRightPane(nil)

            // Clear the isActive state on left pane
            dualPaneContainer?.leftPaneContainer?.isActive = false

            // Clear dual-pane content view controllers
            leftContentViewController = nil
            rightContentViewController = nil

            // Force recreate the pane with correct state
            // Need to force creation even if directoryState hasn't changed
            if let activeTab = tabManager.activeTab {
                let leftVC = ContentViewController(directoryState: activeTab.directoryState)
                leftContentViewController = leftVC

                let leftPane = PaneContainerView(tabManager: tabManager)
                leftPane.isActive = false
                leftPane.setContentViewController(leftVC)
                dualPaneContainer?.setLeftPane(leftPane)
            } else {
            }
        }

        dualPaneContainer?.isDualPaneMode = isDualPaneMode
        updateDualPaneButtonState()
        updateTabBar()
    }

    private func updateDualPaneButtonState() {
        if isDualPaneMode {
            dualPaneButton?.contentTintColor = .controlAccentColor
        } else {
            dualPaneButton?.contentTintColor = .labelColor
        }
    }
    
    // MARK: - Remote Connection
    
    /// Last path for reconnection (SFTP/FTP: full path, SMB: path inside share)
    private var lastRemotePath: String?
    /// SMB share name for reconnection (only used for SMB)
    private var lastSMBShareName: String?
    /// Server type of last remote path (to ensure reconnection uses same type)
    private var lastRemotePathServerType: FileSystemConnectionConfig.ServerType?
    /// Last connected server profile for reconnection
    private var lastConnectedProfile: ServerProfile?
    
    @objc func disconnectRemoteConnection() {
        guard isDualPaneMode, let rightPane = dualPaneContainer?.rightPaneContainer as? RemotePaneContainerView else {
            return
        }
        
        // Save share name for SMB reconnection
        let provider = rightPane.fileSystemProvider
        
        if let smbProvider = provider as? SMBFileSystemProvider {
            // For SMB, save both share name and current path inside share
            lastSMBShareName = smbProvider.connectedShareName
            lastRemotePathServerType = .smb
            // Get current path inside share
            if let dirState = rightPane.directoryState {
                let currentPath = dirState.currentURL.path
                lastRemotePath = currentPath
            }
        } else if provider is SFTPFileSystemProvider {
            // For SFTP, save the current path
            if let dirState = rightPane.directoryState {
                let currentPath = dirState.currentURL.path
                lastRemotePath = currentPath
                lastRemotePathServerType = .sftp
                lastSMBShareName = nil
            }
        } else if provider is FTPFileSystemProvider {
            // For FTP, save the current path
            if let dirState = rightPane.directoryState {
                let currentPath = dirState.currentURL.path
                lastRemotePath = currentPath
                lastRemotePathServerType = .ftp
                lastSMBShareName = nil
            }
        }
        
        // Disconnect from ConnectionManager (this will remove sidebar item)
        if let config = rightPane.connectionConfig {
            Task {
                await ConnectionManager.shared.disconnect(config)
            }
        }
        
        // Exit to single-pane local mode
        exitDualPaneMode()
    }

    // MARK: - Toolbar Actions

    @objc func goBack(_ sender: Any?) {
        let dirState = getActiveDirectoryState()
        guard let activeDirState = dirState else { return }

        // Get current selection to save for when we return
        let currentSelection = getActivePaneContainer()?.getSelectedItems().first?.name

        activeDirState.goBack(currentSelection: currentSelection)
    }

    @objc func goForward(_ sender: Any?) {
        let dirState = getActiveDirectoryState()
        guard let activeDirState = dirState else { return }

        // Get current selection to save for when we return
        let currentSelection = getActivePaneContainer()?.getSelectedItems().first?.name

        activeDirState.goForward(currentSelection: currentSelection)
    }

    @objc func goUp(_ sender: Any?) {
        let dirState = getActiveDirectoryState()
        dirState?.goUp()
    }

    private func getActivePaneContainer() -> PaneContainerView? {
        if isDualPaneMode {
            return activePane == .right
                ? dualPaneContainer?.rightPaneContainer
                : dualPaneContainer?.leftPaneContainer
        } else {
            return dualPaneContainer?.leftPaneContainer
        }
    }

    @objc func refresh(_ sender: Any?) {
        // Refresh the active pane's directory state
        let dirState: DirectoryState?
        if activePane == .right, let rightVC = rightContentViewController {
            dirState = rightVC.directoryState
        } else {
            dirState = tabManager.activeTab?.directoryState
        }
        
        dirState?.reload()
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
        viewModeSegmentedControl?.selectedSegment = sender.selectedSegment
    }

    @objc func goToFolder(_ sender: Any?) {
        // Activate breadcrumb editing via Cmd+L
        let pane = activePane == .left ? dualPaneContainer?.leftPaneContainer : dualPaneContainer?.rightPaneContainer
        pane?.pathBarView?.enterEditMode()
    }

    @objc func toggleSidebar(_ sender: Any?) {
        isSidebarVisible.toggle()
    }

    @objc func showSearch(_ sender: Any?) {
        // Activate search in current content view
        if let contentVC = leftContentViewController {
            contentVC.activateSearch()
        }
    }

    @objc func performSearch(_ sender: NSSearchField) {
        let query = sender.stringValue
        performSearch(with: query)
    }
    
    private func performSearch(with query: String) {
        guard let activeTab = tabManager.activeTab else { return }
        let directoryState = activeTab.directoryState
        let leftPane = dualPaneContainer?.leftPaneContainer
        
        if query.isEmpty {
            // Clear search and show normal directory contents
            directoryState.isSearchMode = false
            directoryState.searchQuery = ""
            directoryState.searchResults = []
            fileSearcher.clearResults()
            leftPane?.updateStatusText(nil)
            leftContentViewController?.updateSearchMode(isSearching: false)
            reloadCurrentView()
        } else {
            // Enter search mode
            directoryState.isSearchMode = true
            directoryState.searchQuery = query
            
            // Update search UI
            leftContentViewController?.updateSearchMode(isSearching: true)
            leftContentViewController?.setSearchScope(directoryState.searchScope)
            
            let scope = directoryState.searchScope
            let directory = directoryState.currentURL
            
            fileSearcher.search(query: query, scope: scope, directory: directory)
        }
    }
    
    private func updateSearchResults() {
        guard let activeTab = tabManager.activeTab else { return }
        let directoryState = activeTab.directoryState
        let leftPane = dualPaneContainer?.leftPaneContainer
        
        directoryState.searchResults = fileSearcher.results
        directoryState.searchResultCount = fileSearcher.resultCount
        
        // Update status bar with search result count
        if fileSearcher.isSearching {
            leftPane?.updateStatusText("Searching... (\(fileSearcher.resultCount) found)")
        } else if !fileSearcher.results.isEmpty {
            leftPane?.updateStatusText("\(fileSearcher.resultCount) results")
        }
    }

    @objc func clearSearch() {
        searchField?.stringValue = ""
        fileSearcher.clearResults()
        dualPaneContainer?.leftPaneContainer?.updateStatusText(nil)
        leftContentViewController?.updateSearchMode(isSearching: false)
        if let directoryState = tabManager.activeTab?.directoryState {
            directoryState.isSearchMode = false
            directoryState.searchQuery = ""
            directoryState.searchResults = []
        }
        reloadCurrentView()
    }
    
    @objc private func handleSearchScopeChange() {
        // Re-run search with new scope
        if let query = searchField?.stringValue, !query.isEmpty {
            performSearch(with: query)
        }
    }

    // MARK: - Sort Actions

    @objc func sortByName(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .name
        reloadCurrentView()
    }

    @objc func sortBySize(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .size
        reloadCurrentView()
    }

    @objc func sortByDate(_ sender: Any?) {
        getActiveDirectoryState()?.sortBy = .dateModified
        reloadCurrentView()
    }

    @objc func toggleSortOrder(_ sender: Any?) {
        getActiveDirectoryState()?.sortAscending.toggle()
        reloadCurrentView()
    }

    // MARK: - Clipboard Actions

    @objc func copySelectedItems(_ sender: Any?) {
        // Check if a text field is first responder
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            firstResponder.copy(sender)
            return
        }
        
        let items = getSelectedItems()
        guard !items.isEmpty else { return }
        
        let urls = items.map { $0.url }
        FileClipboard.shared.write(urls, cut: false)
    }

    @objc func cutSelectedItems(_ sender: Any?) {
        // Check if a text field is first responder
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            firstResponder.cut(sender)
            return
        }
        
        let items = getSelectedItems()
        guard !items.isEmpty else { return }
        
        let urls = items.map { $0.url }
        FileClipboard.shared.write(urls, cut: true)
    }

    @objc func pasteItems(_ sender: Any?) {
        // Check if a text field is first responder
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            firstResponder.paste(sender)
            return
        }

        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else { return }

        // For Column View, use its own pasteItems method which handles column-specific reload
        if contentVC.currentViewMode == .columns, let columnVC = contentVC.columnViewController {
            columnVC.pasteItems()
            return
        }

        let clipboard = FileClipboard.shared
        guard clipboard.hasContent() else { return }

        // Get the current browse URL - for Column View this is the selected directory
        // For other views, this is the current directory
        let destinationURL = contentVC.getCurrentBrowseURL()

        clipboard.transfer(clipboard.urls, to: destinationURL, move: clipboard.isCut) { _ in
            clipboard.finish(true, changeCount: clipboard.pasteboard.changeCount)
            contentVC.directoryState.reload()
        }
    }

    // MARK: - Edit Actions

    @objc func undo() {
        // Check if a text field is first responder - let it handle undo
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            firstResponder.undoManager?.undo()
            return
        }
        
        // Use FileUndoManager for file operations
        guard FileUndoManager.shared.canUndo else { return }
        if let operation = FileUndoManager.shared.undo() {
            // Refresh the affected directories
            refreshAffectedDirectories(for: operation)
        }
    }

    @objc func redo() {
        // Check if a text field is first responder - let it handle redo
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            firstResponder.undoManager?.redo()
            return
        }
        
        // Use FileUndoManager for file operations
        guard FileUndoManager.shared.canRedo else { return }
        if let operation = FileUndoManager.shared.redo() {
            // Refresh the affected directories
            refreshAffectedDirectories(for: operation)
        }
    }
    
    private func refreshAffectedDirectories(for operation: FileOperation) {
        // Get all directory states from visible panes
        var dirsToRefresh: Set<URL> = []
        
        if let sourceURL = operation.sourceURL {
            dirsToRefresh.insert(sourceURL.deletingLastPathComponent())
        }
        if let destURL = operation.destinationURL {
            dirsToRefresh.insert(destURL.deletingLastPathComponent())
            // Also refresh the destination directory itself for move/copy operations
            if operation.type == .move || operation.type == .copy {
                dirsToRefresh.insert(destURL)
            }
        }
        
        // Refresh current panes
        for dirURL in dirsToRefresh {
            if let leftVC = leftContentViewController {
                let state = leftVC.directoryState
                if state.currentURL == dirURL {
                    state.reload()
                }
            }
            if let rightVC = rightContentViewController {
                let state = rightVC.directoryState
                if state.currentURL == dirURL {
                    state.reload()
                }
            }
        }
    }

    @objc func selectAllItems() {
        // Check if a text field is first responder (e.g., path field, search field)
        if let firstResponder = window?.firstResponder as? NSText,
           firstResponder.isEditable {
            // Let the text field handle select all
            firstResponder.selectAll(nil)
            return
        }
        
        guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else { return }
        contentVC.selectAll()
    }

    private func navigateToURL(_ url: URL) {
        // Clear search when navigating to a new directory
        searchField?.stringValue = ""
        fileSearcher.clearResults()
        
        // Get the current tab manager
        // In single-pane remote mode, use the main tabManager
        // In dual-pane mode, use the active pane's tab manager
        let currentTabManager: TabManager
        if isSinglePaneRemoteMode {
            // Single-pane remote mode: use main tabManager
            currentTabManager = tabManager
        } else if isDualPaneMode {
            // Dual-pane mode: use the active pane's tab manager
            if let activePaneContainer = activePane == .right ? dualPaneContainer?.rightPaneContainer : dualPaneContainer?.leftPaneContainer {
                currentTabManager = activePaneContainer.tabManager
            } else {
                currentTabManager = tabManager
            }
        } else {
            // Single-pane local mode
            currentTabManager = tabManager
        }
        
        // Get the current tab
        guard let currentTab = currentTabManager.activeTab else { return }
        
        // If current tab is local, just navigate
        if currentTab.connectionConfig == nil {
            currentTab.navigate(to: url)
        } else {
            // Switch current tab to local
            currentTab.switchConnection(to: nil, path: url.path)
        }
        
        // Update UI
        updateActiveTab()
        updatePathBar()
        updateSidebarSelection()
        
        // Focus browser view
        if isDualPaneMode && !isSinglePaneRemoteMode {
            if activePane == .right {
                rightContentViewController?.focusBrowserView()
            } else {
                leftContentViewController?.focusBrowserView()
            }
        } else {
            leftContentViewController?.focusBrowserView()
        }
    }

    private func handleNavigationError(_ error: Error, for url: URL) {
        let nsError = error as NSError

        // Check if this is a permission error
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError {
            // Check if this is the Trash directory
            if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
               url == trashURL {
                showTrashPermissionAlert()
            } else {
                showPermissionDeniedAlert(for: url)
            }
        } else {
            // Generic error
            let alert = NSAlert()
            alert.messageText = "Cannot Open Folder"
            alert.informativeText = "Could not open \"\(url.lastPathComponent)\": \(error.localizedDescription)"
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }

        // Update UI anyway to reflect current state
        updateActiveTab()
        updatePathBar()
    }

    private func showTrashPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Cannot Access Trash"
        alert.informativeText = """
        PathPane needs Full Disk Access to view the Trash folder.

        To grant access:
        1. Open System Settings
        2. Go to Privacy & Security > Full Disk Access
        3. Add PathPane to the list

        You may need to restart PathPane after granting permission.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            // Open System Settings to Full Disk Access
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func showPermissionDeniedAlert(for url: URL) {
        let alert = NSAlert()
        alert.messageText = "Permission Denied"
        alert.informativeText = "You don't have permission to access \"\(url.lastPathComponent)\"."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func updateSidebarSelection() {
        guard let sidebar = sidebarView else { return }
        if let activeTab = tabManager.activeTab {
            // Check if the tab is remote
            if let config = activeTab.connectionConfig {
                // Select the remote connection item in sidebar
                let connectionKey = ConnectionKey(config: config)
                let remotePath = "remote://\(connectionKey.serverType):\(connectionKey.host):\(connectionKey.port ?? 0):\(connectionKey.username ?? "")"
                sidebar.selectItem(forRemotePath: remotePath)
            } else {
                // Local path
                sidebar.selectItem(for: activeTab.directoryState.currentURL)
            }
        }
    }

    // MARK: - View Mode Actions

    @objc func switchToListView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .list
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.list)
        if let index = ViewMode.allCases.firstIndex(of: .list) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }

    @objc func switchToIconView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .icon
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.icon)
        if let index = ViewMode.allCases.firstIndex(of: .icon) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }

    @objc func switchToColumnView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .columns
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.columns)
        if let index = ViewMode.allCases.firstIndex(of: .columns) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }

    @objc func switchToGalleryView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .gallery
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.gallery)
        if let index = ViewMode.allCases.firstIndex(of: .gallery) {
            viewModeSegmentedControl?.selectedSegment = index
        }
    }

    // MARK: - Hidden Files

    @objc func toggleHiddenFiles(_ sender: Any?) {
        getActiveDirectoryState()?.showHiddenFiles.toggle()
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

    @objc func createNewTextFile(_ sender: Any?) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.createNewTextFile()
    }

    @objc func trashSelected(_ sender: Any?) {
        getActivePaneContainer()?.contentViewController?.trashSelected()
    }

    @objc func quickLookSelected(_ sender: Any?) {
        let items = getSelectedItems()
        guard !items.isEmpty else { return }

        // Use QLPreviewPanel
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().orderOut(nil)
        } else {
            QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
        }
    }

    @objc func makeAliasSelected(_ sender: Any?) {
        let items = getSelectedItems()
        for item in items {
            let aliasURL = item.url.deletingLastPathComponent()
                .appendingPathComponent(item.name + " alias")
            do {
                try FileManager.default.createSymbolicLink(at: aliasURL, withDestinationURL: item.url)
            } catch {
            }
        }
        reloadCurrentView()
    }

    @objc func compressSelected(_ sender: Any?) {
        let items = getSelectedItems()
        guard !items.isEmpty else { return }
        
        let directoryURL = items.first!.url.deletingLastPathComponent()
        let archiveName: String
        
        if items.count == 1 {
            // Remove extension for single file
            let name = items[0].name
            archiveName = name.contains(".") ? String(name.dropLast(items[0].fileExtension.count + 1)) : name
        } else {
            archiveName = "Archive"
        }
        
        var archiveURL = directoryURL.appendingPathComponent(archiveName + ".zip")
        
        // Ensure unique name
        var counter = 1
        while FileManager.default.fileExists(atPath: archiveURL.path) {
            archiveURL = directoryURL.appendingPathComponent("\(archiveName) \(counter).zip")
            counter += 1
        }
        
        let fileURLs = items.map { $0.url }
        
        Task {
            do {
                try await compressFiles(fileURLs, to: archiveURL, in: directoryURL)
                await MainActor.run {
                    reloadCurrentView()
                }
            } catch {
            }
        }
    }

    @objc func createNewFolderWithSelection(_ sender: Any?) {
        let items = getSelectedItems()
        guard !items.isEmpty else { return }
        
        let directoryURL = items.first!.url.deletingLastPathComponent()
        
        // Create new folder
        var folderName = "New Folder"
        var folderURL = directoryURL.appendingPathComponent(folderName)
        var counter = 1
        
        while FileManager.default.fileExists(atPath: folderURL.path) {
            folderName = "New Folder \(counter)"
            folderURL = directoryURL.appendingPathComponent(folderName)
            counter += 1
        }
        
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: false)
            
            // Move selected items to new folder
            for item in items {
                let destURL = folderURL.appendingPathComponent(item.name)
                try FileManager.default.moveItem(at: item.url, to: destURL)
            }
            
            reloadCurrentView()
        } catch {
        }
    }

    private func compressFiles(_ urls: [URL], to archiveURL: URL, in directoryURL: URL) async throws {
        // Use zip command for compression - execute in destination directory
        // This avoids including parent directories in the archive
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = directoryURL
        
        var arguments = ["-r", archiveURL.lastPathComponent]
        // Use relative paths (just the file/directory names)
        arguments.append(contentsOf: urls.map { $0.lastPathComponent })
        
        process.arguments = arguments
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            throw NSError(domain: "CompressError", code: Int(process.terminationStatus), userInfo: nil)
        }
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
        
        // Listen for active connections changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleActiveConnectionsChanged),
            name: ConnectionManager.activeConnectionsChanged,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePaneDidBecomeActive),
            name: .paneDidBecomeActive,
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
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSearchScopeChange),
            name: .searchScopeDidChange,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOpenInNewTab),
            name: .openInNewTab,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildToolbar),
            name: .languageChanged,
            object: nil
        )
    }
    
    @objc private func rebuildToolbar() {
        // Rebuild toolbar items with new language
        if let window = window {
            toolbar?.isVisible = false
            setupToolbar(for: window)
            toolbar?.isVisible = true
        }
    }

    @objc private func handleToggleSidebar() {
        toggleSidebar(nil)
    }
    
    @objc private func handlePaneDidBecomeActive(_ notification: Notification) {
        // Only handle pane activation in dual-pane mode (not single-pane remote mode)
        guard isDualPaneMode, !isSinglePaneRemoteMode else { return }

        // Handle both PaneContainerView and DirectoryState as notification object
        if let pane = notification.object as? PaneContainerView {
            // Determine which pane became active
            if pane == dualPaneContainer?.leftPaneContainer {
                activePane = .left
                dualPaneContainer?.leftPaneContainer?.isActive = true
                dualPaneContainer?.rightPaneContainer?.isActive = false
            } else if pane == dualPaneContainer?.rightPaneContainer {
                activePane = .right
                dualPaneContainer?.leftPaneContainer?.isActive = false
                dualPaneContainer?.rightPaneContainer?.isActive = true
            }
        } else if let dirState = notification.object as? DirectoryState {
            // In dual-pane mode, check PaneContainerView's contentViewController
            let leftDirState = dualPaneContainer?.leftPaneContainer?.contentViewController?.directoryState
            let rightDirState = dualPaneContainer?.rightPaneContainer?.contentViewController?.directoryState

            if leftDirState === dirState {
                activePane = .left
                dualPaneContainer?.leftPaneContainer?.isActive = true
                dualPaneContainer?.rightPaneContainer?.isActive = false
            } else if rightDirState === dirState {
                activePane = .right
                dualPaneContainer?.leftPaneContainer?.isActive = false
                dualPaneContainer?.rightPaneContainer?.isActive = true
            }
        }
    }
    
    @objc private func handleOpenInNewTab(_ notification: Notification) {
        guard let url = notification.userInfo?["url"] as? URL else { return }

        if isDualPaneMode {
            // Find which pane sent the notification
            if let dirState = notification.object as? DirectoryState {
                let leftDirState = dualPaneContainer?.leftPaneContainer?.contentViewController?.directoryState
                let rightDirState = dualPaneContainer?.rightPaneContainer?.contentViewController?.directoryState

                if leftDirState === dirState {
                    dualPaneContainer?.leftPaneContainer?.createNewTab(url: url)
                } else if rightDirState === dirState {
                    dualPaneContainer?.rightPaneContainer?.createNewTab(url: url)
                }
            }
        } else {
            // Single pane mode: use window-level tab manager
            tabManager.createNewTab(url: url)
            updateActiveTab()
            updateTabBar()
        }
    }

    @objc private func handleURLDidChange(_ notification: Notification) {
        // Update window title when directory URL changes
        guard let activeTab = tabManager.activeTab,
              let directoryState = notification.object as? DirectoryState,
              directoryState === activeTab.directoryState else { return }
        window?.title = Self.displayName(for: directoryState.currentURL)
        updateSidebarSelection()
    }

    @objc private func handleItemsDidChange(_ notification: Notification) {
        // Only update if the change is from the active tab's directory state
        guard let activeTab = tabManager.activeTab,
              let directoryState = notification.object as? DirectoryState,
              directoryState === activeTab.directoryState else { return }
        updateStatusBar()
    }
    
    @objc private func handleActiveConnectionsChanged(_ notification: Notification) {
        // Check if current right pane's connection is still active
        guard isDualPaneMode,
              let remotePane = dualPaneContainer?.rightPaneContainer as? RemotePaneContainerView,
              let config = remotePane.connectionConfig else { return }
        
        // If the connection is no longer active, close the right pane
        if !ConnectionManager.shared.isConnected(for: config) {
            exitDualPaneMode()
        }
    }

    @objc private func handleSelectionDidChange(_ notification: Notification) {
        guard let count = notification.userInfo?["count"] as? Int else { return }
        
        // Update the active pane's status bar
        let pane = activePane == .left ? dualPaneContainer?.leftPaneContainer : dualPaneContainer?.rightPaneContainer
        pane?.updateSelectedCount(count)

        // Enable/disable toolbar buttons based on selection
        let hasSelection = count > 0
        shareButton?.isEnabled = hasSelection
        tagsButton?.isEnabled = hasSelection
        // Actions button is always enabled - user requested

        // Refresh Quick Look panel if visible
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().reloadData()
        }
    }

    @objc private func handleColumnViewSelectionChanged(_ notification: Notification) {
        // Handle directory name directly (from navigation)
        if let directoryName = notification.userInfo?["directoryName"] as? String {
            window?.title = Self.displayName(for: directoryName)
            return
        }

        // Handle item selection
        guard let item = notification.userInfo?["item"] as? FileItem else { return }
        if item.isDirectory {
            window?.title = Self.displayName(for: item.name)
        } else {
            // For files, show parent directory name
            window?.title = Self.displayName(for: item.url.deletingLastPathComponent())
        }
    }

    private func showTag(_ tag: String) {
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.directoryState.loadTag(tag)
    }
    
    /// Connect to remote server from sidebar
    /// Switches the current active tab to the new connection
    private func connectToRemoteFromSidebar(config: FileSystemConnectionConfig) {
        // Clear search when navigating
        searchField?.stringValue = ""
        fileSearcher.clearResults()
        
        // Get the current tab (from main tabManager in single-pane mode)
        guard let currentTab = tabManager.activeTab else { return }
        
        // Get or create the connection
        Task {
            do {
                // Get provider from ConnectionManager (will connect if needed)
                let provider = try ConnectionManager.shared.getProvider(for: config)
                
                // Connect if not already connected
                if !ConnectionManager.shared.isConnected(for: config) {
                    try await ConnectionManager.shared.connect(provider)
                }
                
                await MainActor.run {
                    // Switch current tab to this connection
                    currentTab.switchConnection(to: config, path: nil)
                    
                    // Update UI - this will recreate the pane if needed
                    self.updateActiveTabForRemote(currentTab)
                    self.updatePathBar()
                    self.updateSidebarSelection()
                    
                    // Focus browser view
                    self.leftContentViewController?.focusBrowserView()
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
    
    /// Update the active tab view for a remote connection
    /// Uses a single PaneContainerView with the main tabManager
    private func updateActiveTabForRemote(_ tab: Tab) {
        guard dualPaneContainer != nil else { return }
        
        // If currently in local dual-pane mode, exit to single-pane first
        if isDualPaneMode && !isSinglePaneRemoteMode {
            exitDualPaneMode()
        }
        
        // Create a local pane using the main tabManager
        // This ensures all tabs (remote or local) are managed by the same tabManager
        let pane = PaneContainerView(tabManager: tabManager)
        pane.isRemote = true  // Yellow background for remote
        
        // Create content view controller for the current tab
        let contentVC = ContentViewController(directoryState: tab.directoryState)
        leftContentViewController = contentVC
        pane.setContentViewController(contentVC)
        
        // Enter single-pane mode (with remote styling)
        isDualPaneMode = false
        isSinglePaneRemoteMode = true
        dualPaneContainer?.isDualPaneMode = false
        dualPaneContainer?.setLeftPane(pane)
        dualPaneContainer?.isLeftPaneHidden = false
        dualPaneContainer?.setRightPane(nil)  // No right pane in single-pane mode
        rightContentViewController = nil
        
        // Focus on left pane
        activePane = .left
        
        // No highlight in single-pane mode
        pane.isActive = false
        
        updateDualPaneButtonState()
        updateTabBar()
    }
    
    /// Exit dual-pane mode and return to single local pane
    /// Note: This does NOT disconnect the remote connection - connection persists in ConnectionManager
    private func exitDualPaneMode() {
        // Show left pane again
        dualPaneContainer?.isLeftPaneHidden = false
        
        // Clear right pane (but keep connection in ConnectionManager)
        dualPaneContainer?.setRightPane(nil)
        rightContentViewController = nil
        
        // Exit dual-pane mode
        isDualPaneMode = false
        isSinglePaneRemoteMode = false
        dualPaneContainer?.isDualPaneMode = false
        
        // Focus on left pane
        activePane = .left
        // No highlight in single-pane mode
        dualPaneContainer?.leftPaneContainer?.isActive = false
        
        updateDualPaneButtonState()
        updateTabBar()
        
        // Update sidebar selection to current local directory
        updateSidebarSelection()
    }
    
    /// Exit single-pane remote mode and return to local single-pane
    private func exitSinglePaneRemoteMode() {
        // Show left pane again
        dualPaneContainer?.isLeftPaneHidden = false
        
        // Clear right pane (but keep connection in ConnectionManager)
        dualPaneContainer?.setRightPane(nil)
        rightContentViewController = nil
        
        // Exit remote mode
        isDualPaneMode = false
        isSinglePaneRemoteMode = false
        dualPaneContainer?.isDualPaneMode = false
        
        // Focus on left pane
        activePane = .left
        
        // Create local pane with current tab's directory
        if let activeTab = tabManager.activeTab {
            let leftVC = ContentViewController(directoryState: activeTab.directoryState)
            leftContentViewController = leftVC
            
            let leftPane = PaneContainerView(tabManager: tabManager)
            leftPane.isActive = false
            leftPane.isRemote = false
            leftPane.setContentViewController(leftVC)
            dualPaneContainer?.setLeftPane(leftPane)
        }
        
        updateDualPaneButtonState()
        updateTabBar()
        updateSidebarSelection()
    }

    // MARK: - Keyboard Handlers

    private func setupKeyHandlers() {
        // Remove existing monitor if any
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            
            // Only handle events for main window
            if event.window !== self.window {
                return event
            }
            
            // If a sheet is attached, handle Esc and Cmd+W to close it
            if let sheet = self.window?.attachedSheet {
                if event.keyCode == 53 { // Esc
                    self.window?.endSheet(sheet, returnCode: .cancel)
                    return nil
                }
                if event.modifierFlags.contains(.command) && event.keyCode == 13 { // Cmd+W
                    self.window?.endSheet(sheet, returnCode: .cancel)
                    return nil
                }
                return event
            }
            
            // Only handle if main window is key window
            guard self.window?.isKeyWindow == true else { return event }

            // Check if first responder is a text field (editing)
            if self.window?.firstResponder is NSTextView {
                return event
            }

            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])

            // Cmd+W - Close tab/window
            if modifiers == .command && event.keyCode == 13 {
                if self.isDualPaneMode {
                    // In dual-pane mode, close active pane's tab
                    let activePane = self.activePane == .left ? self.dualPaneContainer?.leftPaneContainer : self.dualPaneContainer?.rightPaneContainer
                    if let pane = activePane, pane.tabCount > 1 {
                        pane.closeTab(at: pane.activeTabIndex)
                    } else {
                        self.window?.close()
                    }
                } else {
                    if self.tabManager.tabs.count > 1 {
                        self.closeCurrentTab()
                    } else {
                        self.window?.close()
                    }
                }
                return nil
            }

            // Cmd+T - New tab
            if modifiers == .command && event.keyCode == 17 {
                if self.isDualPaneMode {
                    // Create tab in active pane
                    let activePane = self.activePane == .left ? self.dualPaneContainer?.leftPaneContainer : self.dualPaneContainer?.rightPaneContainer
                    activePane?.createNewTab()
                } else {
                    self.createNewTab()
                }
                return nil
            }

            // Shift+Tab - Next tab in active pane (dual-pane mode)
            if modifiers == .shift && event.keyCode == 48 {
                if self.isDualPaneMode {
                    let activePane = self.activePane == .left ? self.dualPaneContainer?.leftPaneContainer : self.dualPaneContainer?.rightPaneContainer
                    activePane?.selectNextTab()
                    return nil
                }
            }

            // Ctrl+Tab - Next tab in active pane (alternative)
            if modifiers == .control && event.keyCode == 48 {
                if self.isDualPaneMode {
                    let activePane = self.activePane == .left ? self.dualPaneContainer?.leftPaneContainer : self.dualPaneContainer?.rightPaneContainer
                    activePane?.selectNextTab()
                } else {
                    self.selectNextTab()
                }
                return nil
            }

            // Ctrl+Shift+Tab - Previous tab in active pane
            if modifiers.contains(.control) && modifiers.contains(.shift) && event.keyCode == 48 {
                if self.isDualPaneMode {
                    let activePane = self.activePane == .left ? self.dualPaneContainer?.leftPaneContainer : self.dualPaneContainer?.rightPaneContainer
                    activePane?.selectPreviousTab()
                } else {
                    self.selectPreviousTab()
                }
                return nil
            }

            // Cmd+Shift+N - New folder (check this BEFORE Cmd+N)
            if modifiers == [.command, .shift] && event.keyCode == 45 {
                self.createNewFolder(nil)
                return nil
            }

            // Cmd+N - New window
            if modifiers == .command && event.keyCode == 45 {
                AppDelegate.shared.createWindow()
                return nil
            }

            // Cmd+Shift+T - New text file
            if modifiers == [.command, .shift] && event.keyCode == 17 {
                self.createNewTextFile(nil)
                return nil
            }

            // Cmd+Shift+. - Toggle hidden files
            if modifiers.contains(.command) && modifiers.contains(.shift) && event.keyCode == 47 {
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
            if modifiers.contains(.command) && modifiers.contains(.option) && event.keyCode == 31 {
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

            // Cmd+D - Toggle dual pane mode
            if modifiers == .command && event.keyCode == 2 {
                self.toggleDualPaneMode()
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

            // Tab - Switch between panes in dual-pane mode
            if modifiers.isEmpty && event.keyCode == 48 {
                if self.isDualPaneMode {
                    self.switchActivePane()
                    return nil
                }
                // In single pane mode, don't switch focus to sidebar/search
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

    private func switchActivePane() {
        guard isDualPaneMode else { return }
        
        // Toggle active pane
        activePane = (activePane == .left) ? .right : .left
        
        // Update pane active states
        dualPaneContainer?.leftPaneContainer?.isActive = (activePane == .left)
        dualPaneContainer?.rightPaneContainer?.isActive = (activePane == .right)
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

    @objc func showConnectServerDialog() {
        let dialog = ConnectionDialogController(mode: .connect)
        dialog.onConnect = { [weak self] profile, password in
            self?.handleConnection(profile: profile, password: password)
        }
        window?.beginSheet(dialog.window!, completionHandler: nil)
    }
    
    @objc func connectToServerProfile(_ sender: NSMenuItem) {
        guard let profile = sender.representedObject as? ServerProfile else { return }
        connectToServerProfile(profile)
    }
    
    func connectToServerProfile(_ profile: ServerProfile) {
        // Save as last connected profile for reconnection
        lastConnectedProfile = profile
        
        // Determine connection path based on server type
        var connectionPath = profile.defaultPath
        if connectionPath == nil || connectionPath!.isEmpty {
            let serverType = FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp
            switch serverType {
            case .sftp:
                connectionPath = "~"
            case .smb, .ftp, .local:
                connectionPath = nil
            }
        }
        
        // Load password from Keychain with Touch ID verification
        if profile.savePassword, let username = profile.username {
            CredentialStore.shared.loadCredentialAsync(
                server: profile.credentialKey,
                username: username
            ) { [weak self] result in
                guard let self = self else { return }
                
                // User canceled Touch ID, don't show error
                if CredentialStore.shared.lastLoadWasCanceled {
                    return
                }
                
                let password = result?.password
                let config = FileSystemConnectionConfig(
                    serverType: FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp,
                    host: profile.host,
                    port: profile.port,
                    username: profile.username,
                    password: password,
                    path: connectionPath
                )
                self.connectToServer(config: config)
            }
        } else {
            let config = FileSystemConnectionConfig(
                serverType: FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp,
                host: profile.host,
                port: profile.port,
                username: profile.username,
                password: nil,
                path: connectionPath
            )
            connectToServer(config: config)
        }
    }
    
    @objc func quickConnectToDefaultServer() {
        // Prefer last connected profile over default profile
        let profile = lastConnectedProfile ?? ServerProfileManager.shared.defaultProfile
        
        guard let profile = profile else {
            ErrorHandler.shared.showError(
                title: "No Server",
                message: "No server configured. Use Connect to Server to add one."
            )
            return
        }
        
        let profileServerType = FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp
        
        // Determine share name (for SMB) and initial path
        var connectionPath = profile.defaultPath
        var initialPath: String? = nil
        
        if profileServerType == .smb {
            if let shareName = lastSMBShareName, lastRemotePathServerType == .smb {
                connectionPath = shareName
                initialPath = lastRemotePath
            }
        } else {
            if let lastPath = lastRemotePath, lastRemotePathServerType == profileServerType {
                connectionPath = lastPath
            }
        }
        
        // Set default path based on server type
        if connectionPath == nil || connectionPath!.isEmpty {
            let serverType = FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp
            switch serverType {
            case .sftp:
                connectionPath = "~"
            case .smb, .ftp, .local:
                connectionPath = nil
            }
        }
        
        // Load password from Keychain with Touch ID verification
        if profile.savePassword, let username = profile.username {
            CredentialStore.shared.loadCredentialAsync(
                server: profile.credentialKey,
                username: username
            ) { [weak self] result in
                guard let self = self else { return }
                
                // User canceled Touch ID, don't show error
                if CredentialStore.shared.lastLoadWasCanceled {
                    return
                }
                
                let password = result?.password
                let config = FileSystemConnectionConfig(
                    serverType: FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp,
                    host: profile.host,
                    port: profile.port,
                    username: profile.username,
                    password: password,
                    path: connectionPath
                )
                // Clear last remote path after using it
                self.lastRemotePath = nil
                self.lastRemotePathServerType = nil
                self.lastSMBShareName = nil
                self.connectToServer(config: config, initialPath: initialPath)
            }
        } else {
            // No saved password, connect without
            let config = FileSystemConnectionConfig(
                serverType: FileSystemConnectionConfig.ServerType(rawValue: profile.serverType.rawValue) ?? .sftp,
                host: profile.host,
                port: profile.port,
                username: profile.username,
                password: nil,
                path: connectionPath
            )
            // Clear last remote path after using it
            lastRemotePath = nil
            lastRemotePathServerType = nil
            lastSMBShareName = nil
            self.connectToRemotePane(config: config, initialPath: initialPath)
        }
    }
    
    private func connectToServer(config: FileSystemConnectionConfig, initialPath: String? = nil) {
        connectToRemotePane(config: config, initialPath: initialPath)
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
    
    func tabBarView(_ view: TabBarView, didReorderTabsFrom oldIndex: Int, to newIndex: Int) {
        tabManager.moveTab(from: oldIndex, to: newIndex)
        updateTabBar()
    }
    
    func tabBarView(_ view: TabBarView, didDragTabOut index: Int) {
        // Create new window with the dragged tab
        guard index >= 0 && index < tabManager.tabs.count else { return }
        
        let tab = tabManager.tabs[index]
        let tabURL = tab.directoryState.currentURL
        let tabConfig = tab.connectionConfig
        
        // Get the current window position
        let currentWindowFrame = window?.frame ?? NSRect(x: 0, y: 0, width: 1050, height: 680)
        
        // Close the tab if there are multiple tabs
        if tabManager.tabs.count > 1 {
            tabManager.closeTab(at: index)
            updateActiveTab()
            updateTabBar()
        }
        
        // Create new window controller
        let newWindowController = MainWindowController()
        
        // Setup the new window with the tab's data
        if let config = tabConfig {
            // Remote tab - need to connect in new window
            Task { @MainActor in
                do {
                    let provider = try ConnectionManager.shared.getProvider(for: config)
                    if !ConnectionManager.shared.isConnected(for: config) {
                        try await ConnectionManager.shared.connect(provider)
                    }
                    
                    // Set up the new window's tab
                    newWindowController.tabManager.tabs[0].switchConnection(to: config, path: tabURL.path)
                    newWindowController.updateActiveTab()
                    newWindowController.updatePathBar()
                    newWindowController.updateSidebarSelection()
                } catch {
                    // If connection fails, just use local
                    newWindowController.tabManager.tabs[0].navigate(to: tabURL)
                    newWindowController.updateActiveTab()
                }
            }
        } else {
            // Local tab - just navigate
            newWindowController.tabManager.tabs[0].navigate(to: tabURL)
            newWindowController.updateActiveTab()
        }
        
        // Position the new window offset from current
        let newFrame = NSRect(
            x: currentWindowFrame.origin.x + 50,
            y: currentWindowFrame.origin.y - 50,
            width: currentWindowFrame.width,
            height: currentWindowFrame.height
        )
        newWindowController.window?.setFrame(newFrame, display: false)
        
        // Show the new window
        newWindowController.showWindow(nil)
        newWindowController.window?.makeKeyAndOrderFront(nil)
    }
    
    // MARK: - Menu Item Validation

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // Always enable toggleSidebar
        if menuItem.action == #selector(toggleSidebar(_:)) {
            return true
        }
        // Always enable closeWindow
        if menuItem.action == #selector(closeWindow(_:)) {
            return true
        }
        return menuItem.isEnabled
    }
}

// MARK: - NSWindowDelegate

extension MainWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Save window size
        if let window = window {
            SettingsManager.shared.windowSize = window.frame.size
        }

        // Note: Do NOT disconnect remote connections - they persist in ConnectionManager
        // Connections will remain active and can be re-accessed from sidebar

        // Only save dual pane mode if it's LOCAL dual pane mode (not remote)
        // Remote mode should not persist across restarts
        if isSinglePaneRemoteMode {
            // Was in single-pane remote mode, start fresh next time
            SettingsManager.shared.dualPaneMode = false
        } else if isDualPaneMode, dualPaneContainer?.rightPaneContainer is RemotePaneContainerView {
            // Was in dual-pane remote mode, start fresh next time
            SettingsManager.shared.dualPaneMode = false
        } else {
            // Local single or dual pane mode - save as is
            SettingsManager.shared.dualPaneMode = isDualPaneMode
        }

        // Do NOT save last visited directory - always start with default
    }
}

// MARK: - NSToolbarDelegate

extension MainWindowController: NSToolbarDelegate {

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier.rawValue {
        case "connect":
            return createConnectToolbarItem()
        case "sidebarToggle":
            return createSidebarToggleToolbarItem()
        case "navigation":
            return createNavigationToolbarItem()
        case "viewMode":
            return createViewModeToolbarItem()
        case "dualPane":
            return createDualPaneToolbarItem()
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
            NSToolbarItem.Identifier("connect"),
            .space,
            NSToolbarItem.Identifier("sidebarToggle"),
            .flexibleSpace,
            NSToolbarItem.Identifier("navigation"),
            .space,
            NSToolbarItem.Identifier("viewMode"),
            .space,
            NSToolbarItem.Identifier("dualPane"),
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

// MARK: - NSSearchFieldDelegate

extension MainWindowController: NSSearchFieldDelegate {
    
    func controlTextDidChange(_ obj: Notification) {
        guard let searchField = obj.object as? NSSearchField else { return }
        let query = searchField.stringValue
        
        // Live search as user types
        performSearch(with: query)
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
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                panel.dataSource = self
                panel.delegate = self
            }
        } else {
            DispatchQueue.main.sync {
                panel.dataSource = self
                panel.delegate = self
            }
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                panel.dataSource = nil
                panel.delegate = nil
            }
        } else {
            DispatchQueue.main.sync {
                panel.dataSource = nil
                panel.delegate = nil
            }
        }
    }
}

// MARK: - QLPreviewPanelDataSource

extension MainWindowController: QLPreviewPanelDataSource {

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                    return 0
                }
                return contentVC.getSelectedItems().count
            }
        } else {
            return DispatchQueue.main.sync {
                guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                    return 0
                }
                return contentVC.getSelectedItems().count
            }
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                    return nil
                }
                let selectedItems = contentVC.getSelectedItems()
                guard index < selectedItems.count else { return nil }
                return selectedItems[index].url as NSURL
            }
        } else {
            let url = DispatchQueue.main.sync {
                guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                    return nil as URL?
                }
                let selectedItems = contentVC.getSelectedItems()
                guard index < selectedItems.count else { return nil as URL? }
                return selectedItems[index].url
            }
            return url.map { $0 as NSURL }
        }
    }
}

// MARK: - QLPreviewPanelDelegate

extension MainWindowController: QLPreviewPanelDelegate {

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        let isKeyDown = event.type == .keyDown
        let keyCode = event.keyCode

        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                handleQuickLookKeyEvent(panel: panel, isKeyDown: isKeyDown, keyCode: keyCode)
            }
        } else {
            return DispatchQueue.main.sync {
                handleQuickLookKeyEvent(panel: panel, isKeyDown: isKeyDown, keyCode: keyCode)
            }
        }
    }

    private func handleQuickLookKeyEvent(panel: QLPreviewPanel, isKeyDown: Bool, keyCode: UInt16) -> Bool {
        guard isKeyDown else { return false }

        if keyCode == 49 || keyCode == 53 { // Space or Escape
            panel.close()
            return true
        }
        if keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126 {
            guard let contentVC = activePane == .left ? leftContentViewController : rightContentViewController else {
                return false
            }
            guard let newIndex = contentVC.getNavigationIndex(forKeyCode: keyCode) else {
                return false
            }
            let currentIndex = contentVC.getSelectedIndex() ?? -1
            if newIndex != currentIndex {
                contentVC.selectItemAtIndex(newIndex)
                // Reload data to refresh the preview with the newly selected item
                panel.reloadData()
            }
            return true
        }
        return false
    }
}
