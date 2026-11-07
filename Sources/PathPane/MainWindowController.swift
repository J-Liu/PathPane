// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Main Window Controller

class MainWindowController: NSWindowController {

    // MARK: - Properties

    private let tabManager = TabManager.shared
    private var toolbar: NSToolbar?
    private var customToolbarView: NSView?
    private var tabBarView: TabBarView?
    private var dualPaneContainer: DualPaneContainerView?
    private var sidebarView: SidebarView?
    private var sidebarSplitView: NSSplitView?
    private var sidebarWidthConstraint: NSLayoutConstraint?
    private var contentSplitView: NSSplitView?

    // View mode buttons for toggle behavior
    private var iconViewButton: NSButton?
    private var listViewButton: NSButton?
    private var thumbnailViewButton: NSButton?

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
            // TODO: Update right sidebar visibility when implemented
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
        // Restore saved window size or use default
        let savedSize = SettingsManager.shared.windowSize ?? NSSize(width: 1000, height: 600)
        
        // Create window with minimum size
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: savedSize.width, height: savedSize.height),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        
        // Set minimum size
        window.minSize = NSSize(width: 800, height: 400)
        
        // Set window title
        window.title = "PathPane"
        
        // Configure window appearance
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        
        // Keep window in memory after closing to allow reopening via dock
        window.isReleasedWhenClosed = false
        
        super.init(window: window)
        
        // Set window delegate
        window.delegate = self

        // Setup keyboard handlers
        setupKeyHandlers()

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
        self.sidebarView = sidebar

        // Set sidebar width constraint
        let sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: 180)
        sidebarWidthConstraint.isActive = true
        self.sidebarWidthConstraint = sidebarWidthConstraint

        // Create content container
        let contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // Create toolbar
        let toolbarView = createToolbarView()
        toolbarView.translatesAutoresizingMaskIntoConstraints = false

        // Create tab bar
        let tabBar = TabBarView()
        tabBar.delegate = self
        tabBar.translatesAutoresizingMaskIntoConstraints = false

        // Create dual pane container
        let dualPane = DualPaneContainerView()
        dualPane.translatesAutoresizingMaskIntoConstraints = false

        contentContainer.addSubview(toolbarView)
        contentContainer.addSubview(tabBar)
        contentContainer.addSubview(dualPane)

        NSLayoutConstraint.activate([
            toolbarView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            toolbarView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            toolbarView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            toolbarView.heightAnchor.constraint(equalToConstant: 32),

            tabBar.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            tabBar.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 28),

            dualPane.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            dualPane.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            dualPane.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            dualPane.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
        ])

        self.customToolbarView = toolbarView

        self.tabBarView = tabBar
        self.dualPaneContainer = dualPane

        // Create split view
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
        constraint.constant = isSidebarVisible ? 180 : 0
    }
    
    // MARK: - Window Management

    private func createToolbarView() -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.spacing = 4
        stackView.alignment = .centerY
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)

        // Navigation buttons
        let backButton = createToolbarButton(symbol: "chevron.backward", tooltip: "Go Back", action: #selector(goBack))
        let forwardButton = createToolbarButton(symbol: "chevron.forward", tooltip: "Go Forward", action: #selector(goForward))
        let upButton = createToolbarButton(symbol: "chevron.up", tooltip: "Go to Parent Folder", action: #selector(goUp))

        stackView.addArrangedSubview(backButton)
        stackView.addArrangedSubview(forwardButton)
        stackView.addArrangedSubview(upButton)

        // Separator
        let separator1 = createSeparator()
        stackView.addArrangedSubview(separator1)

        // Edit buttons
        let copyButton = createToolbarButton(symbol: "doc.on.doc", tooltip: "Copy", action: #selector(copySelectedItems))
        let cutButton = createToolbarButton(symbol: "scissors", tooltip: "Cut", action: #selector(cutSelectedItems))
        let pasteButton = createToolbarButton(symbol: "doc.on.clipboard", tooltip: "Paste", action: #selector(pasteItems))

        stackView.addArrangedSubview(copyButton)
        stackView.addArrangedSubview(cutButton)
        stackView.addArrangedSubview(pasteButton)

        // Separator
        let separator2 = createSeparator()
        stackView.addArrangedSubview(separator2)

        // View mode buttons
        let iconButton = createToolbarButton(symbol: "square.grid.3x3", tooltip: "Icon View", action: #selector(switchToIconView))
        let listButton = createToolbarButton(symbol: "list.bullet", tooltip: "List View", action: #selector(switchToListView))
        let thumbnailButton = createToolbarButton(symbol: "square.grid.2x2", tooltip: "Thumbnail View", action: #selector(switchToThumbnailView))

        // Store references for toggle behavior
        iconViewButton = iconButton
        listViewButton = listButton
        thumbnailViewButton = thumbnailButton

        // Set initial state based on default view mode
        updateViewModeButtonState()

        stackView.addArrangedSubview(iconButton)
        stackView.addArrangedSubview(listButton)
        stackView.addArrangedSubview(thumbnailButton)

        // Flexible space
        let space = NSView()
        space.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(space)

        // Sidebar and search buttons
        let sidebarButton = createToolbarButton(symbol: "sidebar.left", tooltip: "Toggle Left Sidebar", action: #selector(toggleSidebar))
        let rightSidebarButton = createToolbarButton(symbol: "sidebar.right", tooltip: "Toggle Right Sidebar (Info)", action: #selector(toggleRightSidebar))
        let searchButton = createToolbarButton(symbol: "magnifyingglass", tooltip: "Search", action: #selector(showSearch))

        stackView.addArrangedSubview(sidebarButton)
        stackView.addArrangedSubview(rightSidebarButton)
        stackView.addArrangedSubview(searchButton)

        container.addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            space.widthAnchor.constraint(greaterThanOrEqualToConstant: 20)
        ])

        return container
    }

    private func createToolbarButton(symbol: String, tooltip: String, action: Selector?) -> NSButton {
        let button = NSButton()
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.bezelStyle = .rounded
        button.isBordered = false
        button.wantsLayer = true
        button.toolTip = tooltip
        button.translatesAutoresizingMaskIntoConstraints = false
        if let action = action {
            button.target = self
            button.action = action
        }
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private func updateViewModeButtonState() {
        let currentMode = SettingsManager.shared.viewMode

        // Reset all buttons to unpressed state
        iconViewButton?.layer?.backgroundColor = NSColor.clear.cgColor
        listViewButton?.layer?.backgroundColor = NSColor.clear.cgColor
        thumbnailViewButton?.layer?.backgroundColor = NSColor.clear.cgColor

        // Set the active button to pressed state
        let pressedColor = NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor
        switch currentMode {
        case .icon:
            iconViewButton?.layer?.backgroundColor = pressedColor
        case .list:
            listViewButton?.layer?.backgroundColor = pressedColor
        case .thumbnail:
            thumbnailViewButton?.layer?.backgroundColor = pressedColor
        }
    }

    private func createSeparator() -> NSView {
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return separator
    }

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
        let toolbar = ToolbarBuilder.buildToolbar(delegate: self)
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        self.toolbar = toolbar
    }
    
    // MARK: - Tab Management
    
    private func updateTabBar() {
        guard let tabBarView = tabBarView else { return }
        tabBarView.updateTabs(tabManager.tabs, activeIndex: tabManager.activeTabIndex)
    }
    
    private func updateActiveTab() {
        guard let dualPane = dualPaneContainer,
              let activeTab = tabManager.activeTab else { return }

        // Update tab title
        if let tabBarView = tabBarView {
            let tabViews = tabBarView.subviews.compactMap { $0 as? TabItemView }
            for (index, tabView) in tabViews.enumerated() {
                if index == tabManager.activeTabIndex {
                    tabView.updateTitle(activeTab.directoryState.currentURL.lastPathComponent)
                }
            }
        }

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

        // Update tab bar
        updateTabBar()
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

    @objc func goToFolder(_ sender: Any?) {
        if let fileVC = contentViewController as? ContentViewController {
            fileVC.activatePathBarForEditing()
        }
    }

    @objc func toggleSidebar(_ sender: Any?) {
        isSidebarVisible.toggle()
    }

    @objc func toggleRightSidebar(_ sender: Any?) {
        isRightSidebarVisible.toggle()
        // TODO: Implement right sidebar view
    }

    @objc func showSearch(_ sender: Any?) {
        // Activate search in current content view
        if let contentVC = leftContentViewController {
            contentVC.activateSearch()
        }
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
                self?.updateSidebarSelection()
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
        updateViewModeButtonState()
    }

    @objc func switchToIconView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .icon
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.icon)
        updateViewModeButtonState()
    }

    @objc func switchToThumbnailView(_ sender: Any?) {
        SettingsManager.shared.viewMode = .thumbnail
        let contentVC = activePane == .left ? leftContentViewController : rightContentViewController
        contentVC?.switchToViewMode(.thumbnail)
        updateViewModeButtonState()
    }

    // MARK: - Hidden Files

    @objc func toggleHiddenFiles(_ sender: Any?) {
        tabManager.activeTab?.directoryState.showHiddenFiles.toggle()
        reloadCurrentView()
    }

    // MARK: - Keyboard Handlers

    private func setupKeyHandlers() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.window?.isKeyWindow == true else { return event }
            if event.modifierFlags.contains(.command) && event.keyCode == 13 { // Cmd+W
                // Close current tab or window
                if self.tabManager.tabs.count > 1 {
                    self.closeCurrentTab()
                } else {
                    self.window?.close()
                }
                return nil
            }
            if event.modifierFlags.contains(.command) && event.keyCode == 17 { // Cmd+T
                self.createNewTab()
                return nil
            }
            if event.modifierFlags.contains(.command) && event.keyCode == 37 { // Cmd+L
                self.activateBreadcrumbEditing()
                return nil
            }
            if event.modifierFlags.contains(.command) && event.keyCode == 45 { // Cmd+N
                self.createNewWindow()
                return nil
            }
            return event
        }
    }

    @objc private func createNewWindow() {
        let newWindowController = MainWindowController()
        newWindowController.showWindow()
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
        // Return item for identifier
        guard let identifier = ToolbarItemIdentifier(rawValue: itemIdentifier.rawValue) else {
            return nil
        }

        switch identifier {
        case .back:
            let item = ToolbarBuilder.createToolbarItem(identifier: .back, label: "Back", symbol: "chevron.backward")
            item.target = self
            item.action = #selector(goBack)
            return item
        case .forward:
            let item = ToolbarBuilder.createToolbarItem(identifier: .forward, label: "Forward", symbol: "chevron.forward")
            item.target = self
            item.action = #selector(goForward)
            return item
        case .up:
            let item = ToolbarBuilder.createToolbarItem(identifier: .up, label: "Up", symbol: "chevron.up")
            item.target = self
            item.action = #selector(goUp)
            return item
        case .refresh:
            let item = ToolbarBuilder.createToolbarItem(identifier: .refresh, label: "Refresh", symbol: "arrow.clockwise")
            item.target = self
            item.action = #selector(refresh)
            return item
        case .copy:
            let item = ToolbarBuilder.createToolbarItem(identifier: .copy, label: "Copy", symbol: "doc.on.doc")
            return item
        case .paste:
            let item = ToolbarBuilder.createToolbarItem(identifier: .paste, label: "Paste", symbol: "doc.on.clipboard")
            return item
        case .cut:
            let item = ToolbarBuilder.createToolbarItem(identifier: .cut, label: "Cut", symbol: "scissors")
            return item
        case .listView:
            let item = ToolbarBuilder.createToolbarItem(identifier: .listView, label: "List", symbol: "list.bullet")
            item.target = self
            item.action = #selector(switchToListView)
            return item
        case .iconView:
            let item = ToolbarBuilder.createToolbarItem(identifier: .iconView, label: "Icons", symbol: "square.grid.2x2")
            item.target = self
            item.action = #selector(switchToIconView)
            return item
        case .thumbnailView:
            let item = ToolbarBuilder.createToolbarItem(identifier: .thumbnailView, label: "Thumbnails", symbol: "square.grid.3x3")
            item.target = self
            item.action = #selector(switchToThumbnailView)
            return item
        case .toggleSidebar:
            let item = ToolbarBuilder.createToolbarItem(identifier: .toggleSidebar, label: "Sidebar", symbol: "sidebar.left")
            item.target = self
            item.action = #selector(toggleSidebar)
            return item
        case .search:
            let item = ToolbarBuilder.createToolbarItem(identifier: .search, label: "Search", symbol: "magnifyingglass")
            item.target = self
            item.action = #selector(showSearch)
            return item
        }
    }
    
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            ToolbarItemIdentifier.back.identifier,
            ToolbarItemIdentifier.forward.identifier,
            ToolbarItemIdentifier.up.identifier,
            .space,
            ToolbarItemIdentifier.copy.identifier,
            ToolbarItemIdentifier.cut.identifier,
            ToolbarItemIdentifier.paste.identifier,
            .space,
            ToolbarItemIdentifier.iconView.identifier,
            ToolbarItemIdentifier.listView.identifier,
            ToolbarItemIdentifier.thumbnailView.identifier,
            .flexibleSpace,
            ToolbarItemIdentifier.toggleSidebar.identifier,
            ToolbarItemIdentifier.search.identifier
        ]
    }
    
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
}