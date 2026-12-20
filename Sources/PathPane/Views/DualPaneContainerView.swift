// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Dual Pane Container View

@MainActor
class DualPaneContainerView: NSView {
    
    // MARK: - Properties
    
    private var splitView: NSSplitView?
    private var leftContainer: PaneContainerView?
    private var rightContainer: PaneContainerView?
    
    var isDualPaneMode: Bool = false {
        didSet {
            updateLayout()
        }
    }
    
    var leftPaneContainer: PaneContainerView? {
        return leftContainer
    }
    
    var rightPaneContainer: PaneContainerView? {
        return rightContainer
    }
    
    // MARK: - Initialization
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }
    
    // MARK: - Setup
    
    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        
        // Create split view
        let split = NSSplitView()
        split.dividerStyle = .thin
        split.isVertical = true
        split.translatesAutoresizingMaskIntoConstraints = false
        
        // Create placeholder views for left and right panes
        // These will be replaced when content is set
        let leftPlaceholder = NSView()
        leftPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        
        let rightPlaceholder = NSView()
        rightPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        rightPlaceholder.isHidden = true
        
        split.addArrangedSubview(leftPlaceholder)
        split.addArrangedSubview(rightPlaceholder)
        
        addSubview(split)
        
        NSLayoutConstraint.activate([
            split.topAnchor.constraint(equalTo: topAnchor),
            split.leadingAnchor.constraint(equalTo: leadingAnchor),
            split.trailingAnchor.constraint(equalTo: trailingAnchor),
            split.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        self.splitView = split
    }
    
    // MARK: - Public Methods
    
    /// Set the left pane content
    func setLeftPane(_ paneContainer: PaneContainerView) {
        // Remove old container
        leftContainer?.removeFromSuperview()

        leftContainer = paneContainer

        if let split = splitView {
            if split.subviews.isEmpty {
                split.addArrangedSubview(paneContainer)
            } else {
                let oldLeft = split.subviews[0]
                oldLeft.removeFromSuperview()
                split.insertArrangedSubview(paneContainer, at: 0)
            }
        } else {
        }
    }
    
    /// Set the right pane content
    func setRightPane(_ paneContainer: PaneContainerView?) {
        // Remove old container
        rightContainer?.removeFromSuperview()

        rightContainer = paneContainer

        if let pane = paneContainer, let split = splitView {
            // Remove old right view if exists
            if split.subviews.count > 1 {
                split.subviews[1].removeFromSuperview()
            }
            split.addArrangedSubview(pane)
        }

        updateLayout()
    }

    override func layout() {
        super.layout()
        // Update divider position after layout when in dual-pane mode
        if isDualPaneMode, bounds.width > 0, rightContainer != nil {
            let position = bounds.width / 2
            // Delay to next run loop to avoid conflict with Auto Layout
            DispatchQueue.main.async { [weak self] in
                self?.splitView?.setPosition(position, ofDividerAt: 0)
            }
        }
    }

    private func updateLayout() {
        guard let split = splitView else { return }

        if let right = rightContainer {
            right.isHidden = !isDualPaneMode
        }

        if isDualPaneMode, rightContainer != nil, bounds.width > 0 {
            // Equal split
            let position = bounds.width / 2
            split.setPosition(position, ofDividerAt: 0)
        }
    }
    
    /// Toggle the divider position for dual pane mode
    func equalizePanes() {
        guard isDualPaneMode, let split = splitView else { return }
        split.setPosition(bounds.width / 2, ofDividerAt: 0)
    }
}