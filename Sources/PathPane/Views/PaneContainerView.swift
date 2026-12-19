// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Notification

extension Notification.Name {
    static let paneDidBecomeActive = Notification.Name("PaneDidBecomeActive")
}

// MARK: - Pane Container View

/// A container view that holds a content view controller's view, path bar, and status bar.
/// Each pane in dual-pane mode has its own independent container.
@MainActor
class PaneContainerView: NSView {
    
    // MARK: - Properties
    
    private(set) var contentViewController: ContentViewController?
    private(set) var pathBarView: PathBarView?
    private(set) var statusBarView: StatusBarView?
    
    /// The directory state for this pane
    var directoryState: DirectoryState? {
        return contentViewController?.directoryState
    }
    
    /// Whether this pane is the active pane
    var isActive: Bool = false {
        didSet {
            updateActiveState()
        }
    }
    
    // MARK: - UI Elements
    
    private let mainContentView: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    // MARK: - Initialization
    
    init(contentViewController: ContentViewController) {
        self.contentViewController = contentViewController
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
        
        // Create path bar
        let pathBar = PathBarView()
        pathBar.translatesAutoresizingMaskIntoConstraints = false
        pathBar.directoryState = contentViewController?.directoryState
        // Handle path click by navigating this pane's directory state
        pathBar.onPathClick = { [weak self] url in
            self?.navigateTo(url: url)
        }
        self.pathBarView = pathBar
        
        // Create status bar
        let statusBar = StatusBarView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        self.statusBarView = statusBar
        
        // Add subviews
        addSubview(mainContentView)
        addSubview(pathBar)
        addSubview(statusBar)
        
        // Add content view controller's view
        if let contentVC = contentViewController {
            mainContentView.addSubview(contentVC.view)
            contentVC.view.frame = mainContentView.bounds
            contentVC.view.autoresizingMask = [.width, .height]
        }
        
        setupConstraints()
        setupNotifications()
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            // Main content view (top to path bar)
            mainContentView.topAnchor.constraint(equalTo: topAnchor),
            mainContentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainContentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainContentView.bottomAnchor.constraint(equalTo: pathBarView!.topAnchor),
            
            // Path bar (between content and status bar)
            pathBarView!.leadingAnchor.constraint(equalTo: leadingAnchor),
            pathBarView!.trailingAnchor.constraint(equalTo: trailingAnchor),
            pathBarView!.bottomAnchor.constraint(equalTo: statusBarView!.topAnchor),
            pathBarView!.heightAnchor.constraint(equalToConstant: 28),
            
            // Status bar (at bottom)
            statusBarView!.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusBarView!.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusBarView!.bottomAnchor.constraint(equalTo: bottomAnchor),
            statusBarView!.heightAnchor.constraint(equalToConstant: 28)
        ])
    }
    
    // MARK: - Notifications
    
    private func setupNotifications() {
        guard let dirState = directoryState else { return }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: dirState
        )
    }
    
    @objc private func handleItemsDidChange() {
        guard let dirState = directoryState else { return }
        statusBarView?.itemCount = dirState.items.count
    }
    
    // MARK: - Mouse Events
    
    override func mouseDown(with event: NSEvent) {
        // Notify that this pane became active
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: self)
        super.mouseDown(with: event)
    }
    
    // MARK: - Active State
    
    private var activeBorderView: NSView?
    
    private func updateActiveState() {
        // Create border view if needed
        if activeBorderView == nil {
            let border = NSView()
            border.translatesAutoresizingMaskIntoConstraints = false
            border.wantsLayer = true
            border.layer?.borderWidth = 2
            border.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.5).cgColor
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
        }
        
        // Update border visibility
        activeBorderView?.isHidden = !isActive
        
        // Update border color based on active state
        if isActive {
            activeBorderView?.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        }
    }
    
    // MARK: - Navigation
    
    /// Navigate to a URL in this pane
    func navigateTo(url: URL) {
        directoryState?.load(url: url)
    }
    
    // MARK: - Public Methods
    
    /// Update the status bar item count
    func updateItemCount(_ count: Int) {
        statusBarView?.itemCount = count
    }
    
    /// Update the status bar selected count
    func updateSelectedCount(_ count: Int) {
        statusBarView?.selectedCount = count
    }
    
    /// Update the status bar status text
    func updateStatusText(_ text: String?) {
        statusBarView?.statusText = text
    }
    
    /// Reload the content view
    func reloadContent() {
        contentViewController?.reloadCurrentView()
    }
    
    /// Get selected items from content view
    func getSelectedItems() -> [FileItem] {
        return contentViewController?.getSelectedItems() ?? []
    }
    
    /// Clear selection in content view
    func clearSelection() {
        contentViewController?.clearSelection()
    }
    
    /// Select all in content view
    func selectAll() {
        contentViewController?.selectAll()
    }
    
    /// Update path bar with current directory state
    func updatePathBar() {
        pathBarView?.directoryState = contentViewController?.directoryState
    }
}