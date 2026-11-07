// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Content View Controller

class ContentViewController: NSViewController {
    
    // MARK: - Properties

    let directoryState: DirectoryState
    private let settings = SettingsManager.shared

    var fileListViewController: FileListViewController?
    private var iconGridViewController: IconGridViewController?
    private var thumbnailGridViewController: ThumbnailGridViewController?

    private var currentViewMode: ViewMode = .list
    private var usesCustomViewMode: Bool = false
    
    // MARK: - UI Elements

    private lazy var breadcrumbView: BreadcrumbView = {
        let view = BreadcrumbView()
        view.currentURL = directoryState.currentURL
        return view
    }()

    private var containerView: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    // MARK: - Initialization
    
    init(directoryState: DirectoryState) {
        self.directoryState = directoryState
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Lifecycle
    
    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        setupSubviews()
        setupConstraints()

        // Check if directory has custom view mode
        let currentPath = directoryState.currentURL.path
        if let customMode = settings.viewMode(for: currentPath) {
            currentViewMode = customMode
            usesCustomViewMode = true
        } else {
            currentViewMode = settings.viewMode
            usesCustomViewMode = false
        }
        switchToViewMode(currentViewMode)

        // Observe directory changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: directoryState
        )

        // Observe directory URL changes to load custom view mode
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryURLDidChange),
            name: .directoryStateURLDidChange,
            object: directoryState
        )

        // Observe global view mode changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(globalViewModeDidChange),
            name: .globalViewModeDidChange,
            object: nil
        )
    }
    
    // MARK: - Setup

    private func setupSubviews() {
        // Add breadcrumb view
        view.addSubview(breadcrumbView)
        breadcrumbView.translatesAutoresizingMaskIntoConstraints = false
        breadcrumbView.onBreadcrumbClick = { [weak self] url in
            self?.navigateToURL(url)
        }
        breadcrumbView.onPathSubmit = { [weak self] url in
            self?.navigateToURL(url)
        }

        // Add container for file views
        view.addSubview(containerView)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            breadcrumbView.topAnchor.constraint(equalTo: view.topAnchor),
            breadcrumbView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            breadcrumbView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            containerView.topAnchor.constraint(equalTo: breadcrumbView.bottomAnchor),
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    // MARK: - View Mode Switching

    func switchToViewMode(_ mode: ViewMode) {
        currentViewMode = mode

        // Save custom view mode if different from global default
        let currentPath = directoryState.currentURL.path
        if mode != settings.viewMode {
            settings.setViewMode(mode, for: currentPath)
            usesCustomViewMode = true
        } else if usesCustomViewMode {
            // User switched back to default, remove custom setting
            settings.removeViewMode(for: currentPath)
            usesCustomViewMode = false
        }

        // Remove current view
        containerView.subviews.forEach { $0.removeFromSuperview() }
        children.forEach { $0.removeFromParent() }

        // Create and add appropriate view controller
        switch mode {
        case .list:
            let listVC = FileListViewController(directoryState: directoryState)
            addChild(listVC)
            containerView.addSubview(listVC.view)
            listVC.view.frame = containerView.bounds
            listVC.view.autoresizingMask = [.width, .height]
            self.fileListViewController = listVC

        case .icon:
            let iconVC = IconGridViewController(directoryState: directoryState)
            addChild(iconVC)
            containerView.addSubview(iconVC.view)
            iconVC.view.frame = containerView.bounds
            iconVC.view.autoresizingMask = [.width, .height]
            self.iconGridViewController = iconVC

        case .thumbnail:
            let thumbnailVC = ThumbnailGridViewController(directoryState: directoryState)
            addChild(thumbnailVC)
            containerView.addSubview(thumbnailVC.view)
            thumbnailVC.view.frame = containerView.bounds
            thumbnailVC.view.autoresizingMask = [.width, .height]
            self.thumbnailGridViewController = thumbnailVC
        }
    }
    
    // MARK: - Public Methods

    func updatePathBar() {
        breadcrumbView.currentURL = directoryState.currentURL
    }

    func activatePathBarForEditing() {
        breadcrumbView.activateForEditing()
    }

    func activateSearch() {
        // TODO: Implement search functionality
        // For now, focus on breadcrumb path editing as fallback
        breadcrumbView.activateForEditing()
    }

    // MARK: - Notification Handlers

    @objc private func directoryURLDidChange() {
        // Directory changed, check if it has custom view mode
        let currentPath = directoryState.currentURL.path
        if let customMode = settings.viewMode(for: currentPath) {
            currentViewMode = customMode
            usesCustomViewMode = true
        } else {
            currentViewMode = settings.viewMode
            usesCustomViewMode = false
        }
        switchToViewMode(currentViewMode)
        updatePathBar()
    }

    @objc private func globalViewModeDidChange() {
        // Global view mode changed, update if we're using the default
        if !usesCustomViewMode {
            currentViewMode = settings.viewMode
            switchToViewMode(currentViewMode)
        }
    }

    // MARK: - Navigation

    private func navigateToURL(_ url: URL) {
        directoryState.load(url: url) { [weak self] result in
            DispatchQueue.main.async {
                self?.updatePathBar()
                self?.reloadCurrentView()
            }
        }
    }

    @objc private func directoryItemsDidChange() {
        updatePathBar()
        reloadCurrentView()
    }
    
    func reloadCurrentView() {
        switch currentViewMode {
        case .list:
            fileListViewController?.reloadData()
        case .icon:
            iconGridViewController?.reloadData()
        case .thumbnail:
            thumbnailGridViewController?.reloadData()
        }
    }

    func activateBreadcrumbEditing() {
        breadcrumbView.activateForEditing()
    }
}