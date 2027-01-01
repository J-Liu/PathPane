// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Notification

extension Notification.Name {
    static let paneDidBecomeActive = Notification.Name("PaneDidBecomeActive")
}

// MARK: - Pane Container View

/// A container view that holds a content view controller's view, path bar, and status bar.
/// Each pane in dual-pane mode has its own independent container with optional tab support.
@MainActor
class PaneContainerView: NSView {
    
    // MARK: - Properties
    
    var tabManager: TabManager
    var contentViewController: ContentViewController?
    private(set) var tabBarView: TabBarView?

    /// Number of tabs in this pane
    var tabCount: Int {
        return tabManager.tabs.count
    }

    /// Index of the active tab
    var activeTabIndex: Int {
        return tabManager.activeTabIndex
    }
    private(set) var pathBarView: PathBarView?
    private(set) var statusBarView: StatusBarView?
    
    /// The directory state for the active tab
    var directoryState: DirectoryState? {
        return tabManager.activeTab?.directoryState
    }
    
    /// Whether this pane is the active pane
    var isActive: Bool = false {
        didSet {
            updateActiveState()
        }
    }
    
    /// Whether this pane is connected to a remote file system
    var isRemote: Bool = false {
        didSet {
            updateRemoteBackground()
        }
    }
    
    /// Background color for remote panes (light mode)
    static let remoteBackgroundColorLight = NSColor(red: 1.0, green: 0.98, blue: 0.9, alpha: 1.0)  // Light yellow
    
    /// Background color for remote panes (dark mode)
    static let remoteBackgroundColorDark = NSColor(red: 0.25, green: 0.2, blue: 0.15, alpha: 1.0)  // Dark brown
    
    /// Get background color based on appearance
    static func remoteBackgroundColor(for appearance: NSAppearance) -> NSColor {
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return remoteBackgroundColorDark
        } else {
            return remoteBackgroundColorLight
        }
    }
    
    /// Get background color based on current appearance
    private var remoteBackgroundColor: NSColor {
        Self.remoteBackgroundColor(for: effectiveAppearance)
    }

    // MARK: - UI Elements

    private let mainContentView: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    /// Background view for remote pane styling
    private var remoteBackgroundView: NSView?

    private var tabBarHeightConstraint: NSLayoutConstraint?

    // MARK: - Initialization

    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser, provider: FileSystemProvider? = nil) {
        self.tabManager = TabManager(url: initialURL, provider: provider)
        super.init(frame: .zero)
        setupView()
        setupActiveTab()
    }

    /// Initialize with an existing tab manager (for single-pane mode with external content management)
    init(tabManager: TabManager) {
        self.tabManager = tabManager
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    
    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        
        // Create and add remote background view first (at bottom of view hierarchy)
        let remoteBg = NSView()
        remoteBg.translatesAutoresizingMaskIntoConstraints = false
        remoteBg.wantsLayer = true
        remoteBg.layer?.backgroundColor = Self.remoteBackgroundColorLight.cgColor
        remoteBg.isHidden = true
        addSubview(remoteBg)
        
        NSLayoutConstraint.activate([
            remoteBg.topAnchor.constraint(equalTo: topAnchor),
            remoteBg.leadingAnchor.constraint(equalTo: leadingAnchor),
            remoteBg.trailingAnchor.constraint(equalTo: trailingAnchor),
            remoteBg.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        self.remoteBackgroundView = remoteBg
        
        // Create tab bar (hidden by default, shows when multiple tabs)
        let tabBar = TabBarView()
        tabBar.delegate = self
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.isHidden = true
        self.tabBarView = tabBar
        
        // Create path bar
        let pathBar = PathBarView()
        pathBar.translatesAutoresizingMaskIntoConstraints = false
        pathBar.onPathClick = { [weak self] url in
            self?.navigateTo(url: url)
        }
        self.pathBarView = pathBar
        
        // Create status bar
        let statusBar = StatusBarView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        self.statusBarView = statusBar
        
        // Add subviews
        addSubview(tabBar)
        addSubview(mainContentView)
        addSubview(pathBar)
        addSubview(statusBar)
        
        // Tab bar height constraint - 0 when hidden
        let tabBarHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        tabBarHeight.isActive = true
        self.tabBarHeightConstraint = tabBarHeight
        
        NSLayoutConstraint.activate([
            // Tab bar at top
            tabBar.topAnchor.constraint(equalTo: topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),

            // Main content view
            mainContentView.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            mainContentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainContentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainContentView.bottomAnchor.constraint(equalTo: pathBar.topAnchor),

            // Path bar
            pathBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            pathBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            pathBar.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            pathBar.heightAnchor.constraint(equalToConstant: 28),

            // Status bar
            statusBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Pre-create active border view (hidden by default)
        let border = NSView()
        border.translatesAutoresizingMaskIntoConstraints = false
        border.wantsLayer = true
        border.layer?.borderWidth = 2
        border.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        border.layer?.cornerRadius = 4
        border.isHidden = true
        addSubview(border)

        NSLayoutConstraint.activate([
            border.topAnchor.constraint(equalTo: topAnchor),
            border.leadingAnchor.constraint(equalTo: leadingAnchor),
            border.trailingAnchor.constraint(equalTo: trailingAnchor),
            border.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        activeBorderView = border

        setupNotifications()
    }
    
    private func setupActiveTab() {
        guard let activeTab = tabManager.activeTab else { return }

        // Create content view controller for active tab
        let contentVC = ContentViewController(directoryState: activeTab.directoryState)
        self.contentViewController = contentVC

        // Add content view
        mainContentView.subviews.forEach { $0.removeFromSuperview() }
        mainContentView.addSubview(contentVC.view)
        contentVC.view.frame = mainContentView.bounds
        contentVC.view.autoresizingMask = [.width, .height]

        // Update path bar
        pathBarView?.directoryState = activeTab.directoryState

        // Update tab bar
        updateTabBar()
        
        // Update disk space
        updateDiskSpace(for: activeTab.directoryState.currentURL)
    }
    
    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: nil
        )
    }
    
    // MARK: - Active State

    private var activeBorderView: NSView?

    private func updateActiveState() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        activeBorderView?.isHidden = !isActive
        CATransaction.commit()
    }
    
    private func updateRemoteBackground() {
        remoteBackgroundView?.isHidden = !isRemote
        remoteBackgroundView?.layer?.backgroundColor = remoteBackgroundColor.cgColor
    }
    
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Update remote background color when appearance changes
        if isRemote {
            updateRemoteBackground()
        }
    }
    
    // MARK: - Tab Management

    func updateTabBar() {
        guard let tabBar = tabBarView else { return }

        let showTabBar = tabManager.tabs.count > 1
        tabBar.updateTabs(tabManager.tabs, activeIndex: tabManager.activeTabIndex)
        tabBar.isHidden = !showTabBar
        tabBarHeightConstraint?.constant = showTabBar ? 25 : 0
    }
    
    /// Create a new tab in this pane
    func createNewTab(url: URL? = nil) {
        let currentURL = directoryState?.currentURL
        let tabURL = url ?? SettingsManager.shared.newTabURL(currentURL: currentURL)
        tabManager.createNewTab(url: tabURL)
        switchToActiveTab()
        updateTabBar()
    }
    
    /// Close a tab in this pane
    func closeTab(at index: Int) {
        guard tabManager.tabs.count > 1 else { return }
        tabManager.closeTab(at: index)
        switchToActiveTab()
        updateTabBar()
    }
    
    /// Switch to a specific tab
    func selectTab(at index: Int) {
        tabManager.switchToTab(at: index)
        switchToActiveTab()
        updateTabBar()
    }
    
    /// Switch to next tab
    func selectNextTab() {
        tabManager.nextTab()
        switchToActiveTab()
        updateTabBar()
    }
    
    /// Switch to previous tab
    func selectPreviousTab() {
        tabManager.previousTab()
        switchToActiveTab()
        updateTabBar()
    }

    func switchToActiveTab() {
        guard let activeTab = tabManager.activeTab else { return }

        // Check if we need a new content view controller
        let needsNewController = contentViewController == nil
            || contentViewController?.directoryState !== activeTab.directoryState


        if needsNewController {
            let contentVC = ContentViewController(directoryState: activeTab.directoryState)
            self.contentViewController = contentVC

            mainContentView.subviews.forEach { $0.removeFromSuperview() }
            mainContentView.addSubview(contentVC.view)
            contentVC.view.frame = mainContentView.bounds
            contentVC.view.autoresizingMask = [.width, .height]
        } else {
            // Same directory state, but still need to refresh view (e.g., empty state)
            contentViewController?.reloadCurrentView()
        }

        // Update path bar
        pathBarView?.directoryState = activeTab.directoryState
        
        // Update status bar with current item count
        statusBarView?.itemCount = activeTab.directoryState.items.count
        updateDiskSpace(for: activeTab.directoryState.currentURL)
    }
    
    // MARK: - Notifications
    
    @objc private func handleItemsDidChange(_ notification: Notification) {
        guard let dirState = notification.object as? DirectoryState,
              dirState === tabManager.activeTab?.directoryState else { return }
        statusBarView?.itemCount = dirState.items.count
        updateDiskSpace(for: dirState.currentURL)
    }
    
    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: self)
        super.mouseDown(with: event)
    }
    
    // MARK: Navigation
    
    func navigateTo(url: URL) {
        directoryState?.load(url: url)
    }
    
    // MARK: - Public Methods

    /// Set an external content view controller (used in single-pane mode)
    func setContentViewController(_ contentVC: ContentViewController) {
        self.contentViewController = contentVC

        // Add content view
        mainContentView.subviews.forEach { $0.removeFromSuperview() }
        mainContentView.addSubview(contentVC.view)
        contentVC.view.frame = mainContentView.bounds
        contentVC.view.autoresizingMask = [.width, .height]

        // Update path bar
        pathBarView?.directoryState = contentVC.directoryState
    }

    func updateItemCount(_ count: Int) {
        statusBarView?.itemCount = count
    }
    
    func updateSelectedCount(_ count: Int) {
        statusBarView?.selectedCount = count
    }
    
    func updateStatusText(_ text: String?) {
        statusBarView?.statusText = text
    }
    
    func updateDiskSpace(for url: URL) {
        do {
            let attributes = try FileManager.default.attributesOfFileSystem(forPath: url.path)
            if let totalSize = attributes[.systemSize] as? Int64,
               let availableSize = attributes[.systemFreeSize] as? Int64 {
                let usedSize = totalSize - availableSize
                statusBarView?.totalSpace = totalSize
                statusBarView?.usedSpace = usedSize
            }
        } catch {
            // Failed to get disk space, clear the display
            statusBarView?.totalSpace = 0
            statusBarView?.usedSpace = 0
        }
    }
    
    func reloadContent() {
        contentViewController?.reloadCurrentView()
    }
    
    func getSelectedItems() -> [FileItem] {
        return contentViewController?.getSelectedItems() ?? []
    }
    
    func clearSelection() {
        contentViewController?.clearSelection()
    }
    
    func selectAll() {
        contentViewController?.selectAll()
    }
    
    func updatePathBar() {
        pathBarView?.directoryState = contentViewController?.directoryState
    }
}

// MARK: - TabBarViewDelegate

extension PaneContainerView: TabBarViewDelegate {
    
    func tabBarViewDidRequestNewTab() {
        createNewTab()
    }
    
    func tabBarView(_ view: TabBarView, didSelectTabAt index: Int) {
        selectTab(at: index)
    }
    
    func tabBarView(_ view: TabBarView, didRequestCloseTabAt index: Int) {
        closeTab(at: index)
    }
    
    func tabBarView(_ view: TabBarView, didReorderTabsFrom oldIndex: Int, to newIndex: Int) {
        tabManager.moveTab(from: oldIndex, to: newIndex)
        updateTabBar()
    }
    
    func tabBarView(_ view: TabBarView, didDragTabOut index: Int) {
        // This is handled by MainWindowController when it's the delegate
        // For embedded tab bars, we need to notify the parent
        // The parent window controller should handle this
    }
}

// MARK: - Remote Pane Container View

/// A pane container for remote file system connections.
/// Inherits from PaneContainerView and adds remote-specific styling and behavior.
@MainActor
class RemotePaneContainerView: PaneContainerView {
    
    // MARK: - Properties
    
    /// The file system provider for this remote pane
    private(set) var fileSystemProvider: FileSystemProvider?
    
    /// Connection configuration
    var connectionConfig: FileSystemConnectionConfig?
    
    /// Keep-alive task
    private var keepAliveTask: Task<Void, Never>?
    
    /// Keep-alive interval in seconds
    private let keepAliveInterval: TimeInterval = 30
    
    // MARK: - Initialization
    
    /// Initialize with a remote file system provider
    init(provider: FileSystemProvider) {
        self.fileSystemProvider = provider
        let rootURL = provider.rootURL
        super.init(initialURL: rootURL, provider: provider)
        
        // Mark as remote
        isRemote = true
    }
    
    /// Initialize with a remote file system provider and specific initial URL
    init(provider: FileSystemProvider, initialURL: URL) {
        self.fileSystemProvider = provider
        super.init(initialURL: initialURL, provider: provider)
        
        // Mark as remote
        isRemote = true
    }
    
    /// Initialize with connection configuration (not yet connected)
    init(config: FileSystemConnectionConfig) {
        self.connectionConfig = config
        // Use home directory as placeholder until connected
        super.init(initialURL: FileManager.default.homeDirectoryForCurrentUser)
        
        // Mark as remote
        isRemote = true
    }
    
    /// Initialize empty (placeholder for future connection)
    init() {
        super.init(initialURL: FileManager.default.homeDirectoryForCurrentUser)
        isRemote = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Connection
    
    /// Connect to the remote file system
    func connect() async throws {
        // If we have config but no provider, get from ConnectionManager
        if let config = connectionConfig, fileSystemProvider == nil {
            fileSystemProvider = try ConnectionManager.shared.getProvider(for: config)
        }
        
        guard let provider = fileSystemProvider else {
            throw FileSystemProviderError.notConnected
        }
        
        try await provider.connect()
        
        // Load root directory after connection
        if let dirState = directoryState {
            dirState.load(url: provider.rootURL)
        }
        
        // Start keep-alive
        startKeepAlive()
    }
    
    /// Disconnect from the remote file system
    func disconnect() async {
        stopKeepAlive()
        await fileSystemProvider?.disconnect()
        fileSystemProvider = nil
    }

    /// Create a new tab in this remote pane, preserving the connection
    override func createNewTab(url: URL? = nil) {
        let currentURL = directoryState?.currentURL ?? fileSystemProvider?.rootURL
        let tabURL = url ?? currentURL ?? FileManager.default.homeDirectoryForCurrentUser
        
        // Create tab with config so it gets its own connection reference
        if let config = connectionConfig {
            tabManager.createNewTab(url: tabURL, config: config)
        } else {
            tabManager.createNewTab(url: tabURL, provider: fileSystemProvider)
        }
        switchToActiveTab()
        updateTabBar()
    }

    /// Show disconnected state with visual indicator
    func showDisconnectedState() {
        isDisconnected = true
        stopKeepAlive()
        
        // Get current path before disconnect
        let currentPath = directoryState?.currentURL.path ?? contentViewController?.directoryState.currentURL.path ?? "/"
        
        // Clear the content view and show disconnected indicator
        if let contentVC = contentViewController {
            contentVC.showDisconnectedOverlay(lastPath: currentPath)
        }
        
        // Update status bar
        statusBarView?.statusText = "Disconnected"
    }
    
    /// Whether the connection is currently disconnected
    private(set) var isDisconnected: Bool = false
    
    /// Set the file system provider after initialization
    func setProvider(_ provider: FileSystemProvider) {
        self.fileSystemProvider = provider
        // Create new directory state with the provider
        // This would require a method to replace the provider in DirectoryState
    }
    
    /// Load a specific path (used for SMB reconnection to share-internal path)
    func loadPath(_ path: String) {
        guard fileSystemProvider != nil else { return }
        let url = URL(fileURLWithPath: path)
        directoryState?.load(url: url)
    }
    
    // MARK: - Keep Alive
    
    private func startKeepAlive() {
        keepAliveTask?.cancel()
        
        keepAliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.keepAliveInterval ?? 30))
                
                guard let self = self, !Task.isCancelled else { break }
                
                if let provider = self.fileSystemProvider {
                    do {
                        let alive = try await provider.keepAlive()
                        if !alive {
                            // Try to reconnect
                            if await !self.attemptReconnect() {
                                await MainActor.run {
                                    self.showDisconnectedState()
                                }
                                break
                            }
                        }
                    } catch {
                        // Try to reconnect
                        if await !self.attemptReconnect() {
                            await MainActor.run {
                                self.showDisconnectedState()
                            }
                            break
                        }
                    }
                }
            }
        }
    }
    
    private func stopKeepAlive() {
        keepAliveTask?.cancel()
        keepAliveTask = nil
    }
    
    // MARK: - Reconnection
    
    /// Attempt to reconnect with exponential backoff
    /// Returns true if reconnection succeeded
    private func attemptReconnect() async -> Bool {
        let maxAttempts = 3
        var delay: TimeInterval = 1
        
        // Save current path before reconnection
        let currentPath = await MainActor.run {
            self.directoryState?.currentURL.path
        }
        
        for _ in 1...maxAttempts {
            if Task.isCancelled { return false }
            
            do {
                // Disconnect first
                await fileSystemProvider?.disconnect()
                
                // Try to reconnect
                try await fileSystemProvider?.connect()
                
                // Reconnection succeeded, restore state
                await MainActor.run {
                    self.isDisconnected = false
                    // Restore to previous path if possible
                    if let path = currentPath {
                        let restoreURL = URL(fileURLWithPath: path)
                        self.directoryState?.load(url: restoreURL)
                    }
                    self.statusBarView?.statusText = nil
                }
                
                return true
            } catch {
                // Wait before next attempt
                try? await Task.sleep(for: .seconds(delay))
                delay *= 2  // Exponential backoff: 1s, 2s, 4s
            }
        }
        
        return false
    }
}