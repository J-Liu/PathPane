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
            let oldLeft = split.subviews[0]
            oldLeft.removeFromSuperview()
            split.insertArrangedSubview(paneContainer, at: 0)
        }
    }
    
    /// Set the right pane content
    func setRightPane(_ paneContainer: PaneContainerView) {
        // Remove old container
        rightContainer?.removeFromSuperview()
        
        rightContainer = paneContainer
        
        if let split = splitView {
            // Remove old right view if exists
            if split.subviews.count > 1 {
                split.subviews[1].removeFromSuperview()
            }
            split.addArrangedSubview(paneContainer)
        }
        
        updateLayout()
    }
    
    private func updateLayout() {
        guard let split = splitView, let rightContainer = rightContainer else { return }
        
        rightContainer.isHidden = !isDualPaneMode
        
        if isDualPaneMode {
            // Equal split
            split.setPosition(bounds.width / 2, ofDividerAt: 0)
        }
    }
    
    /// Toggle the divider position for dual pane mode
    func equalizePanes() {
        guard isDualPaneMode, let split = splitView else { return }
        split.setPosition(bounds.width / 2, ofDividerAt: 0)
    }
}