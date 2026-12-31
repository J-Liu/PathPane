// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Quartz
import QuickLookThumbnailing
import UniformTypeIdentifiers

// MARK: - Empty State View

class EmptyStateView: NSView {
    private let colorDotView = NSView()
    private let label = NSTextField(labelWithString: "")

    var currentMode: VirtualMode = .none

    init() {
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        wantsLayer = true

        // Color dot circle
        colorDotView.translatesAutoresizingMaskIntoConstraints = false
        colorDotView.wantsLayer = true
        colorDotView.layer?.cornerRadius = 12

        // Label
        label.font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.alignment = .center
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2

        addSubview(colorDotView)
        addSubview(label)

        NSLayoutConstraint.activate([
            // Color dot - left of label
            colorDotView.trailingAnchor.constraint(equalTo: label.leadingAnchor, constant: -12),
            colorDotView.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            colorDotView.widthAnchor.constraint(equalToConstant: 24),
            colorDotView.heightAnchor.constraint(equalToConstant: 24),

            // Label - centered
            label.centerXAnchor.constraint(equalTo: centerXAnchor, constant: 18),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 40),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -40),
        ])

        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        DispatchQueue.main.async { [weak self] in
            self?.updateColors()
        }
    }

    private func updateColors() {
        // Get the correct color for the current appearance
        let appearance = effectiveAppearance
        let bgColor = NSColor.windowBackgroundColor

        // Must get cgColor within the appearance context
        var cgColor: CGColor!
        appearance.performAsCurrentDrawingAppearance {
            cgColor = bgColor.cgColor
        }

        layer?.backgroundColor = cgColor
        label.textColor = NSColor.labelColor
    }

    func update(mode: VirtualMode) {
        currentMode = mode

        switch mode {
        case .tag(let tagName):
            label.stringValue = L("empty.tag", tagName)
            let tagColor =
                TagManager.labelColors.first(where: { $0.name == tagName })?.color ?? .gray
            colorDotView.layer?.backgroundColor = tagColor.cgColor
            colorDotView.isHidden = false
        case .recents:
            label.stringValue = L("empty.recents")
            colorDotView.isHidden = true
        case .none:
            label.stringValue = L("empty.folder")
            colorDotView.isHidden = true
        }
    }

    func updateText() {
        update(mode: currentMode)
    }
}

// MARK: - Non-Intercepting Scroll View

/// A scroll view that passes drag events to its parent DropTargetView
class NonInterceptingScrollView: NSScrollView {
    // Don't intercept drag events - let parent handle them
    override func hitTest(_ point: NSPoint) -> NSView? {
        // During drag operations, return nil to let parent handle drag events
        if NSApp.currentEvent?.type == .leftMouseDragged {
            return nil
        }
        return super.hitTest(point)
    }

    // Pass all drag events to parent DropTargetView
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return superview?.draggingEntered(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return superview?.draggingUpdated(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        superview?.draggingExited(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return superview?.performDragOperation(sender) ?? false
    }
}

// MARK: - Key Handling Collection View

class KeyHandlingCollectionView: NSCollectionView {
    var onReturnKey: (() -> Void)?
    var onMouseDown: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onArrowKey: ((UInt16) -> Void)?
    weak var keyboardSearchHandler: KeyboardSearchHandler?

    private var lastClickTime: TimeInterval = 0
    private var lastClickPoint: NSPoint = .zero
    private let doubleClickInterval: TimeInterval = 0.3

    // Rubber band selection
    private var rubberBandView: NSView?
    private var rubberBandStartPoint: NSPoint?
    private var isRubberBanding = false
    private var previousSelection: Set<IndexPath> = []
    var onRubberBandUpdate: ((NSRect, Bool) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    // During drag operations, return nil to let parent handle drag events
    override func hitTest(_ point: NSPoint) -> NSView? {
        if NSApp.currentEvent?.type == .leftMouseDragged {
            return nil
        }
        return super.hitTest(point)
    }

    // Pass drag events to parent DropTargetView
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return superview?.superview?.draggingEntered(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return superview?.superview?.draggingUpdated(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        superview?.superview?.draggingExited(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return superview?.superview?.performDragOperation(sender) ?? false
    }

    override func keyDown(with event: NSEvent) {
        let keyCode = event.keyCode
        let isArrowKey = keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126

        // If Quick Look panel is visible, forward arrow keys to the panel
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            if isArrowKey {
                // Send event to app level so QLPreviewPanel can handle it
                NSApp.sendEvent(event)
                return
            }
        }

        // Handle arrow keys - always use callback for custom navigation
        if isArrowKey {
            onArrowKey?(keyCode)
            return
        }

        // Handle keyboard search
        if let characters = event.characters, !characters.isEmpty {
            let char = characters.first!
            if char.isLetter || char.isNumber || char == " " {
                _ = keyboardSearchHandler?.handleKey(characters: characters)
                return
            }
        }

        if keyCode == 36 {  // Return key
            onReturnKey?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let currentTime = Date().timeIntervalSince1970
        let currentPoint = convert(event.locationInWindow, from: nil)

        // Check if this is a double-click
        let isDouble =
            (currentTime - lastClickTime) < doubleClickInterval
            && hypot(currentPoint.x - lastClickPoint.x, currentPoint.y - lastClickPoint.y) < 10

        lastClickTime = currentTime
        lastClickPoint = currentPoint

        // Check if clicking on empty space (outside of item's actual selection box)
        let indexPath = indexPathForSelectionBox(at: currentPoint)
        if indexPath == nil {
            // Clicking on empty space
            if !isDouble {
                // Start rubber band selection
                rubberBandStartPoint = currentPoint
                previousSelection = selectionIndexPaths
                isRubberBanding = true
                onMouseDown?()

                // If not in additive mode (Cmd key), immediately deselect all
                if !event.modifierFlags.contains(.command) {
                    deselectAll(nil)
                }
            }
            return
        }

        if isDouble {
            onDoubleClick?()
        } else {
            onMouseDown?()
        }

        super.mouseDown(with: event)
    }

    /// Check if point is within an item's actual selection box (icon + label + padding)
    /// Returns the item's indexPath if found, nil otherwise
    func indexPathForSelectionBox(at point: NSPoint) -> IndexPath? {
        for item in visibleItems() {
            guard let gridItem = item as? IconGridItem else { continue }

            // Calculate selection box frame
            let iconFrame = gridItem.iconView.frame
            let labelFrame = gridItem.nameLabel.frame
            let contentRect = iconFrame.union(labelFrame)
            let padding: CGFloat = 6
            let selectionRect = contentRect.insetBy(dx: -padding, dy: -padding)

            // Convert to collection view coordinates
            let selectionRectInCollectionView = convert(selectionRect, from: gridItem.view)

            if selectionRectInCollectionView.contains(point) {
                // Get indexPath from the item's representedObject index
                if let indexPath = indexPath(for: gridItem) {
                    return indexPath
                }
            }
        }
        return nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard isRubberBanding, let startPoint = rubberBandStartPoint else {
            super.mouseDragged(with: event)
            return
        }

        let currentPoint = convert(event.locationInWindow, from: nil)
        let rubberRect = normalizeRect(
            NSRect(
                x: min(startPoint.x, currentPoint.x),
                y: min(startPoint.y, currentPoint.y),
                width: abs(currentPoint.x - startPoint.x),
                height: abs(currentPoint.y - startPoint.y)))

        // Update or create rubber band view
        if rubberBandView == nil {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.borderWidth = 1
            view.layer?.borderColor = NSColor.controlAccentColor.cgColor
            view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
            view.layer?.cornerRadius = 2
            addSubview(view, positioned: .above, relativeTo: nil)
            rubberBandView = view
        }
        rubberBandView?.frame = rubberRect

        // Calculate which items are in the rubber band
        updateSelectionForRubberBand(rubberRect, withOption: event.modifierFlags.contains(.command))

        onRubberBandUpdate?(rubberRect, true)
    }

    override func mouseUp(with event: NSEvent) {
        if isRubberBanding {
            isRubberBanding = false
            rubberBandStartPoint = nil
            rubberBandView?.removeFromSuperview()
            rubberBandView = nil
            onRubberBandUpdate?(.zero, false)
            previousSelection.removeAll()
        } else {
            super.mouseUp(with: event)
        }
    }

    private func normalizeRect(_ rect: NSRect) -> NSRect {
        let x = rect.width < 0 ? rect.origin.x + rect.width : rect.origin.x
        let y = rect.height < 0 ? rect.origin.y + rect.height : rect.origin.y
        let width = abs(rect.width)
        let height = abs(rect.height)
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func updateSelectionForRubberBand(_ rubberRect: NSRect, withOption isAdditive: Bool) {
        var newSelection: Set<IndexPath> = isAdditive ? previousSelection : []

        // Use layout attributes to get item frames
        let numberOfItems = dataSource?.collectionView(self, numberOfItemsInSection: 0) ?? 0
        for itemIndex in 0..<numberOfItems {
            let indexPath = IndexPath(item: itemIndex, section: 0)
            if let attributes = layoutAttributesForItem(at: indexPath) {
                // For visible items, use actual selection frame (icon + label + padding)
                // For non-visible items, use layout frame with 10% inset
                var selectionFrame: NSRect
                if let gridItem = self.item(at: indexPath) as? IconGridItem,
                    let iconSelectionView = gridItem.iconSelectionView
                {
                    // Use actual selection frame from visible item
                    selectionFrame = convert(iconSelectionView.frame, from: gridItem.view)
                } else if let gridItem = self.item(at: indexPath) as? IconGridItem {
                    // Calculate selection frame from icon and label
                    let iconView = gridItem.iconView
                    let nameLabel = gridItem.nameLabel
                    let iconFrameInItem = iconView.frame
                    let labelFrameInItem = nameLabel.frame
                    let contentRect = iconFrameInItem.union(labelFrameInItem)
                    let padding: CGFloat = 6
                    let selectionRectInItem = contentRect.insetBy(dx: -padding, dy: -padding)
                    selectionFrame = convert(selectionRectInItem, from: gridItem.view)
                } else {
                    // Fallback: use layout frame with 10% inset
                    let frame = attributes.frame
                    selectionFrame = frame.insetBy(dx: frame.width * 0.1, dy: frame.height * 0.1)
                }

                // Check if selection frame intersects rubber band
                if selectionFrame.intersects(rubberRect) {
                    newSelection.insert(indexPath)
                }
            }
        }

        // Apply selection changes only if different
        if newSelection != selectionIndexPaths {
            deselectAll(nil)
            if !newSelection.isEmpty {
                selectItems(at: newSelection, scrollPosition: [])
            }
        }
    }
}

// MARK: - Icon Grid View Controller

class IconGridViewController: NSViewController {

    // MARK: - Properties

    let directoryState: DirectoryState
    private let settings = SettingsManager.shared

    // Keyboard search
    private lazy var keyboardSearchHandler = KeyboardSearchHandler()

    var iconSize: Double = 64 {
        didSet {
            updateLayout()
        }
    }

    var selectedItems: [FileItem]? {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        return selectedIndexPaths.compactMap { indexPath in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item]
        }
    }

    // Thumbnail cache
    private let thumbnailCache = ThumbnailCache.shared

    // Pending selection and edit after reload
    var pendingSelectAndEditURL: URL?

    // Track last seen directory URL to detect navigation
    private var lastDirectoryURL: URL?

    // MARK: - UI Elements

    private lazy var scrollView: NonInterceptingScrollView = {
        let scrollView = NonInterceptingScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        return scrollView
    }()

    private lazy var collectionView: KeyHandlingCollectionView = {
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.itemSize = NSSize(width: 96, height: 128)
        layout.minimumInteritemSpacing = 14
        layout.minimumLineSpacing = 18
        layout.sectionInset = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)

        let collectionView = KeyHandlingCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.backgroundColors = [NSColor.clear]
        return collectionView
    }()

    private lazy var emptyStateView: EmptyStateView = {
        let container = EmptyStateView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.isHidden = true
        return container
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
        let dropTargetView = ContextMenuDropTargetView()
        dropTargetView.delegate = self
        dropTargetView.showHighlight = false  // We handle highlighting ourselves
        dropTargetView.onRightClick = { [weak self] point in
            self?.handleRightClick(at: point)
        }
        dropTargetView.onMouseDown = { [weak self] in
            // Notify that this pane should become active
            if let dirState = self?.directoryState {
                NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)
            }
        }
        view = dropTargetView

        setupSubviews()
        setupConstraints()
        loadInitialData()

        // Observe clipboard changes for cut appearance
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardDidChange),
            name: FileClipboard.didChange,
            object: nil
        )

        // Observe language changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languageDidChange),
            name: .languageChanged,
            object: nil
        )
    }

    @objc private func languageDidChange() {
        // Update empty state text when language changes
        if !emptyStateView.isHidden {
            emptyStateView.updateText()
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(collectionView)
        // System drag handles cross-app drag automatically
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
    }

    deinit {
    }

    // MARK: - Setup

    private func setupSubviews() {
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(
            IconGridItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("IconGridItem"))

        // Setup keyboard search
        collectionView.keyboardSearchHandler = keyboardSearchHandler
        keyboardSearchHandler.itemsProvider = { [weak self] in
            self?.directoryState.filteredItems ?? []
        }
        keyboardSearchHandler.selectHandler = { [weak self] index in
            self?.selectAndScrollToItem(index)
        }

        // Handle return key for renaming
        collectionView.onReturnKey = { [weak self] in
            self?.startRenamingSelected()
        }

        // Handle mouse down for pane activation
        collectionView.onMouseDown = { [weak self] in
            if let dirState = self?.directoryState {
                NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)
            }
        }

        // Handle arrow key navigation - always start from first item if nothing selected
        collectionView.onArrowKey = { [weak self] keyCode in
            guard let self = self else { return }
            let items = self.directoryState.filteredItems
            guard !items.isEmpty else { return }

            // Get current selection
            let selectedIndexPaths = self.collectionView.selectionIndexPaths
            let currentIndex: Int

            if let firstSelected = selectedIndexPaths.first {
                currentIndex = firstSelected.item
            } else {
                // Nothing selected - always start from first item
                // Select first item and return
                self.collectionView.deselectAll(nil)
                self.collectionView.selectItems(
                    at: [IndexPath(item: 0, section: 0)], scrollPosition: .centeredVertically)
                return
            }

            // Get target index based on arrow key
            guard
                let targetIndex = self.navigationIndex(
                    forKeyCode: keyCode, currentIndex: currentIndex, totalItems: items.count)
            else {
                return
            }

            // Clear selection and select new item (move selection, not extend)
            self.collectionView.deselectAll(nil)
            self.collectionView.selectItems(
                at: [IndexPath(item: targetIndex, section: 0)], scrollPosition: .centeredVertically)
        }

        // Handle double-click to open items
        collectionView.onDoubleClick = { [weak self] in
            guard let self = self else { return }
            let point = self.collectionView.convert(
                self.view.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
            // Use selection box for hit testing, not layout frame
            guard let indexPath = self.collectionView.indexPathForSelectionBox(at: point) else {
                return
            }
            NotificationCenter.default.post(name: .paneDidBecomeActive, object: self.directoryState)
            self.openSelectedItem(at: indexPath.item)
        }

        // Enable dragging to other apps (Dock trash, Desktop, Finder)
        collectionView.setDraggingSourceOperationMask([.copy, .move, .delete], forLocal: false)

        scrollView.documentView = collectionView
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(emptyStateView)

        // Register for drag and drop
        view.registerForDraggedTypes([.fileURL])
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyStateView.topAnchor.constraint(equalTo: view.topAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func loadInitialData() {
        collectionView.reloadData()
    }

    // MARK: - Public Methods

    func reloadData() {
        let currentURL = directoryState.currentURL
        let isNavigation = lastDirectoryURL != currentURL
        lastDirectoryURL = currentURL

        // For file system refresh (not navigation), preserve current selection by URL
        let savedSelectionURL: URL? =
            isNavigation
            ? nil
            : collectionView.selectionIndexPaths.first.flatMap { indexPath in
                return (collectionView.item(at: indexPath) as? IconGridItem)?.currentURL
            }

        // For navigation, check if there's a saved selection to restore (e.g., goBack/goUp)
        let hasPendingRestore =
            isNavigation && (directoryState.getSavedSelection(for: currentURL) != nil)

        // Reset scroll position to top BEFORE reloadData when navigating to a new directory
        // This prevents the "scroll to bottom then jump to top" visual glitch
        // BUT NOT if there's a pending restore (goBack/goUp) - restoreSavedSelection will handle scrolling
        if isNavigation && !hasPendingRestore {
            scrollView.contentView.scroll(to: .zero)
        }

        collectionView.reloadData()

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            if let index = directoryState.filteredItems.firstIndex(where: { $0.url == url }) {
                pendingSelectAndEditURL = nil
                // Don't resume watcher yet - wait for rename to complete
                let indexPath = IndexPath(item: index, section: 0)
                collectionView.selectItems(at: [indexPath], scrollPosition: .centeredVertically)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    if let item = self?.collectionView.item(at: indexPath) as? IconGridItem {
                        item.startEditing()
                    }
                }
            } else {
                // File not in list yet - shouldn't happen with optimistic UI
                // Just give up
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        } else if let url = savedSelectionURL {
            // Restore saved selection asynchronously after reloadData completes
            // This only happens for file system refresh, not navigation
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if let index = self.directoryState.filteredItems.firstIndex(where: { $0.url == url }
                ) {
                    let indexPath = IndexPath(item: index, section: 0)
                    self.collectionView.selectItems(at: [indexPath], scrollPosition: [])
                }
            }
        }

        // Update empty state view
        updateEmptyState()
    }

    /// Update empty state view based on current items and mode
    private func updateEmptyState() {
        let isEmpty = directoryState.filteredItems.isEmpty
        emptyStateView.isHidden = !isEmpty
        scrollView.isHidden = isEmpty

        if isEmpty {
            emptyStateView.update(mode: directoryState.virtualMode)
        }
    }

    /// Immediately update tag indicator for items at given URLs
    func updateTagIndicators(for urls: [URL], tagName: String?) {
        let color = tagName.flatMap { name in
            TagManager.labelColors.first(where: { $0.name == name })?.color
        }

        let visibleItems = collectionView.visibleItems()
        for item in visibleItems {
            guard let iconItem = item as? IconGridItem,
                let itemURL = iconItem.currentURL,
                urls.contains(itemURL)
            else { continue }

            // Update tag indicator
            if let color = color {
                iconItem.tagIndicator.isHidden = false
                iconItem.tagIndicator.layer?.backgroundColor = color.cgColor
            } else {
                iconItem.tagIndicator.isHidden = true
            }
        }
    }

    func updateLayout() {
        if let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout {
            // Width: icon size + padding
            // Height: icon container + name label + padding
            let itemWidth = iconSize + 32
            let itemHeight = iconSize + 32 + 32  // icon + spacing + name label
            layout.itemSize = NSSize(width: itemWidth, height: itemHeight)
            layout.invalidateLayout()
        }
        for item in collectionView.visibleItems() {
            if let iconItem = item as? IconGridItem {
                iconItem.updateIconSize(iconSize)
            }
        }
    }

    private func selectAndScrollToItem(_ index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else { return }
        let indexPath = IndexPath(item: index, section: 0)
        collectionView.deselectAll(nil)
        collectionView.selectItems(at: [indexPath], scrollPosition: .centeredVertically)
    }

    func makeCollectionViewFirstResponder() {
        view.window?.makeFirstResponder(collectionView)
    }

    func startRenamingSelected() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first else { return }
        if let item = collectionView.item(at: indexPath) as? IconGridItem {
            item.startEditing()
        }
    }

    func clearSelection() {
        collectionView.deselectAll(nil)
    }

    func selectAll() {
        let itemCount = directoryState.filteredItems.count
        var indexPaths = Set<IndexPath>()
        for i in 0..<itemCount {
            indexPaths.insert(IndexPath(item: i, section: 0))
        }
        collectionView.selectItems(at: indexPaths, scrollPosition: [])
    }

    func selectItemAtIndex(_ index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else {
            return
        }
        collectionView.deselectAll(nil)
        let indexPath = Set([IndexPath(item: index, section: 0)])
        collectionView.selectItems(at: indexPath, scrollPosition: .centeredVertically)
    }

    /// Get the number of items per row in the grid
    func itemsPerRow() -> Int {
        let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout
        let itemSize = layout?.itemSize.width ?? 100
        let spacing = layout?.minimumInteritemSpacing ?? 0
        let insetLeft = layout?.sectionInset.left ?? 0
        let insetRight = layout?.sectionInset.right ?? 0
        let availableWidth = collectionView.bounds.width - insetLeft - insetRight
        return max(1, Int(availableWidth / (itemSize + spacing)))
    }

    /// Get target index for arrow key navigation
    func navigationIndex(forKeyCode keyCode: UInt16, currentIndex: Int, totalItems: Int) -> Int? {
        guard totalItems > 0 else { return nil }

        let columns = itemsPerRow()
        let currentRow = currentIndex / columns
        let currentCol = currentIndex % columns

        var result: Int? = nil

        switch keyCode {
        case 123:  // Left - stay in same row
            if currentCol == 0 {
                result = nil  // Already at start of row
            } else {
                result = currentIndex - 1
            }

        case 124:  // Right - stay in same row
            let nextIndex = currentIndex + 1
            // Check if next index would be in next row (or beyond total)
            if nextIndex >= totalItems || nextIndex / columns > currentRow {
                result = nil  // Already at end of row
            } else {
                result = nextIndex
            }

        case 126:  // Up - stay in same column
            let newIndex = currentIndex - columns
            result = newIndex >= 0 ? newIndex : nil

        case 125:  // Down - stay in same column
            let newIndex = currentIndex + columns
            result = newIndex < totalItems ? newIndex : nil

        default:
            result = nil
        }

        return result
    }

    func startRenamingFile(at url: URL) {
        // Find the index for this URL
        for (index, item) in directoryState.filteredItems.enumerated() {
            if item.url == url {
                let indexPath = IndexPath(item: index, section: 0)
                collectionView.selectItems(at: [indexPath], scrollPosition: .centeredVertically)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if let item = self.collectionView.item(at: indexPath) as? IconGridItem {
                        item.startEditing()
                    }
                }
                return
            }
        }
    }

    // MARK: - Clipboard

    @objc private func clipboardDidChange() {
        // Update cut appearance for visible items
        for item in collectionView.visibleItems() {
            if let iconItem = item as? IconGridItem {
                iconItem.updateCutAppearance()
            }
        }
    }

    @objc private func openInNewTab() {
        guard let selectedIndexPaths = collectionView.selectionIndexPaths.first,
            selectedIndexPaths.item < directoryState.filteredItems.count
        else { return }
        let item = directoryState.filteredItems[selectedIndexPaths.item]
        if item.isDirectory {
            NotificationCenter.default.post(
                name: .openInNewTab, object: directoryState, userInfo: ["url": item.url])
        }
    }

    @objc private func quickLookSelectedItem() {
        // Use Quick Look
        if view.window != nil {
            updatePreviewURLs()
            if QLPreviewPanel.shared().isVisible {
                QLPreviewPanel.shared().reloadData()
            } else {
                QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
            }
        }
    }

    private func updatePreviewURLs() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        previewURLs = selectedIndexPaths.compactMap { indexPath in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item].url
        }
    }

    private var previewURLs: [URL] = []

    @objc private func openEnclosingFolder() {
        let parentURL = directoryState.currentURL.deletingLastPathComponent()
        directoryState.load(url: parentURL) { [weak self] result in
            DispatchQueue.main.async {
                self?.collectionView.reloadData()
            }
        }
    }

    @objc private func compressSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
        }

        // Create zip file
        let currentURL = directoryState.currentURL
        let zipName =
            urls.count == 1
            ? urls[0].lastPathComponent
            : "Archive"
        var zipURL = currentURL.appendingPathComponent(zipName + ".zip")

        // Handle name conflicts
        var counter = 1
        while FileManager.default.fileExists(atPath: zipURL.path) {
            zipURL = currentURL.appendingPathComponent("\(zipName) \(counter).zip")
            counter += 1
        }

        // Use ditto to create zip
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments =
            ["-c", "-k", "--sequesterRsrc", "--keepParent"]
            + urls.map { $0.path }
            + [zipURL.path]

        do {
            try process.run()
            process.waitUntilExit()
            directoryState.reload()
        } catch {
            print("Error creating zip: \(error)")
        }
    }

    @objc private func extractZip() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]
            guard item.fileExtension.lowercased() == "zip" else { continue }

            // Extract directly to current directory (like Finder does)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", item.url.path, directoryState.currentURL.path]

            do {
                try process.run()
                process.waitUntilExit()

                directoryState.reload()
            } catch {
                print("Error extracting zip: \(error)")
            }
        }
    }

    @objc private func duplicateSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]
            let destinationURL = uniqueURL(for: item.url)
            do {
                try FileManager.default.copyItem(at: item.url, to: destinationURL)
            } catch {
                print("Error duplicating \(item.url): \(error)")
            }
        }
        directoryState.reload()
        collectionView.reloadData()
    }

    @objc private func copyPath() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first,
            indexPath.item < directoryState.filteredItems.count
        else { return }
        let item = directoryState.filteredItems[indexPath.item]
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.url.path, forType: .string)
    }

    @objc private func tagSelectedItems(_ sender: NSMenuItem) {
        let tagName = sender.title
        let selectedIndexPaths = collectionView.selectionIndexPaths

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]

            // Use xattr to set Finder tags
            setFinderTag(url: item.url, tagName: tagName)
        }

        directoryState.reload()
    }

    private func setFinderTag(url: URL, tagName: String) {
        // Use TagManager to apply the tag
        _ = TagManager.shared.applyTag(tagName, to: url)
    }

    @objc private func createNewFolder() {
        let currentURL = directoryState.currentURL
        guard
            let newFolderURL = FileCreationUtils.createFolder(
                in: currentURL,
                pauseWatcherHandler: { [weak self] in self?.directoryState.pauseWatcher() }
            )
        else { return }

        pendingSelectAndEditURL = newFolderURL
        // Optimistically add the new folder to the list
        if let newFolderItem = FileItem(url: newFolderURL) {
            directoryState.addItemOptimistically(newFolderItem)
        } else {
            // Fallback to reload if FileItem creation fails
            directoryState.reload()
        }
    }

    @objc private func openSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]

            // Applications should be launched, not opened as directories
            if item.isApplication {
                NSWorkspace.shared.open(item.url)
            } else if item.isDirectory {
                directoryState.load(url: item.url) { [weak self] result in
                    DispatchQueue.main.async {
                        self?.collectionView.reloadData()
                    }
                }
                break
            } else if item.fileExtension.lowercased() == "zip" {
                // Use the existing extractZip method for zip files
                extractZip()
                break
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    private func openSelectedItem(at index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else { return }
        let item = directoryState.filteredItems[index]

        // Applications should be launched, not opened as directories
        if item.isApplication {
            NSWorkspace.shared.open(item.url)
        } else if item.isDirectory {
            // Save the item being opened so we can restore position when returning
            directoryState.saveSelection(for: directoryState.currentURL, itemName: item.name)
            directoryState.load(url: item.url) { [weak self] result in
                DispatchQueue.main.async {
                    self?.collectionView.reloadData()
                }
            }
        } else if item.fileExtension.lowercased() == "zip" {
            extractZip()
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    @objc private func cutSelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
        }
        FileClipboard.shared.write(urls, cut: true)
        collectionView.reloadData()
    }

    @objc private func copySelectedItems() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        var urls: [URL] = []
        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            urls.append(directoryState.filteredItems[indexPath.item].url)
        }
        FileClipboard.shared.write(urls, cut: false)
    }

    @objc private func pasteItems() {
        let clipboard = FileClipboard.shared
        guard !clipboard.urls.isEmpty else { return }

        let destinationDir = directoryState.currentURL
        clipboard.transfer(clipboard.urls, to: destinationDir, move: clipboard.isCut) { _ in
            clipboard.finish(true, changeCount: clipboard.pasteboard.changeCount)
            self.directoryState.reload()
            self.collectionView.reloadData()
        }
    }

    private func uniqueURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let fileName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension

        var newURL = url
        var counter = 1

        while FileManager.default.fileExists(atPath: newURL.path) {
            let newFileName = counter == 1 ? "\(fileName)_copy" : "\(fileName)_copy\(counter)"
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(
                fileExtension)
            counter += 1
        }

        return newURL
    }

    @objc private func renameSelectedItem() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first,
            indexPath.item < directoryState.filteredItems.count
        else { return }

        let item = directoryState.filteredItems[indexPath.item]

        let alert = NSAlert()
        alert.messageText = "Rename"
        alert.informativeText = "Enter new name for '\(item.name)':"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.stringValue = item.name
        alert.accessoryView = textField

        alert.window.initialFirstResponder = textField

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let newName = textField.stringValue.trimmingCharacters(in: .whitespaces)

            // Validate name
            guard !newName.isEmpty else {
                NSSound.beep()
                return
            }

            guard !newName.contains("/") else {
                NSSound.beep()
                return
            }

            let newURL = item.url.deletingLastPathComponent().appendingPathComponent(newName)

            guard !FileManager.default.fileExists(atPath: newURL.path) else {
                NSSound.beep()
                return
            }

            do {
                try FileManager.default.moveItem(at: item.url, to: newURL)
                directoryState.reload()
                collectionView.reloadData()
            } catch {
                print("Error renaming \(item.url): \(error)")
                NSSound.beep()
            }
        }
    }

    @objc private func moveToTrash() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard !selectedIndexPaths.isEmpty else { return }

        var errors: [String] = []

        for indexPath in selectedIndexPaths {
            guard indexPath.item < directoryState.filteredItems.count else { continue }
            let item = directoryState.filteredItems[indexPath.item]

            do {
                var resultURL: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &resultURL)
            } catch {
                errors.append("\(item.name): \(error.localizedDescription)")
            }
        }

        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = L("error.trash.title")
            alert.informativeText = errors.joined(separator: "\n")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("OK"))
            alert.beginSheetModal(for: view.window!)
        }

        directoryState.reload()
    }

    @objc private func getInfoForSelectedItem() {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        guard let indexPath = selectedIndexPaths.first,
            indexPath.item < directoryState.filteredItems.count
        else { return }

        let item = directoryState.filteredItems[indexPath.item]
        let infoWindow = InfoWindowController(fileItem: item)
        infoWindow.showInfoWindow()
    }
}

// MARK: - NSCollectionViewDataSource

extension IconGridViewController: NSCollectionViewDataSource {

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int)
        -> Int
    {
        directoryState.filteredItems.count
    }

    func collectionView(
        _ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        guard
            let item = collectionView.makeItem(
                withIdentifier: NSUserInterfaceItemIdentifier("IconGridItem"), for: indexPath)
                as? IconGridItem
        else {
            return NSCollectionViewItem()
        }

        guard indexPath.item < directoryState.filteredItems.count else {
            item.clearConfiguration()
            return item
        }

        let fileItem = directoryState.filteredItems[indexPath.item]
        item.configure(with: fileItem, directoryState: directoryState)

        return item
    }

    // MARK: - Drag Support (disabled - using custom event monitoring)

    func collectionView(
        _ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath
    ) -> NSPasteboardWriting? {
        // Return nil to disable system drag - we use custom event monitoring
        return nil
    }
}

// MARK: - NSCollectionViewDelegate

extension IconGridViewController: NSCollectionViewDelegate {

    func collectionView(
        _ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>
    ) {
        // Selection is automatic
        NotificationCenter.default.post(
            name: .selectionDidChange, object: self,
            userInfo: ["count": collectionView.selectionIndexPaths.count])
    }
    func collectionView(
        _ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>
    ) {
        NotificationCenter.default.post(
            name: .selectionDidChange, object: self,
            userInfo: ["count": collectionView.selectionIndexPaths.count])
    }
}

// MARK: - Icon Grid Item

class IconGridItem: NSCollectionViewItem {

    // MARK: - UI Elements

    private(set) lazy var iconView: NSImageView = {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()

    private(set) lazy var nameLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 12)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2
        label.cell?.wraps = true
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var editField: RenameTextField = {
        let field = RenameTextField(labelWithString: "")
        field.font = .systemFont(ofSize: 12)
        field.alignment = .center
        field.translatesAutoresizingMaskIntoConstraints = false
        field.isHidden = true
        field.cell?.wraps = true
        field.maximumNumberOfLines = 0
        return field
    }()

    // Tag indicator (color dot)
    private(set) lazy var tagIndicator: NSView = {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 5
        view.layer?.borderWidth = 1.5
        view.layer?.borderColor = NSColor.white.cgColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        return view
    }()

    private(set) var iconSelectionView: NSView?
    private var selectionBackgroundView: NSView?
    private var dropHighlightView: NSView?
    private(set) var currentURL: URL?
    private var isDirectory = false
    private weak var directoryState: DirectoryState?
    private var pendingSelection = false

    // Drop target support
    var isDropTarget: Bool = false {
        didSet {
            updateDropHighlight()
        }
    }

    // MARK: - Lifecycle

    override func loadView() {
        let containerView = NSView()
        containerView.wantsLayer = true

        // Selection background (behind icon and name)
        selectionBackgroundView = NSView()
        selectionBackgroundView!.wantsLayer = true
        selectionBackgroundView!.layer?.backgroundColor =
            NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
        selectionBackgroundView!.layer?.cornerRadius = 6
        selectionBackgroundView!.translatesAutoresizingMaskIntoConstraints = false
        selectionBackgroundView!.isHidden = true
        containerView.addSubview(selectionBackgroundView!)

        containerView.addSubview(iconView)
        containerView.addSubview(nameLabel)
        containerView.addSubview(editField)
        containerView.addSubview(tagIndicator)

        // Icon size constraints
        iconWidthConstraint = iconView.widthAnchor.constraint(lessThanOrEqualToConstant: 64)
        iconHeightConstraint = iconView.heightAnchor.constraint(lessThanOrEqualToConstant: 64)

        // Selection constraints - top and bottom are dynamic
        selectionTopConstraint = selectionBackgroundView!.topAnchor.constraint(
            equalTo: containerView.topAnchor, constant: 0)
        selectionBottomConstraint = selectionBackgroundView!.bottomAnchor.constraint(
            equalTo: nameLabel.bottomAnchor, constant: 6)

        NSLayoutConstraint.activate([
            // Selection background - surrounds icon and name with padding (top/bottom are dynamic)
            selectionTopConstraint!,
            selectionBackgroundView!.leadingAnchor.constraint(
                equalTo: containerView.leadingAnchor, constant: 0),
            selectionBackgroundView!.trailingAnchor.constraint(
                equalTo: containerView.trailingAnchor, constant: 0),
            selectionBottomConstraint!,

            // Icon centered at top
            iconView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 6),
            iconView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            iconWidthConstraint!,
            iconHeightConstraint!,

            // Tag indicator at bottom-left of icon
            tagIndicator.leadingAnchor.constraint(equalTo: iconView.leadingAnchor, constant: -2),
            tagIndicator.bottomAnchor.constraint(equalTo: iconView.bottomAnchor, constant: -2),
            tagIndicator.widthAnchor.constraint(equalToConstant: 10),
            tagIndicator.heightAnchor.constraint(equalToConstant: 10),

            nameLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 4),
            nameLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 6),
            nameLabel.trailingAnchor.constraint(
                equalTo: containerView.trailingAnchor, constant: -6),
            nameLabel.bottomAnchor.constraint(
                lessThanOrEqualTo: containerView.bottomAnchor, constant: -6),
            nameLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            editField.topAnchor.constraint(equalTo: nameLabel.topAnchor, constant: -2),
            editField.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 2),
            editField.trailingAnchor.constraint(
                equalTo: containerView.trailingAnchor, constant: -2),
            editField.bottomAnchor.constraint(
                lessThanOrEqualTo: containerView.bottomAnchor, constant: -4),
            editField.heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
        ])

        view = containerView

        if pendingSelection {
            updateSelectionAppearance()
        }
    }

    private var iconWidthConstraint: NSLayoutConstraint?
    private var iconHeightConstraint: NSLayoutConstraint?
    private var selectionTopConstraint: NSLayoutConstraint?
    private var selectionBottomConstraint: NSLayoutConstraint?

    // MARK: - Selection State

    override var isSelected: Bool {
        didSet {
            if isViewLoaded {
                updateSelectionAppearance()
            } else {
                pendingSelection = isSelected
            }
        }
    }

    private func updateSelectionAppearance() {
        guard isViewLoaded else { return }

        // Show/hide selection background
        selectionBackgroundView?.isHidden = !isSelected

        updateCutAppearance()
    }

    // MARK: - Cut Appearance

    func updateCutAppearance() {
        guard let url = currentURL else { return }
        let opacity = FileClipboard.shared.opacity(for: url.path)
        view.layer?.opacity = Float(opacity)
    }

    // MARK: - Drop Highlight

    private func updateDropHighlight() {
        dropHighlightView?.removeFromSuperview()
        dropHighlightView = nil

        if isDropTarget && isDirectory {
            let highlight = NSView()
            highlight.wantsLayer = true
            highlight.layer?.backgroundColor =
                NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            highlight.layer?.borderWidth = 2
            highlight.layer?.borderColor = NSColor.controlAccentColor.cgColor
            highlight.layer?.cornerRadius = 5
            highlight.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(highlight, positioned: .below, relativeTo: nil)

            // Only highlight the icon area, not the entire item frame
            NSLayoutConstraint.activate([
                highlight.topAnchor.constraint(equalTo: iconView.topAnchor, constant: -4),
                highlight.leadingAnchor.constraint(equalTo: iconView.leadingAnchor, constant: -4),
                highlight.trailingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
                highlight.bottomAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 4),
            ])

            dropHighlightView = highlight
        }
    }

    // MARK: - Configuration

    func configure(with item: FileItem, directoryState: DirectoryState) {
        // Ensure edit field is hidden and reset before configuring
        editField.isHidden = true
        editField.stringValue = ""
        nameLabel.isHidden = false

        nameLabel.stringValue = FileNameFormatter.format(item.name, maxLength: 20)
        currentURL = item.url
        isDirectory = item.isDirectory
        self.directoryState = directoryState

        // Update tag indicator asynchronously to avoid blocking main thread
        let itemURL = item.url
        Task.detached(priority: .userInitiated) {
            let tagName = TagManager.shared.getTag(for: itemURL)
            await MainActor.run {
                // Only update if URL hasn't changed
                if self.currentURL == itemURL {
                    if let tagName = tagName,
                        let color = TagManager.labelColors.first(where: { $0.name == tagName })?
                            .color
                    {
                        self.tagIndicator.isHidden = false
                        self.tagIndicator.layer?.backgroundColor = color.cgColor
                    } else {
                        self.tagIndicator.isHidden = true
                    }
                }
            }
        }

        // Cancel any pending thumbnail request
        thumbnailTask?.cancel()
        thumbnailTask = nil

        let size = Int(iconWidthConstraint?.constant ?? 64)

        // Check cache first
        if let cached = ThumbnailCache.shared.image(for: item.url, size: size) {
            iconView.image = cached
            updateCutAppearance()
            return
        }

        let pixels = size * 2  // 2x for retina

        // For remote files, use SF Symbols instead of local file icons
        if directoryState.isNetworkProvider {
            let icon = getIconForRemoteFile(item, size: pixels)
            iconView.image = icon
            updateCutAppearance()
            return
        }

        // For directories, use system icon rendered as bitmap
        if item.isDirectory {
            let icon = NSWorkspace.shared.icon(forFile: item.url.path)
            let rendered = IconRenderer.bitmap(icon, pixels: pixels)
            iconView.image = rendered
            updateCutAppearance()
            return
        }

        // For files, show placeholder then generate thumbnail
        let placeholder = NSWorkspace.shared.icon(forFile: item.url.path)
        let rendered = IconRenderer.bitmap(placeholder, pixels: pixels)
        iconView.image = rendered

        // Check if this is an empty text file - don't generate white thumbnail
        let ext = item.url.pathExtension.lowercased()
        let textExtensions = ["txt", "md", "json", "xml", "swift", "py", "js", "ts", "css", "html"]
        if textExtensions.contains(ext) {
            if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe),
                data.isEmpty
                    || String(data: data, encoding: .utf8)?.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty == true
            {
                updateCutAppearance()
                return  // Keep the placeholder icon
            }
        }

        // Generate thumbnail asynchronously
        let currentItemURL = item.url
        thumbnailTask = Task { @MainActor in
            let pixels = size * 2  // 2x for retina
            let request = QLThumbnailGenerator.Request(
                fileAt: currentItemURL,
                size: CGSize(width: pixels, height: pixels),
                scale: 1,
                representationTypes: [.thumbnail, .lowQualityThumbnail]
            )

            let thumbnail = await withCheckedContinuation {
                (continuation: CheckedContinuation<NSImage?, Never>) in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    representation, error in
                    if let representation = representation {
                        // Keep aspect ratio
                        let cgImage = representation.cgImage
                        let aspectRatio = CGFloat(cgImage.width) / CGFloat(cgImage.height)
                        let imageSize: NSSize
                        if aspectRatio >= 1 {
                            imageSize = NSSize(
                                width: CGFloat(size), height: CGFloat(size) / aspectRatio)
                        } else {
                            imageSize = NSSize(
                                width: CGFloat(size) * aspectRatio, height: CGFloat(size))
                        }
                        let image = NSImage(cgImage: cgImage, size: imageSize)
                        continuation.resume(returning: image)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            }

            // Only update if cell still represents the same item
            guard !Task.isCancelled,
                let thumbnail = thumbnail,
                self.currentURL == currentItemURL
            else { return }
            ThumbnailCache.shared.store(thumbnail, for: currentItemURL, size: size)
            iconView.image = thumbnail
        }

        updateCutAppearance()
    }

    /// Clear configuration when cell is reused without valid data
    func clearConfiguration() {
        nameLabel.stringValue = ""
        nameLabel.isHidden = false
        editField.isHidden = true
        editField.stringValue = ""
        editField.end()
        iconView.image = nil
        currentURL = nil
        isDirectory = false
        directoryState = nil
        tagIndicator.isHidden = true
        thumbnailTask?.cancel()
        thumbnailTask = nil
        dropHighlightView?.removeFromSuperview()
        dropHighlightView = nil
        isDropTarget = false
    }

    // MARK: - Remote File Icons

    /// Get icon for remote file (SFTP, SMB, FTP) - uses Finder-style icons
    private func getIconForRemoteFile(_ item: FileItem, size: Int) -> NSImage {
        // Folder icon - use system folder icon (Finder style)
        if item.isDirectory {
            // Use a local system directory to get the Finder-style folder icon
            let icon = NSWorkspace.shared.icon(forFile: "/Library")
            return IconRenderer.bitmap(icon, pixels: size)
        }

        // Symlink - add arrow badge to indicate shortcut
        if item.isSymlink {
            // Get base icon
            let baseIcon = NSWorkspace.shared.icon(forFile: "/Library")
            let badgedIcon = Self.addSymlinkBadge(to: baseIcon)
            return IconRenderer.bitmap(badgedIcon, pixels: size)
        }

        // File icon - use UTType to get proper icon for the file type
        let ext = item.url.pathExtension.lowercased()
        if !ext.isEmpty {
            if let utType = UTType(filenameExtension: ext) {
                // Get the system icon for this file type
                let icon = NSWorkspace.shared.icon(for: utType)
                return IconRenderer.bitmap(icon, pixels: size)
            }
        }

        // Default document icon
        let icon = NSWorkspace.shared.icon(for: .item)
        return IconRenderer.bitmap(icon, pixels: size)
    }

    /// Add Finder-style symlink badge (arrow on gray circle at bottom-left)
    private static func addSymlinkBadge(to icon: NSImage) -> NSImage {
        let iconSize = icon.size
        let badgeSize: CGFloat = 8
        let result = NSImage(size: iconSize)

        result.lockFocus()

        // Draw original icon
        icon.draw(in: NSRect(origin: .zero, size: iconSize))

        // Badge position: bottom-left corner
        let badgeOrigin = NSPoint(x: 1, y: 1)
        let badgeRect = NSRect(origin: badgeOrigin, size: NSSize(width: badgeSize, height: badgeSize))

        // Draw 3D-style light gray circle (like a small button)
        let grayColor = NSColor(white: 0.9, alpha: 1.0)
        grayColor.setFill()
        let circlePath = NSBezierPath(ovalIn: badgeRect)
        circlePath.fill()

        // Draw subtle border for 3D effect
        NSColor(white: 0.7, alpha: 1.0).setStroke()
        circlePath.lineWidth = 0.5
        circlePath.stroke()

        // Draw the arrow symbol (rotated 45 degrees counter-clockwise)
        if let arrowImage = NSImage(systemSymbolName: "arrowshape.turn.up.forward.fill", accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 5, weight: .regular)
            let configuredArrow = arrowImage.withSymbolConfiguration(config) ?? arrowImage

            // Calculate arrow position
            let arrowSize: CGFloat = 5
            let arrowX = badgeOrigin.x + (badgeSize - arrowSize) / 2
            let arrowY = badgeOrigin.y + (badgeSize - arrowSize) / 2

            // Save graphics state for rotation
            let transform = NSAffineTransform()
            transform.translateX(by: arrowX + arrowSize / 2, yBy: arrowY + arrowSize / 2)
            transform.rotate(byDegrees: 45)  // Counter-clockwise 45 degrees (positive = CCW in macOS)
            transform.translateX(by: -arrowSize / 2, yBy: -arrowSize / 2)
            transform.concat()

            // Draw arrow
            configuredArrow.draw(in: NSRect(x: 0, y: 0, width: arrowSize, height: arrowSize))
        }

        result.unlockFocus()
        return result
    }

    private var thumbnailTask: Task<Void, Never>?

    func updateIconSize(_ size: Double) {
        iconWidthConstraint?.constant = size
        iconHeightConstraint?.constant = size
    }

    func startEditing() {
        guard let url = currentURL else { return }
        nameLabel.isHidden = true
        editField.isHidden = false

        editField.begin(
            path: url.path,
            name: url.lastPathComponent,
            isDirectory: isDirectory,
            commit: { [weak self] newName in
                guard let self, let oldURL = self.currentURL else { return false }
                let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(newName)
                guard newURL != oldURL else {
                    self.directoryState?.resumeWatcher()
                    return true
                }
                guard !FileManager.default.fileExists(atPath: newURL.path) else { return false }
                self.stopEditing()
                do {
                    try FileManager.default.moveItem(at: oldURL, to: newURL)
                    self.directoryState?.resumeWatcher()
                    self.directoryState?.reload()
                    return true
                } catch {
                    self.directoryState?.resumeWatcher()
                    return false
                }
            },
            cancel: { [weak self] in
                self?.stopEditing()
                self?.directoryState?.resumeWatcher()
            }
        )

        // Update selection appearance AFTER editField has text
        updateSelectionAppearanceForEditing()
    }

    func stopEditing() {
        nameLabel.isHidden = false
        editField.isHidden = true
        editField.end()

        // Restore selection top constraint to containerView
        selectionTopConstraint?.isActive = false
        selectionTopConstraint = selectionBackgroundView?.topAnchor.constraint(
            equalTo: view.topAnchor, constant: 0)
        selectionTopConstraint?.isActive = true

        // Restore selection bottom constraint to nameLabel
        selectionBottomConstraint?.isActive = false
        selectionBottomConstraint = selectionBackgroundView?.bottomAnchor.constraint(
            equalTo: nameLabel.bottomAnchor, constant: 6)
        selectionBottomConstraint?.isActive = true

        updateSelectionAppearance()
    }

    private func updateSelectionAppearanceForEditing() {
        guard isViewLoaded else { return }

        // Update selection top constraint to follow editField
        selectionTopConstraint?.isActive = false
        selectionTopConstraint = selectionBackgroundView?.topAnchor.constraint(
            equalTo: editField.topAnchor, constant: -2)
        selectionTopConstraint?.isActive = true

        // Update selection bottom constraint to follow editField
        selectionBottomConstraint?.isActive = false
        selectionBottomConstraint = selectionBackgroundView?.bottomAnchor.constraint(
            equalTo: editField.bottomAnchor, constant: 2)
        selectionBottomConstraint?.isActive = true

        selectionBackgroundView?.isHidden = !isSelected

        // Force layout to update editField height based on intrinsicContentSize
        editField.needsLayout = true
        view.layoutSubtreeIfNeeded()
    }
}

// MARK: - NSMenuDelegate

extension IconGridViewController: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        let selectedIndexPaths = collectionView.selectionIndexPaths
        let hasSelection = !selectedIndexPaths.isEmpty
        let hasSingleSelection = selectedIndexPaths.count == 1
        let selectedItems = selectedIndexPaths.compactMap { indexPath -> FileItem? in
            guard indexPath.item < directoryState.filteredItems.count else { return nil }
            return directoryState.filteredItems[indexPath.item]
        }
        let hasFolder = selectedItems.contains { $0.isDirectory }
        let hasZip = selectedItems.contains { $0.fileExtension.lowercased() == "zip" }

        for item in menu.items {
            switch item.title {
            case "Open":
                item.isEnabled = hasSelection
            case "Open With":
                item.isEnabled = hasSingleSelection && !hasFolder
            case "Open in New Tab":
                item.isEnabled = hasSingleSelection && hasFolder
            case "Quick Look":
                item.isEnabled = hasSelection
            case "Open Enclosing Folder":
                item.isEnabled = true
            case "Get Info":
                item.isEnabled = hasSelection
            case "Rename…":
                item.isEnabled = hasSelection
            case "Compress":
                item.isEnabled = hasSelection
            case "Extract ZIP":
                item.isEnabled = hasZip
            case "Duplicate":
                item.isEnabled = hasSelection
            case "Cut", "Copy", "Copy Path":
                item.isEnabled = hasSelection
            case "Tags":
                item.isEnabled = hasSelection
            case "Move to Trash":
                item.isEnabled = hasSelection
            default:
                break
            }
        }
    }
}

// MARK: - DropTargetViewDelegate

extension IconGridViewController: DropTargetViewDelegate {

    // Drag handling moved to IconDragManager, these are minimal implementations
    // But we need to handle drops on application icons for "Open With" functionality

    func dropTargetView(_ view: DropTargetView, draggingEntered sender: NSDraggingInfo)
        -> NSDragOperation
    {
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, draggingUpdated sender: NSDraggingInfo)
        -> NSDragOperation
    {
        // Check if we're hovering over an item
        let location = sender.draggingLocation
        let localLocation = collectionView.convert(location, from: nil)
        
        // Clear all highlights first
        for item in collectionView.visibleItems() {
            (item as? IconGridItem)?.isDropTarget = false
        }
        
        // Find the item under the mouse
        if let indexPath = collectionView.indexPathForItem(at: localLocation),
           indexPath.item < directoryState.filteredItems.count {
            let fileItem = directoryState.filteredItems[indexPath.item]
            
            // If it's an application, allow drop for "Open With"
            if fileItem.isApplication {
                if let gridItem = collectionView.item(at: indexPath) as? IconGridItem {
                    gridItem.isDropTarget = true
                }
                return .copy  // Use copy to indicate "open with"
            }
            
            // If it's a directory, allow drop for move/copy
            if fileItem.isDirectory {
                if let gridItem = collectionView.item(at: indexPath) as? IconGridItem {
                    gridItem.isDropTarget = true
                }
                return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
            }
        }
        
        // Background drop
        return FileDragOperations.dragOperation(for: sender, isWritable: directoryState.isWritable)
    }

    func dropTargetView(_ view: DropTargetView, draggingExited sender: NSDraggingInfo?) {
        // Clear all highlights
        for item in collectionView.visibleItems() {
            (item as? IconGridItem)?.isDropTarget = false
        }
    }

    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool
    {
        // Clear all highlights
        for item in collectionView.visibleItems() {
            (item as? IconGridItem)?.isDropTarget = false
        }
        
        // Get the dragged URLs
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        else {
            return false
        }
        
        // Check if we're dropping on an application (open with)
        if let indexPath = collectionView.indexPathForItem(at: collectionView.convert(sender.draggingLocation, from: nil)),
           indexPath.item < directoryState.filteredItems.count {
            let fileItem = directoryState.filteredItems[indexPath.item]
            
            if fileItem.isApplication {
                // Open files with this application
                FileDragOperations.openFiles(urls, withApplication: fileItem.url)
                return true
            }
            
            if fileItem.isDirectory {
                // Drop into directory
                guard directoryState.isWritable else { return false }
                let isCopy = NSEvent.modifierFlags.contains(.option)
                FileClipboard.shared.transfer(urls, to: fileItem.url, move: !isCopy) { [weak self] _ in
                    self?.directoryState.reload()
                    self?.collectionView.reloadData()
                }
                return true
            }
        }
        
        // Background drop - check if writable
        guard directoryState.isWritable else { return false }
        
        let isCopy = NSEvent.modifierFlags.contains(.option)
        let destinationDir = directoryState.currentURL

        let urlsToMove = urls.filter { sourceURL in
            let sourceDir = sourceURL.deletingLastPathComponent()
            return sourceDir != destinationDir
        }

        guard !urlsToMove.isEmpty else { return true }

        FileClipboard.shared.transfer(urlsToMove, to: destinationDir, move: !isCopy) {
            [weak self] _ in
            guard let self else { return }
            self.collectionView.deselectAll(nil)
            self.directoryState.reload()
            self.collectionView.reloadData()
        }

        return true
    }

    // MARK: - Right Click Handling

    private func handleRightClick(at point: NSPoint) -> NSMenu? {
        // Post pane activation before showing menu
        NotificationCenter.default.post(name: .paneDidBecomeActive, object: directoryState)

        // Convert to collection view coordinates
        let collectionViewPoint = collectionView.convert(point, from: self.view)

        // Check if clicking on an item's actual selection box
        let indexPath = collectionView.indexPathForSelectionBox(at: collectionViewPoint)
        if let indexPath = indexPath, indexPath.item < directoryState.filteredItems.count {
            let item = directoryState.filteredItems[indexPath.item]

            // If item is not selected, select only this item
            if !collectionView.selectionIndexPaths.contains(indexPath) {
                collectionView.deselectAll(nil)
                collectionView.selectItems(at: [indexPath], scrollPosition: [])
            }

            // Show item context menu (Trash-specific if in Trash)
            if directoryState.isTrashDirectory {
                return buildTrashItemContextMenu(for: item)
            }
            return buildItemContextMenu(for: item)
        }

        // Clicking on empty space - deselect all first
        collectionView.deselectAll(nil)

        // Show background context menu (Trash-specific if in Trash)
        if directoryState.isTrashDirectory {
            return buildTrashBackgroundContextMenu()
        }
        return buildBackgroundContextMenu()
    }

    // MARK: - Item Context Menu

    private func buildItemContextMenu(for item: FileItem) -> NSMenu {
        // Use current selection, but ensure clicked item is included
        var items = selectedItems ?? []
        if !items.contains(where: { $0.url == item.url }) {
            items = [item]
        }

        return ContextMenuBuilder.buildItemContextMenu(
            selectedItems: items,
            openAction: { [weak self] items in
                self?.openItems(items)
            },
            openWithAction: { [weak self] item, appURL in
                self?.openWithApplication(item: item, appURL: appURL)
            },
            openInNewTabAction: { [weak self] url in
                // Open directory in new tab in current pane
                if let dirState = self?.directoryState {
                    NotificationCenter.default.post(
                        name: .openInNewTab, object: dirState, userInfo: ["url": url])
                }
            },
            quickLookAction: { [weak self] urls in
                self?.showQuickLook(urls: urls)
            },
            getInfoAction: { [weak self] item in
                self?.showInfo(for: item)
            },
            renameAction: { [weak self] in
                self?.startRenamingSelected()
            },
            compressAction: { [weak self] items in
                self?.compressItems(items)
            },
            extractAction: { [weak self] item in
                self?.extractZipItem(item)
            },
            duplicateAction: { [weak self] items in
                self?.duplicateItems(items)
            },
            copyAction: { [weak self] items in
                self?.copyItems(items)
            },
            cutAction: { [weak self] items in
                self?.cutItems(items)
            },
            copyPathAction: { [weak self] item in
                self?.copyPath(for: item)
            },
            tagAction: { [weak self] tag in
                self?.applyTag(tag)
            },
            clearTagsAction: { [weak self] in
                self?.clearTags()
            },
            trashAction: { items in
                FileDeletionUtils.trashItems(items)
            }
        )
    }

    // MARK: - Background Context Menu

    private func buildBackgroundContextMenu() -> NSMenu {
        let clipboard = FileClipboard.shared
        let canPaste = clipboard.hasContent()
        let canMoveHere = clipboard.hasContent() && clipboard.isCut

        return ContextMenuBuilder.buildBackgroundContextMenu(
            directoryState: directoryState,
            newFolderAction: { [weak self] in
                self?.createNewFolder()
            },
            newTextFileAction: { [weak self] in
                self?.createNewTextFile()
            },
            pasteAction: { [weak self] in
                self?.pasteItems()
            },
            moveHereAction: { [weak self] in
                self?.moveItemsHere()
            },
            openInNewTabAction: { [weak self] in
                guard let self = self else { return }
                let url = self.directoryState.currentURL
                NotificationCenter.default.post(
                    name: .openInNewTab, object: self.directoryState, userInfo: ["url": url])
            },
            addToSidebarAction: { [weak self] in
                self?.addCurrentFolderToSidebar()
            },
            viewModeAction: { [weak self] mode in
                self?.switchToViewMode(mode)
            },
            toggleHiddenAction: { [weak self] in
                self?.toggleHiddenFiles()
            },
            refreshAction: { [weak self] in
                self?.directoryState.reload()
                self?.collectionView.reloadData()
            },
            currentViewMode: .icon,
            showHidden: directoryState.showHiddenFiles,
            canPaste: canPaste,
            canMoveHere: canMoveHere
        )
    }

    // MARK: - Trash Context Menus

    private func buildTrashItemContextMenu(for item: FileItem) -> NSMenu {
        var items = selectedItems ?? []
        if !items.contains(where: { $0.url == item.url }) {
            items = [item]
        }

        return ContextMenuBuilder.buildTrashItemContextMenu(
            selectedItems: items,
            putBackAction: { [weak self] items in
                self?.putBackItems(items)
            },
            deleteImmediatelyAction: { [weak self] items in
                self?.deleteItemsImmediately(items)
            },
            emptyTrashAction: { [weak self] in
                self?.emptyTrash()
            },
            getInfoAction: { [weak self] item in
                self?.showInfo(for: item)
            },
            renameAction: { [weak self] in
                self?.startRenamingSelected()
            },
            quickLookAction: { [weak self] urls in
                self?.showQuickLook(urls: urls)
            },
            tagAction: { [weak self] tag in
                self?.applyTag(tag)
            },
            clearTagsAction: { [weak self] in
                self?.clearTags()
            }
        )
    }

    private func buildTrashBackgroundContextMenu() -> NSMenu {
        return ContextMenuBuilder.buildTrashBackgroundContextMenu(
            emptyTrashAction: { [weak self] in
                self?.emptyTrash()
            },
            getInfoAction: { [weak self] in
                self?.showTrashInfo()
            },
            viewModeAction: { [weak self] mode in
                self?.switchToViewMode(mode)
            },
            sortByAction: { [weak self] sortBy in
                self?.directoryState.sortBy = sortBy
            },
            currentViewMode: .icon,
            currentSortBy: directoryState.sortBy
        )
    }

    // MARK: - Trash Actions

    private func putBackItems(_ items: [FileItem]) {
        var lastRestoredURL: URL?

        for item in items {
            do {
                let originalURL = try getOriginalURL(for: item)
                try FileManager.default.moveItem(at: item.url, to: originalURL)
                lastRestoredURL = originalURL
            } catch {
                print("Error putting back item: \(error)")
            }
        }

        // Navigate to the destination and select the restored item
        if let restoredURL = lastRestoredURL {
            let destinationDir = restoredURL.deletingLastPathComponent()
            let itemName = restoredURL.lastPathComponent

            // Save the item name to select after navigation
            directoryState.saveSelection(for: destinationDir, itemName: itemName)

            // Navigate to the destination
            directoryState.load(url: destinationDir)
        } else {
            directoryState.reload()
        }
    }

    private func getOriginalURL(for item: FileItem) throws -> URL {
        // The item is in trash, restore to home directory
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        var destURL = homeURL.appendingPathComponent(item.name)
        var counter = 1
        while FileManager.default.fileExists(atPath: destURL.path) {
            let nameWithoutExt = item.name.replacingOccurrences(
                of: ".\(item.fileExtension)", with: "")
            let ext = item.fileExtension
            let newName =
                ext.isEmpty ? "\(nameWithoutExt) \(counter)" : "\(nameWithoutExt) \(counter).\(ext)"
            destURL = homeURL.appendingPathComponent(newName)
            counter += 1
        }
        return destURL
    }

    private func deleteItemsImmediately(_ items: [FileItem]) {
        let alert = NSAlert()
        alert.messageText = "Delete Immediately"
        alert.informativeText =
            "Are you sure you want to permanently delete \(items.count == 1 ? "'\(items[0].name)'" : "\(items.count) items")? This cannot be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .critical

        alert.beginSheetModal(for: view.window!) { [weak self] response in
            if response == .alertFirstButtonReturn {
                for item in items {
                    do {
                        try FileManager.default.removeItem(at: item.url)
                    } catch {
                        print("Error deleting item: \(error)")
                    }
                }
                self?.directoryState.reload()
            }
        }
    }

    private func emptyTrash() {
        let alert = NSAlert()
        alert.messageText = "Empty Trash"
        alert.informativeText =
            "Are you sure you want to permanently delete all items in the Trash?"
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .critical

        alert.beginSheetModal(for: view.window!) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.performEmptyTrash()
            }
        }
    }

    private func performEmptyTrash() {
        guard
            let trashURL = try? FileManager.default.url(
                for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        else {
            return
        }

        do {
            let items = try FileManager.default.contentsOfDirectory(
                at: trashURL, includingPropertiesForKeys: nil)
            for item in items {
                try FileManager.default.removeItem(at: item)
            }
            directoryState.reload()
        } catch {
            print("Error emptying trash: \(error)")
        }
    }

    private func showTrashInfo() {
        guard
            let trashURL = try? FileManager.default.url(
                for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        else {
            return
        }

        // Create a temporary FileItem for the Trash folder
        let trashItem = FileItem(
            url: trashURL,
            name: "Trash",
            isDirectory: true,
            isHidden: false,
            size: 0,
            modifiedDate: Date(),
            createdDate: Date(),
            isSymlink: false,
            kind: "Folder"
        )

        let infoController = InfoWindowController(fileItem: trashItem)
        infoController.showInfoWindow()
    }

    // MARK: - Context Menu Actions

    private func openItems(_ items: [FileItem]) {
        for item in items {
            if item.isDirectory {
                // load() will send directoryStateItemsDidChange notification which triggers reloadData()
                directoryState.load(url: item.url)
                break
            } else if item.fileExtension.lowercased() == "zip" {
                extractZipItem(item)
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    private func openWithApplication(item: FileItem, appURL: URL) {
        NSWorkspace.shared.open(
            [item.url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    private func showQuickLook(urls: [URL]) {
        if view.window != nil {
            previewURLs = urls
            if QLPreviewPanel.shared().isVisible {
                QLPreviewPanel.shared().reloadData()
            } else {
                QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
            }
        }
    }

    private func showInfo(for item: FileItem) {
        let infoController = InfoWindowController(fileItem: item)
        infoController.showInfoWindow()
    }

    private func compressItems(_ items: [FileItem]) {
        let currentURL = directoryState.currentURL
        let zipName = items.count == 1 ? items[0].name : "Archive"
        var zipURL = currentURL.appendingPathComponent(zipName + ".zip")

        var counter = 1
        while FileManager.default.fileExists(atPath: zipURL.path) {
            zipURL = currentURL.appendingPathComponent("\(zipName) \(counter).zip")
            counter += 1
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments =
            ["-c", "-k", "--sequesterRsrc", "--keepParent"]
            + items.map { $0.url.path }
            + [zipURL.path]

        do {
            try process.run()
            process.waitUntilExit()
            directoryState.reload()
        } catch {
            print("Error creating zip: \(error)")
        }
    }

    private func extractZipItem(_ item: FileItem) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", item.url.path, directoryState.currentURL.path]

        do {
            try process.run()
            process.waitUntilExit()
            directoryState.reload()
        } catch {
            print("Error extracting zip: \(error)")
        }
    }

    private func duplicateItems(_ items: [FileItem]) {
        for item in items {
            let destinationURL = uniqueURL(for: item.url)
            do {
                try FileManager.default.copyItem(at: item.url, to: destinationURL)
            } catch {
                print("Error duplicating \(item.url): \(error)")
            }
        }
        directoryState.reload()
        collectionView.reloadData()
    }

    private func copyItems(_ items: [FileItem]) {
        let urls = items.map { $0.url }
        FileClipboard.shared.write(urls, cut: false)
    }

    private func cutItems(_ items: [FileItem]) {
        let urls = items.map { $0.url }
        FileClipboard.shared.write(urls, cut: true)
        collectionView.reloadData()
    }

    private func copyPath(for item: FileItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.url.path, forType: .string)
    }

    private func applyTag(_ tag: String) {
        let items = selectedItems ?? []
        for item in items {
            _ = TagManager.shared.applyTag(tag, to: item.url)
        }
        directoryState.reload()
    }

    private func clearTags() {
        let items = selectedItems ?? []
        for item in items {
            _ = TagManager.shared.removeTags(from: item.url)
        }
        directoryState.reload()
    }

    func trashSelected() {
        guard let items = selectedItems, !items.isEmpty else { return }
        FileDeletionUtils.trashItems(items)
        directoryState.reload()
    }

    private func createNewTextFile() {
        let baseURL = directoryState.currentURL
        guard
            let fileURL = FileCreationUtils.createTextFile(
                in: baseURL,
                pauseWatcherHandler: { [weak self] in self?.directoryState.pauseWatcher() }
            )
        else { return }

        pendingSelectAndEditURL = fileURL
        // Optimistically add the new file to the list
        if let newFileItem = FileItem(url: fileURL) {
            directoryState.addItemOptimistically(newFileItem)
        } else {
            // Fallback to reload if FileItem creation fails
            directoryState.reload()
        }
    }

    private func moveItemsHere() {
        let clipboard = FileClipboard.shared
        guard !clipboard.urls.isEmpty, clipboard.isCut else { return }

        let destinationDir = directoryState.currentURL
        clipboard.transfer(clipboard.urls, to: destinationDir, move: true) { [weak self] _ in
            clipboard.finish(true, changeCount: clipboard.pasteboard.changeCount)
            self?.directoryState.reload()
            self?.collectionView.reloadData()
        }
    }

    private func addCurrentFolderToSidebar() {
        // Add current directory to favorites in sidebar
        var favorites = UserDefaults.standard.stringArray(forKey: "sidebarFavorites") ?? []
        let path = directoryState.currentURL.path
        if !favorites.contains(path) {
            favorites.append(path)
            UserDefaults.standard.set(favorites, forKey: "sidebarFavorites")
            NotificationCenter.default.post(
                name: Notification.Name("PathPane.sidebarFavoritesChanged"), object: nil)
        }
    }

    private func switchToViewMode(_ mode: ViewMode) {
        // Post notification to switch view mode
        NotificationCenter.default.post(
            name: .globalViewModeDidChange, object: nil, userInfo: ["viewMode": mode])
    }

    private func toggleHiddenFiles() {
        directoryState.showHiddenFiles.toggle()
    }

    private func clearDropHighlight() {
        for item in collectionView.visibleItems() {
            if let iconItem = item as? IconGridItem {
                iconItem.isDropTarget = false
            }
        }
    }
}

// MARK: - Thumbnail Cache

@MainActor
class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 512
        cache.totalCostLimit = 64 * 1024 * 1024  // 64MB
    }

    func key(for url: URL, size: Int) -> String {
        return "\(url.path):\(size)"
    }

    func image(for url: URL, size: Int) -> NSImage? {
        return cache.object(forKey: key(for: url, size: size) as NSString)
    }

    func store(_ image: NSImage, for url: URL, size: Int) {
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key(for: url, size: size) as NSString, cost: cost)
    }
}

// MARK: - Context Menu Drop Target View

class ContextMenuDropTargetView: DropTargetView {
    var onRightClick: ((NSPoint) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        return onRightClick?(point)
    }
}
