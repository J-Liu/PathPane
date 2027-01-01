// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Tab Bar View

@MainActor
class TabBarView: NSView {

    // MARK: - Properties

    weak var delegate: TabBarViewDelegate?
    private var tabViews: [TabItemView] = []
    
    /// Dragging state
    private var draggedTabView: TabItemView?
    private var dragStartPoint: CGPoint?
    private var isDraggingOutOfBar: Bool = false
    private var dragPlaceholderView: NSView?
    
    /// Threshold for detecting drag out of tab bar
    private let dragOutThreshold: CGFloat = 30

    // MARK: - UI Elements

    private lazy var stackView: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.distribution = .fill
        return stack
    }()

    private lazy var newTabButton: NSButton = {
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Tab")
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(createNewTab)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.toolTip = "New Tab (⌘T)"

        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true

        return button
    }()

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
        addSubview(stackView)
        addSubview(newTabButton)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),

            newTabButton.leadingAnchor.constraint(equalTo: stackView.trailingAnchor, constant: 4),
            newTabButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            newTabButton.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4)
        ])
        
        // Enable dragging
        registerForDraggedTypes([.string])
    }

    // MARK: - Tab Management

    func updateTabs(_ tabs: [Tab], activeIndex: Int) {
        // Remove existing views
        tabViews.forEach { $0.removeFromSuperview() }
        tabViews.removeAll()

        // Create new tab views
        for (index, tab) in tabs.enumerated() {
            let tabView = TabItemView(title: tab.directoryState.currentURL.lastPathComponent, index: index)
            tabView.isActive = index == activeIndex
            tabView.delegate = self
            tabView.directoryState = tab.directoryState
            tabView.connectionConfig = tab.connectionConfig
            tabViews.append(tabView)
            stackView.addArrangedSubview(tabView)
        }
    }
    
    /// Update tab indices after reordering
    func updateTabIndices() {
        for (index, tabView) in tabViews.enumerated() {
            tabView.index = index
        }
    }

    // MARK: - Actions

    @objc private func createNewTab() {
        delegate?.tabBarViewDidRequestNewTab()
    }
    
    // MARK: - Drag and Drop
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let tabView = sender.draggingSource as? TabItemView,
              tabViews.contains(tabView) else {
            return []
        }
        return .move
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let draggedView = sender.draggingSource as? TabItemView,
              tabViews.contains(draggedView) else {
            return []
        }
        
        let point = convert(sender.draggingLocation, from: nil)
        
        // Check if dragging out of tab bar
        if point.y < -dragOutThreshold || point.y > bounds.height + dragOutThreshold {
            if !isDraggingOutOfBar {
                isDraggingOutOfBar = true
                // Notify delegate about potential tab tear-off
                delegate?.tabBarView(self, didDragTabOut: draggedView.index)
            }
            return .move
        } else {
            isDraggingOutOfBar = false
        }
        
        // Find target position
        var targetIndex = tabViews.count - 1
        for (index, tabView) in tabViews.enumerated() {
            if point.x < tabView.frame.midX {
                targetIndex = index
                break
            }
        }
        
        // Reorder if needed
        let currentIndex = tabViews.firstIndex(of: draggedView) ?? 0
        if currentIndex != targetIndex {
            tabViews.remove(at: currentIndex)
            tabViews.insert(draggedView, at: targetIndex)
            
            // Update stack view
            stackView.removeArrangedSubview(draggedView)
            stackView.insertArrangedSubview(draggedView, at: targetIndex)
            
            // Update indices
            updateTabIndices()
            
            // Notify delegate
            delegate?.tabBarView(self, didReorderTabsFrom: currentIndex, to: targetIndex)
        }
        
        return .move
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDraggingOutOfBar = false
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDraggingOutOfBar = false
        return true
    }
    
    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        isDraggingOutOfBar = false
    }
}

// MARK: - TabItemViewDelegate

extension TabBarView: TabItemViewDelegate {
    func tabItemView(_ view: TabItemView, didSelectAt index: Int) {
        delegate?.tabBarView(self, didSelectTabAt: index)
    }

    func tabItemView(_ view: TabItemView, didRequestCloseAt index: Int) {
        delegate?.tabBarView(self, didRequestCloseTabAt: index)
    }
    
    func tabItemViewDidBeginDragging(_ view: TabItemView) {
        draggedTabView = view
        dragStartPoint = view.convert(view.bounds.origin, to: self)
    }
}

// MARK: - Tab Item View

class TabItemView: NSView {

    // MARK: - Properties

    weak var delegate: TabItemViewDelegate?
    var index: Int  // Made mutable for reordering
    var isActive: Bool = false {
        didSet {
            updateAppearance()
        }
    }

    private var isHovered: Bool = false
    
    /// Connection configuration for tear-off
    var connectionConfig: FileSystemConnectionConfig?

    var directoryState: DirectoryState? {
        didSet {
            // Remove old observer
            if let oldState = oldValue {
                NotificationCenter.default.removeObserver(self, name: .directoryStateURLDidChange, object: oldState)
            }
            // Add new observer
            if let newState = directoryState {
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(urlDidChange),
                    name: .directoryStateURLDidChange,
                    object: newState
                )
            }
        }
    }

    private var title: String
    
    /// Dragging state
    private var isDragging: Bool = false
    private var mouseDownPoint: CGPoint = .zero

    // MARK: - UI Elements

    private lazy var titleLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 10)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        return label
    }()

    private lazy var closeButton: NSButton = {
        let button = NSButton()
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        button.image?.size = NSSize(width: 10, height: 10)
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(closeTab)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.toolTip = "Close Tab (⌘W)"

        button.widthAnchor.constraint(equalToConstant: 16).isActive = true
        button.heightAnchor.constraint(equalToConstant: 16).isActive = true

        return button
    }()

    private lazy var containerStack: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    // MARK: - Initialization

    init(title: String, index: Int) {
        self.title = title
        self.index = index
        super.init(frame: .zero)

        setupView()
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 6

        titleLabel.stringValue = title
        containerStack.addArrangedSubview(closeButton)
        containerStack.addArrangedSubview(titleLabel)

        addSubview(containerStack)

        NSLayoutConstraint.activate([
            containerStack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            containerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            containerStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            containerStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            widthAnchor.constraint(lessThanOrEqualToConstant: 180)
        ])
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        delegate?.tabItemView(self, didSelectAt: index)
    }
    
    override func mouseDragged(with event: NSEvent) {
        let currentPoint = event.locationInWindow
        let distance = hypot(currentPoint.x - mouseDownPoint.x, currentPoint.y - mouseDownPoint.y)
        
        // Start dragging after moving 5 points
        if !isDragging && distance > 5 {
            startDragging()
        }
    }
    
    override func mouseUp(with event: NSEvent) {
        if isDragging {
            endDragging()
        }
        isDragging = false
    }
    
    private func startDragging() {
        isDragging = true
        delegate?.tabItemViewDidBeginDragging(self)
        
        // Create dragging pasteboard
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString("tab", forType: .string)
        
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        draggingItem.setDraggingFrame(bounds, contents: snapshot())
        
        beginDraggingSession(with: [draggingItem], event: NSApp.currentEvent!, source: self)
    }
    
    private func endDragging() {
        // Called when drag ends
    }
    
    /// Take a snapshot of the tab for dragging
    private func snapshot() -> NSImage {
        let bitmapRep = bitmapImageRepForCachingDisplay(in: bounds)!
        cacheDisplay(in: bounds, to: bitmapRep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmapRep)
        return image
    }

    private func updateAppearance() {
        wantsLayer = true
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        if isActive {
            if isDark {
                layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6).cgColor
            } else {
                // Light mode: active tab uses deeper color
                layer?.backgroundColor = NSColor.unemphasizedSelectedContentBackgroundColor.cgColor
            }
            layer?.cornerRadius = 6
            titleLabel.font = .systemFont(ofSize: 10, weight: .medium)
            closeButton.isHidden = false
        } else {
            if isDark {
                layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.3).cgColor
            } else {
                // Light mode: inactive tab uses lighter color
                layer?.backgroundColor = NSColor.gridColor.cgColor
            }
            layer?.cornerRadius = 6
            titleLabel.font = .systemFont(ofSize: 10)
            closeButton.isHidden = true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Re-apply background color when appearance changes (dark/light mode)
        updateAppearance()
    }

    func updateTitle(_ newTitle: String) {
        title = newTitle
        titleLabel.stringValue = newTitle
    }

    // MARK: - Actions

    @objc private func closeTab() {
        delegate?.tabItemView(self, didRequestCloseAt: index)
    }

    @objc private func urlDidChange() {
        if let state = directoryState {
            updateTitle(MainWindowController.displayName(for: state.currentURL))
        }
    }

    deinit {
        if let state = directoryState {
            NotificationCenter.default.removeObserver(self, name: .directoryStateURLDidChange, object: state)
        }
    }

    // MARK: - Mouse Events

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        if !isActive {
            wantsLayer = true
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
            } else {
                // Hover: use active color for visual feedback
                layer?.backgroundColor = NSColor.unemphasizedSelectedContentBackgroundColor.cgColor
            }
            closeButton.isHidden = false
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !isActive {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                layer?.backgroundColor = nil
            } else {
                layer?.backgroundColor = NSColor.gridColor.cgColor
            }
            closeButton.isHidden = true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }

        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways]
        let trackingArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
    }
}

// MARK: - NSDraggingSource

extension TabItemView: NSDraggingSource {
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .move
    }
    
    nonisolated func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        // Hide the original view during drag
        DispatchQueue.main.async { [weak self] in
            self?.alphaValue = 0.5
        }
    }
    
    nonisolated func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        // Called during drag
    }
    
    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // Restore visibility
        DispatchQueue.main.async { [weak self] in
            self?.alphaValue = 1.0
        }
    }
}

// MARK: - TabItemViewDelegate

@MainActor
protocol TabItemViewDelegate: AnyObject {
    func tabItemView(_ view: TabItemView, didSelectAt index: Int)
    func tabItemView(_ view: TabItemView, didRequestCloseAt index: Int)
    func tabItemViewDidBeginDragging(_ view: TabItemView)
}

// MARK: - Tab Bar View Delegate

@MainActor
protocol TabBarViewDelegate: AnyObject {
    func tabBarViewDidRequestNewTab()
    func tabBarView(_ view: TabBarView, didSelectTabAt index: Int)
    func tabBarView(_ view: TabBarView, didRequestCloseTabAt index: Int)
    func tabBarView(_ view: TabBarView, didReorderTabsFrom oldIndex: Int, to newIndex: Int)
    func tabBarView(_ view: TabBarView, didDragTabOut index: Int)
}