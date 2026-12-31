// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Manages drag-and-drop for icon grid view
/// Uses NSDraggingSource protocol to customize system drag behavior
@MainActor
final class IconDragManager: NSObject {
    static let shared = IconDragManager()
    
    private override init() {}
    
    // MARK: - Drag State
    
    private var draggedIndexPaths: Set<IndexPath> = []
    private var draggedURLs: [URL] = []
    private weak var sourceCollectionView: NSCollectionView?
    private weak var sourceDirectoryState: DirectoryState?
    
    // Custom preview window
    private var dragPreviewWindow: NSPanel?
    private var dragPreviewView: NSView?
    private var copyBadge: NSView?
    
    // Current target
    private var currentTargetURL: URL?
    private var currentSidebarView: SidebarView?
    private var currentSidebarAction: SidebarDropAction?
    private var currentTargetItem: IconGridItem?
    
    // MARK: - Called by IconGridViewController
    
    func prepareForDrag(with indexPaths: Set<IndexPath>, urls: [URL], collectionView: NSCollectionView, directoryState: DirectoryState) {
        draggedIndexPaths = indexPaths
        draggedURLs = urls
        sourceCollectionView = collectionView
        sourceDirectoryState = directoryState
    }
    
    // MARK: - NSDraggingSession Callbacks
    
    func draggingSessionWillBegin(at screenPoint: NSPoint) {
        // Hide dragged items
        for indexPath in draggedIndexPaths {
            if let item = sourceCollectionView?.item(at: indexPath) {
                item.view.isHidden = true
            }
        }
        
        // Create floating preview window
        createDragPreviewWindow(at: screenPoint)
    }
    
    func draggingSessionMoved(to screenPoint: NSPoint) {
        // Update preview window position
        updateDragPreviewPosition(at: screenPoint)
        
        // Update copy badge based on Cmd key
        let isCopy = NSEvent.modifierFlags.contains(.command)
        updateCopyBadge(isCopy: isCopy)
        
        // Find target within app
        updateTarget(at: screenPoint)
    }
    
    func draggingSessionEnded(at screenPoint: NSPoint, operation: NSDragOperation) {
        // Handle internal drop
        if let sidebar = currentSidebarView, let action = currentSidebarAction, !draggedURLs.isEmpty {
            let isCopy = NSEvent.modifierFlags.contains(.command)
            sidebar.performDropAction(action, urls: draggedURLs, isCopy: isCopy)
            sourceDirectoryState?.reload()
            sourceCollectionView?.reloadData()
            sourceCollectionView?.deselectAll(nil)
        } else if let targetURL = currentTargetURL, !draggedURLs.isEmpty {
            performTransfer(to: targetURL)
        }
        
        // Clean up
        cleanup()
    }
    
    // MARK: - Preview Window
    
    private func createDragPreviewWindow(at screenPoint: NSPoint) {
        let panel = NSPanel(
            contentRect: NSRect(x: screenPoint.x - 40, y: screenPoint.y - 40, width: 80, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        // Create preview content
        let preview = NSView()
        preview.wantsLayer = true
        preview.layer?.shadowColor = NSColor.black.cgColor
        preview.layer?.shadowOpacity = 0.3
        preview.layer?.shadowRadius = 8
        preview.layer?.shadowOffset = CGSize(width: 0, height: -3)
        
        if let iconImage = getFirstIconImage() {
            let imageView = NSImageView()
            imageView.image = iconImage
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(imageView)
            
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: preview.centerYAnchor),
                imageView.widthAnchor.constraint(lessThanOrEqualToConstant: 64),
                imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 64)
            ])
        }
        
        // Show count badge if multiple items
        if draggedURLs.count > 1 {
            let countLabel = NSTextField(labelWithString: "\(draggedURLs.count)")
            countLabel.font = .systemFont(ofSize: 11, weight: .medium)
            countLabel.textColor = .white
            countLabel.alignment = .center
            countLabel.wantsLayer = true
            countLabel.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            countLabel.layer?.cornerRadius = 8
            countLabel.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(countLabel)
            
            NSLayoutConstraint.activate([
                countLabel.trailingAnchor.constraint(equalTo: preview.trailingAnchor),
                countLabel.bottomAnchor.constraint(equalTo: preview.bottomAnchor),
                countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
                countLabel.heightAnchor.constraint(equalToConstant: 16)
            ])
        }
        
        panel.contentView = preview
        dragPreviewWindow = panel
        dragPreviewView = preview
        panel.makeKeyAndOrderFront(nil)
    }
    
    private func updateDragPreviewPosition(at screenPoint: NSPoint) {
        guard let panel = dragPreviewWindow else { return }
        let origin = NSPoint(x: screenPoint.x - 40, y: screenPoint.y - 40)
        panel.setFrameOrigin(origin)
    }
    
    private func updateCopyBadge(isCopy: Bool) {
        guard let preview = dragPreviewView else { return }
        
        if isCopy {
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
            copyBadge?.removeFromSuperview()
            copyBadge = nil
        }
    }
    
    private func getFirstIconImage() -> NSImage? {
        guard let indexPath = draggedIndexPaths.first,
              let item = sourceCollectionView?.item(at: indexPath) as? IconGridItem else { return nil }
        return item.iconView.image
    }
    
    // MARK: - Target Detection
    
    private func updateTarget(at screenPoint: NSPoint) {
        // Clear previous target
        currentTargetItem?.isDropTarget = false
        currentTargetItem = nil
        currentTargetURL = nil
        currentSidebarView?.highlightDropRow(nil)
        currentSidebarView?.setShowDropTarget(false)
        currentSidebarView = nil
        currentSidebarAction = nil
        
        // Check all windows for targets
        for window in NSApp.windows {
            if window.attachedSheet != nil { continue }
            
            // Check sidebar (all windows including source)
            if let sidebar = findSidebarView(in: window) {
                let windowPoint = window.convertPoint(fromScreen: screenPoint)
                let sidebarPoint = sidebar.convert(windowPoint, from: nil)
                
                if sidebar.bounds.contains(sidebarPoint) {
                    let hasFolders = draggedURLs.contains { url in
                        var isDir: ObjCBool = false
                        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                        return isDir.boolValue
                    }
                    sidebar.setShowDropTarget(hasFolders)
                    
                    if let target = sidebar.getDropTarget(at: sidebarPoint) {
                        currentSidebarView = sidebar
                        currentSidebarAction = target.action
                        sidebar.highlightDropRow(target.row)
                        
                        if case .moveToFolder(let url) = target.action {
                            currentTargetURL = url
                        }
                        return
                    }
                }
            }
            
            // Check collection views (allow same window, skip only the dragged items)
            enumerateCollectionViews(in: window) { collectionView, dirState in
                let windowPoint = window.convertPoint(fromScreen: screenPoint)
                let localPoint = collectionView.convert(windowPoint, from: nil)
                
                guard collectionView.bounds.contains(localPoint) else { return }
                
                // Check if over a directory item (excluding dragged items)
                for item in collectionView.visibleItems() {
                    guard let gridItem = item as? IconGridItem,
                          let indexPath = collectionView.indexPath(for: item),
                          indexPath.item < dirState.filteredItems.count
                    else { continue }
                    
                    let fileItem = dirState.filteredItems[indexPath.item]
                    guard fileItem.isDirectory else { continue }
                    // Skip if this item is being dragged
                    guard !draggedURLs.contains(fileItem.url) else { continue }
                    
                    let iconFrame = gridItem.view.convert(gridItem.iconView.frame, to: collectionView)
                    if iconFrame.contains(localPoint) {
                        gridItem.isDropTarget = true
                        currentTargetItem = gridItem
                        currentTargetURL = fileItem.url
                        return
                    }
                }
                
                // If not over a specific item and not in source collection view, default to current directory
                if collectionView != sourceCollectionView {
                    currentTargetURL = dirState.currentURL
                }
            }
        }
    }
    
    // MARK: - File Transfer
    
    private func performTransfer(to targetURL: URL) {
        let sourceDirectory = draggedURLs.first?.deletingLastPathComponent()
        if sourceDirectory == targetURL { return }
        
        let isCopy = NSEvent.modifierFlags.contains(.command)
        
        for sourceURL in draggedURLs {
            let destURL = targetURL.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)
            
            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                    FileUndoManager.shared.registerCopy(source: sourceURL, destination: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                    FileUndoManager.shared.registerMove(source: sourceURL, destination: finalDestURL)
                }
            } catch {
                PPLog("IconDragManager: transfer error: \(error)")
            }
        }
        
        sourceDirectoryState?.reload()
        sourceCollectionView?.reloadData()
        sourceCollectionView?.deselectAll(nil)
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
    
    // MARK: - Cleanup
    
    private func cleanup() {
        // Show items again
        for indexPath in draggedIndexPaths {
            if let item = sourceCollectionView?.item(at: indexPath) {
                item.view.isHidden = false
            }
        }
        
        // Clear target highlights
        currentTargetItem?.isDropTarget = false
        currentSidebarView?.highlightDropRow(nil)
        currentSidebarView?.setShowDropTarget(false)
        
        // Close preview window
        dragPreviewWindow?.orderOut(nil)
        dragPreviewWindow = nil
        dragPreviewView = nil
        copyBadge = nil
        
        // Reset state
        draggedIndexPaths = []
        draggedURLs = []
        sourceCollectionView = nil
        sourceDirectoryState = nil
        currentTargetURL = nil
        currentTargetItem = nil
        currentSidebarView = nil
        currentSidebarAction = nil
    }
    
    // MARK: - Helpers
    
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
            return [.copy, .move]
        case .withinApplication:
            return [.copy, .move, .delete]
        @unknown default:
            return []
        }
    }
    
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        draggingSessionWillBegin(at: screenPoint)
    }
    
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        draggingSessionMoved(to: screenPoint)
    }
    
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggingSessionEnded(at: screenPoint, operation: operation)
    }
}