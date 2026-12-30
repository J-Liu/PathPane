// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Manages custom drag-and-drop for icon grid view
/// Uses NSEvent monitoring instead of system drag API for full control
@MainActor
final class IconDragManager: NSObject {
    static let shared = IconDragManager()
    
    private override init() {}
    
    private var monitor: Any?
    private var dragging = false
    private var startPoint: CGPoint?
    private var draggedURLs: [URL] = []
    private var dragPreview: NSView?
    private var dragOffset: NSPoint = .zero
    private var sourceWindow: NSWindow?
    
    // Store the first dragged icon image for preview
    private var draggedIconImage: NSImage?
    
    // Floating window for cross-window drag preview
    private var dragPreviewWindow: NSPanel?
    private var dragPreviewView: NSView?
    
    // Badge view for copy indicator
    private var copyBadge: NSView?
    
    // Target tracking
    private var currentTargetView: IconGridItem?
    private var currentTargetURL: URL?
    private var currentTargetWindow: NSWindow?
    
    // Sidebar target tracking
    private var currentSidebarView: SidebarView?
    private var currentSidebarAction: SidebarDropAction?
    
    // Weak reference to source collection view
    private weak var sourceCollectionView: NSCollectionView?
    private weak var sourceDirectoryState: DirectoryState?

    // MARK: - Registration
    
    func startMonitoring() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]
        ) { [weak self] event in
            guard let self = self else { return event }
            return self.handle(event) ? nil : event
        }
    }
    
    func stopMonitoring() {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        reset()
    }
    
    // MARK: - Event Handling
    
    @discardableResult
    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            return handleMouseDown(event)
        case .leftMouseDragged:
            return handleMouseDragged(event)
        case .leftMouseUp:
            return handleMouseUp(event)
        case .keyDown:
            if event.keyCode == 53, dragging { // Escape key
                cancelDrag()
                return true
            }
            return false
        default:
            return false
        }
    }
    
    private func handleMouseDown(_ event: NSEvent) -> Bool {
        reset()
        
        guard let window = event.window,
              window.attachedSheet == nil,
              NSApp.modalWindow == nil,
              event.modifierFlags.intersection([.control, .option, .shift]).isEmpty
        else { return false }
        
        // Note: We allow .command for copy operation
        
        // Find if we clicked on an icon in a collection view
        let location = event.locationInWindow
        guard let collectionView = findCollectionView(in: window, at: location),
              let indexPath = collectionView.indexPathForItem(at: collectionView.convert(location, from: nil)),
              let item = collectionView.item(at: indexPath) as? IconGridItem
        else { return false }
        
        // Store source info
        sourceWindow = window
        sourceCollectionView = collectionView
        
        // Get directory state from the collection view's parent
        guard let viewController = collectionView.delegate as? IconGridViewController else { return false }
        sourceDirectoryState = viewController.directoryState
        
        // Check if the item is selected
        let isSelected = collectionView.selectionIndexPaths.contains(indexPath)
        
        if isSelected {
            // Drag all selected items
            draggedURLs = collectionView.selectionIndexPaths.compactMap { ip in
                guard ip.item < viewController.directoryState.filteredItems.count else { return nil }
                return viewController.directoryState.filteredItems[ip.item].url
            }
        } else {
            // Drag only this item (select it first)
            collectionView.selectItems(at: Set([indexPath]), scrollPosition: [])
            draggedURLs = [viewController.directoryState.filteredItems[indexPath.item].url]
        }
        
        // Store the first dragged icon image for preview
        draggedIconImage = item.iconView.image
        
        // Calculate offset from mouse to icon center
        let iconFrame = item.view.convert(item.iconView.frame, to: nil)
        let iconCenter = CGPoint(x: iconFrame.midX, y: iconFrame.midY)
        dragOffset = CGPoint(x: iconCenter.x - location.x, y: iconCenter.y - location.y)
        
        startPoint = location
        return false // Don't consume the event, let selection work
    }
    
    private func handleMouseDragged(_ event: NSEvent) -> Bool {
        guard let start = startPoint, !draggedURLs.isEmpty else { return false }
        
        let location = event.locationInWindow
        
        // Check if we've moved enough to start dragging
        if !dragging {
            let distance = hypot(location.x - start.x, location.y - start.y)
            if distance >= 6 {
                startDrag(in: event.window)
            }
        }
        
        if dragging {
            updateDragPreview(at: location, in: event.window)
            updateTarget(at: location, in: event.window)
            updateCopyBadge(isCopy: event.modifierFlags.contains(.command))
            
            // Check if we found a valid target within the app
            let hasTarget = currentTargetURL != nil || currentSidebarAction != nil
            
            // If no target and mouse is outside all app windows, start system drag
            if !hasTarget {
                let screenPoint = NSEvent.mouseLocation
                let inAppWindow = NSApp.windows.contains { window in
                    let windowRect = window.frame
                    return windowRect.contains(screenPoint)
                }
                
                if !inAppWindow {
                    startSystemDrag()
                }
            }
            return true
        }
        
        return false
    }
    
    private func startSystemDrag() {
        guard !draggedURLs.isEmpty, let collectionView = sourceCollectionView else { return }
        
        // Clean up custom drag UI first
        dragPreviewWindow?.orderOut(nil)
        dragPreviewWindow = nil
        NSCursor.pop()
        
        // Show items again (system drag will handle visibility)
        sourceCollectionView?.visibleItems().forEach { item in
            item.view.isHidden = false
        }
        
        // Create dragging items from URLs
        var draggingItems: [NSDraggingItem] = []
        for (index, url) in draggedURLs.enumerated() {
            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setData(url.dataRepresentation, forType: .fileURL)
            
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            if index == 0, let iconImage = draggedIconImage {
                let size = NSSize(width: 64, height: 64)
                let rect = NSRect(origin: .zero, size: size)
                draggingItem.setDraggingFrame(rect, contents: iconImage)
            }
            draggingItems.append(draggingItem)
        }
        
        // Begin dragging session
        collectionView.beginDraggingSession(with: draggingItems, event: .init(), source: self)
        
        // Reset custom drag state
        dragging = false
        startPoint = nil
    }
    
    private func updateCopyBadge(isCopy: Bool) {
        guard let preview = dragPreviewView else { return }
        
        if isCopy {
            // Show copy badge if not already shown
            if copyBadge == nil {
                let badge = NSView()
                badge.wantsLayer = true
                badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                badge.layer?.cornerRadius = 10
                badge.translatesAutoresizingMaskIntoConstraints = false
                preview.addSubview(badge)
                
                let plusLabel = NSTextField(labelWithString: "+")
                plusLabel.font = .systemFont(ofSize: 12, weight: .bold)
                plusLabel.textColor = .white
                plusLabel.alignment = .center
                plusLabel.translatesAutoresizingMaskIntoConstraints = false
                badge.addSubview(plusLabel)
                
                NSLayoutConstraint.activate([
                    badge.leadingAnchor.constraint(equalTo: preview.leadingAnchor, constant: -2),
                    badge.topAnchor.constraint(equalTo: preview.topAnchor, constant: -2),
                    badge.widthAnchor.constraint(equalToConstant: 20),
                    badge.heightAnchor.constraint(equalToConstant: 20),
                    
                    plusLabel.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
                    plusLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
                ])
                
                copyBadge = badge
            }
        } else {
            // Remove copy badge
            copyBadge?.removeFromSuperview()
            copyBadge = nil
        }
    }
    
    private func handleMouseUp(_ event: NSEvent) -> Bool {
        let wasDragging = dragging
        let targetURL = currentTargetURL
        let targetWindow = currentTargetWindow
        let urlsToTransfer = draggedURLs
        let sourceDir = sourceDirectoryState
        let sourceCV = sourceCollectionView
        let sidebarView = currentSidebarView
        let sidebarAction = currentSidebarAction
        let isCopy = NSEvent.modifierFlags.contains(.command)
        
        // Reset first to clear UI state, but keep transfer info
        reset()
        
        if wasDragging {
            if let action = sidebarAction, let sidebar = sidebarView {
                sidebar.performDropAction(action, urls: urlsToTransfer, isCopy: isCopy)
                // Reload source
                sourceDir?.reload()
                sourceCV?.reloadData()
                sourceCV?.deselectAll(nil)
                return true
            } else if let targetURL = targetURL {
                performTransfer(urls: urlsToTransfer, to: targetURL, sourceDir: sourceDir, sourceCV: sourceCV, targetWindow: targetWindow)
                return true
            }
        }
        
        return false
    }
    
    // MARK: - Drag Operations
    
    private func startDrag(in window: NSWindow?) {
        dragging = true
        NSCursor.closedHand.push()

        // Hide dragged items in source collection view
        sourceCollectionView?.visibleItems().forEach { item in
            if let indexPath = sourceCollectionView?.indexPath(for: item),
               sourceCollectionView?.selectionIndexPaths.contains(indexPath) == true {
                item.view.isHidden = true
            }
        }

        // Create drag preview
        createDragPreview(in: window)
    }

    private func createDragPreview(in window: NSWindow?) {
        guard !draggedURLs.isEmpty else { return }
        
        // Create preview with original icon
        let preview = NSView()
        preview.wantsLayer = true
        preview.layer?.shadowColor = NSColor.black.cgColor
        preview.layer?.shadowOpacity = 0.3
        preview.layer?.shadowRadius = 8
        preview.layer?.shadowOffset = CGSize(width: 0, height: -3)
        
        let iconSize: CGFloat = 64
        let previewSize: CGFloat = draggedURLs.count > 1 ? 80 : iconSize
        
        if let iconImage = draggedIconImage {
            // Use original icon
            let imageView = NSImageView()
            imageView.image = iconImage
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(imageView)
            
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: preview.centerYAnchor),
                imageView.widthAnchor.constraint(lessThanOrEqualToConstant: iconSize),
                imageView.heightAnchor.constraint(lessThanOrEqualToConstant: iconSize)
            ])
            
            // If multiple items, add count badge
            if draggedURLs.count > 1 {
                let badge = NSView()
                badge.wantsLayer = true
                badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                badge.layer?.cornerRadius = 10
                badge.translatesAutoresizingMaskIntoConstraints = false
                preview.addSubview(badge)
                
                let countLabel = NSTextField(labelWithString: "\(draggedURLs.count)")
                countLabel.font = .systemFont(ofSize: 11, weight: .medium)
                countLabel.textColor = .white
                countLabel.alignment = .center
                countLabel.translatesAutoresizingMaskIntoConstraints = false
                badge.addSubview(countLabel)
                
                NSLayoutConstraint.activate([
                    badge.trailingAnchor.constraint(equalTo: preview.trailingAnchor, constant: -2),
                    badge.bottomAnchor.constraint(equalTo: preview.bottomAnchor, constant: -2),
                    badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
                    badge.heightAnchor.constraint(equalToConstant: 20),
                    
                    countLabel.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
                    countLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
                    countLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 4),
                    countLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -4)
                ])
            }
        } else {
            // Fallback: show count if no icon available
            preview.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
            preview.layer?.cornerRadius = 8
            
            let countLabel = NSTextField(labelWithString: "\(draggedURLs.count)")
            countLabel.font = .systemFont(ofSize: 14, weight: .medium)
            countLabel.textColor = .white
            countLabel.alignment = .center
            countLabel.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(countLabel)
            
            NSLayoutConstraint.activate([
                countLabel.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
                countLabel.centerYAnchor.constraint(equalTo: preview.centerYAnchor)
            ])
        }
        
        // Set fixed size
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: previewSize),
            preview.heightAnchor.constraint(equalToConstant: previewSize)
        ])
        
        // Create a floating panel for cross-window drag preview
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: previewSize, height: previewSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.contentView = preview

        dragPreviewWindow = panel
        dragPreviewView = preview
    }

    private func updateDragPreview(at location: CGPoint, in window: NSWindow?) {
        guard let previewWindow = dragPreviewWindow, let sourceWindow = sourceWindow else { return }
        
        // Calculate preview center in source window coordinates
        let previewCenterInSource = CGPoint(
            x: location.x + dragOffset.x,
            y: location.y + dragOffset.y
        )
        
        // Convert to screen coordinates
        let screenPoint = sourceWindow.convertPoint(toScreen: previewCenterInSource)
        
        // Position the floating window at screen location
        let frame = previewWindow.frame
        let newOrigin = CGPoint(
            x: screenPoint.x - frame.width / 2,
            y: screenPoint.y - frame.height / 2
        )
        
        previewWindow.setFrameOrigin(newOrigin)
        
        // Make sure the window is visible
        if !previewWindow.isVisible {
            previewWindow.makeKeyAndOrderFront(nil)
        }
    }
    
    private func updateTarget(at location: CGPoint, in window: NSWindow?) {
        // Clear previous target
        clearCurrentTarget()
        
        // Get the preview center in screen coordinates
        guard let sourceWindow = sourceWindow else { return }
        let previewCenterInSource = CGPoint(
            x: location.x + dragOffset.x,
            y: location.y + dragOffset.y
        )
        let screenPoint = sourceWindow.convertPoint(toScreen: previewCenterInSource)
        
        // Find all windows and check which one contains the preview
        var foundTarget = false
        var foundTargetDir: URL?
        
        // Check for dragging folders to show "Add to Favorites"
        let hasFolder = draggedURLs.contains { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
        
        for targetWindow in NSApp.windows {
            if foundTarget { break }
            if targetWindow.attachedSheet != nil { continue }
            
            // First check if this window has a sidebar
            if let sidebar = findSidebarView(in: targetWindow) {
                let windowPoint = targetWindow.convertPoint(fromScreen: screenPoint)
                let sidebarPoint = sidebar.convert(windowPoint, from: nil)
                
                if sidebar.bounds.contains(sidebarPoint) {
                    // Show drop target if dragging folders
                    sidebar.setShowDropTarget(hasFolder)
                    
                    // Check which row we're over
                    if let target = sidebar.getDropTarget(at: sidebarPoint) {
                        currentSidebarView = sidebar
                        currentSidebarAction = target.action
                        currentTargetWindow = targetWindow
                        foundTarget = true
                        
                        // Highlight the sidebar row
                        sidebar.highlightDropRow(target.row)

                        switch target.action {
                        case .moveToFolder(let url):
                            currentTargetURL = url
                        case .delete:
                            break
                        case .applyTag:
                            break
                        case .addToFavorites:
                            break
                        }
                        return
                    }
                } else {
                    sidebar.setShowDropTarget(false)
                    sidebar.highlightDropRow(nil)
                }
            }
            
            // Check if this window is a valid target (has a collection view)
            enumerateCollectionViews(in: targetWindow) { collectionView, dirState in
                if foundTarget { return }
                
                // Convert screen point to window coordinates
                let windowPoint = targetWindow.convertPoint(fromScreen: screenPoint)
                
                // Check if point is in this collection view
                let localPoint = collectionView.convert(windowPoint, from: nil)
                guard collectionView.bounds.contains(localPoint) else { return }
                
                // This window/collection view is under the cursor
                // Set target to this directory by default
                foundTargetDir = dirState.currentURL
                currentTargetWindow = targetWindow
                
                // Check if we're over a specific item (directory)
                for item in collectionView.visibleItems() {
                    guard let gridItem = item as? IconGridItem,
                          let indexPath = collectionView.indexPath(for: item),
                          indexPath.item < dirState.filteredItems.count
                    else { continue }
                    
                    let fileItem = dirState.filteredItems[indexPath.item]
                    
                    // Skip if this is one of the dragged items
                    if draggedURLs.contains(fileItem.url) { continue }
                    
                    // Only target directories
                    guard fileItem.isDirectory else { continue }
                    
                    // Check if preview center intersects with icon frame
                    let iconFrame = gridItem.view.convert(gridItem.iconView.frame, to: collectionView)
                    let previewSize: CGFloat = 44
                    let previewFrame = CGRect(
                        x: localPoint.x - previewSize / 2,
                        y: localPoint.y - previewSize / 2,
                        width: previewSize,
                        height: previewSize
                    )
                    
                    if iconFrame.intersects(previewFrame) {
                        // Found a specific directory target
                        gridItem.isDropTarget = true
                        currentTargetView = gridItem
                        foundTargetDir = fileItem.url
                        foundTarget = true
                        break
                    }
                }

                // If no specific item found, use the current directory
                if !foundTarget, let dir = foundTargetDir {
                    currentTargetURL = dir
                    foundTarget = true
                }
            }
        }
        
        // Store the found target URL
        if foundTarget, foundTargetDir != nil {
            currentTargetURL = foundTargetDir
        }
    }
    
    // MARK: - Sidebar Helpers
    
    private func findSidebarView(in window: NSWindow) -> SidebarView? {
        var result: SidebarView?
        enumerateSubviews(window.contentView) { view in
            if result != nil { return }
            if let sidebar = view as? SidebarView {
                result = sidebar
            }
        }
        return result
    }
    
    private func clearCurrentTarget() {
        currentTargetView?.isDropTarget = false
        currentTargetView = nil
        currentTargetURL = nil
        currentTargetWindow = nil
        currentSidebarView?.highlightDropRow(nil)
        currentSidebarView?.setShowDropTarget(false)
        currentSidebarView = nil
        currentSidebarAction = nil
    }
    
    private func cancelDrag() {
        reset()
    }
    
    private func reset() {
        // Restore visibility of dragged items
        sourceCollectionView?.visibleItems().forEach { item in
            item.view.isHidden = false
        }
        
        // Clear target
        clearCurrentTarget()
        
        // Close drag preview window
        dragPreviewWindow?.orderOut(nil)
        dragPreviewWindow = nil
        dragPreviewView = nil
        copyBadge = nil
        
        // Pop cursor
        if dragging { NSCursor.pop() }
        
        dragging = false
        startPoint = nil
        draggedURLs.removeAll()
        draggedIconImage = nil
        dragOffset = .zero
        sourceWindow = nil
        sourceCollectionView = nil
        sourceDirectoryState = nil
    }
    
    // MARK: - File Transfer
    
    private func performTransfer(urls: [URL], to targetURL: URL, sourceDir: DirectoryState?, sourceCV: NSCollectionView?, targetWindow: NSWindow?) {
        guard !urls.isEmpty else { return }

        // Check if dropping in same directory
        let sourceDirectory = urls.first?.deletingLastPathComponent()
        if sourceDirectory == targetURL {
            return
        }

        // Cmd key for copy operation
        let isCopy = NSEvent.modifierFlags.contains(.command)

        var success = false
        for sourceURL in urls {
            let destURL = targetURL.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                    // Register undo for copy
                    FileUndoManager.shared.registerCopy(source: sourceURL, destination: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                    // Register undo for move
                    FileUndoManager.shared.registerMove(source: sourceURL, destination: finalDestURL)
                }
                success = true
            } catch {
                PPLog("IconDragManager: error: \(error)")
            }
        }
        
        if success {
            // Reload source
            sourceDir?.reload()
            sourceCV?.reloadData()
            sourceCV?.deselectAll(nil)
            
            // Reload target window if different from source
            if let targetWindow = targetWindow, targetWindow != sourceWindow {
                enumerateCollectionViews(in: targetWindow) { collectionView, dirState in
                    dirState.reload()
                    collectionView.reloadData()
                }
            }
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
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(fileExtension)
            counter += 1
        }
        
        return newURL
    }
    
    // MARK: - Helper Methods
    
    private func findCollectionView(in window: NSWindow, at location: CGPoint) -> NSCollectionView? {
        var result: NSCollectionView?
        
        enumerateSubviews(window.contentView) { view in
            if result != nil { return }
            if let collectionView = view as? NSCollectionView {
                let localPoint = collectionView.convert(location, from: nil)
                if collectionView.bounds.contains(localPoint) {
                    result = collectionView
                }
            }
        }
        
        return result
    }
    
    private func enumerateCollectionViews(in window: NSWindow, handler: (NSCollectionView, DirectoryState) -> Void) {
        enumerateSubviews(window.contentView) { view in
            if let collectionView = view as? NSCollectionView,
               let viewController = collectionView.delegate as? IconGridViewController {
                handler(collectionView, viewController.directoryState)
            }
        }
    }
    
    private func enumerateSubviews(_ view: NSView?, handler: (NSView) -> Void) {
        guard let view = view else { return }
        handler(view)
        for subview in view.subviews {
            enumerateSubviews(subview, handler: handler)
        }
    }
}

// MARK: - NSDraggingSource

extension IconDragManager: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        switch context {
        case .outsideApplication:
            return [.copy, .delete]
        case .withinApplication:
            return [.copy, .move, .delete]
        @unknown default:
            return []
        }
    }
}