// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

/// Manages drag-and-drop for icon grid view using custom event monitoring
/// Handles both internal drops and drops to Finder windows
@MainActor
final class IconDragManager: NSObject {
    static let shared = IconDragManager()

    private override init() {}

    // MARK: - Types
    
    /// Represents a target in Finder window
    enum FinderTarget {
        case folder(URL)
        case application(URL)
    }

    // MARK: - Drag State

    private var draggedIndexPaths: Set<IndexPath> = []
    private var draggedURLs: [URL] = []
    private weak var sourceCollectionView: NSCollectionView?
    private weak var sourceDirectoryState: DirectoryState?
    private var sourceDirectoryURL: URL?
    private var dragStartPoint: CGPoint = .zero
    private var isDragging = false
    private var dragStarted = false

    // Custom preview window
    private var dragPreviewWindow: NSPanel?
    private var dragPreviewView: NSView?
    private var copyBadge: NSView?

    // Current target (internal)
    private var currentTargetURL: URL?
    private var currentTargetApplication: URL?  // Application to open files with
    private var currentSidebarView: SidebarView?
    private var currentSidebarAction: SidebarDropAction?
    private var currentTargetItem: IconGridItem?
    private var currentDestinationDirectory: URL?
    private weak var currentDestinationCollectionView: NSCollectionView?

    // Finder icon target (external)
    private var finderIconTargetURL: URL?
    private var finderApplicationTargetURL: URL?  // Application to open files with

    // Event monitor
    private nonisolated(unsafe) var eventMonitor: Any?

    // MARK: - Start/Stop Event Monitor

    func startEventMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp,
        ]) { [weak self] event in
            Task { @MainActor in
                self?.handleEvent(event)
            }
            return event
        }
    }

    private func handleEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            handleMouseDown(event)
        case .leftMouseDragged:
            handleMouseDragged(event)
        case .leftMouseUp:
            handleMouseUp(event)
        default:
            break
        }
    }

    private func handleMouseDown(_ event: NSEvent) {
        let screenPoint = NSEvent.mouseLocation

        for window in NSApp.windows {
            if window.attachedSheet != nil { continue }
            guard window.isKeyWindow else { continue }

            let windowPoint = window.convertPoint(fromScreen: screenPoint)

            enumerateCollectionViews(in: window) { [weak self] collectionView, dirState in
                let localPoint = collectionView.convert(windowPoint, from: nil)
                guard collectionView.bounds.contains(localPoint) else { return }

                for item in collectionView.visibleItems() {
                    guard let indexPath = collectionView.indexPath(for: item),
                        indexPath.item < dirState.filteredItems.count
                    else { continue }

                    let fileItem = dirState.filteredItems[indexPath.item]
                    let itemFrame = item.view.frame

                    if itemFrame.contains(localPoint) {
                        let selectedIndexPaths = collectionView.selectionIndexPaths
                        let indexPathsToDrag: Set<IndexPath>
                        let urlsToDrag: [URL]

                        if selectedIndexPaths.contains(indexPath) {
                            indexPathsToDrag = selectedIndexPaths
                            urlsToDrag = selectedIndexPaths.compactMap { idx -> URL? in
                                guard idx.item < dirState.filteredItems.count else { return nil }
                                return dirState.filteredItems[idx.item].url
                            }
                        } else {
                            indexPathsToDrag = [indexPath]
                            urlsToDrag = [fileItem.url]
                        }

                        self?.beginDrag(
                            with: indexPathsToDrag,
                            urls: urlsToDrag,
                            collectionView: collectionView,
                            directoryState: dirState,
                            startPoint: screenPoint
                        )
                        return
                    }
                }
            }
        }
    }

    // MARK: - Begin Drag

    private func beginDrag(
        with indexPaths: Set<IndexPath>, urls: [URL], collectionView: NSCollectionView,
        directoryState: DirectoryState, startPoint: CGPoint
    ) {
        draggedIndexPaths = indexPaths
        draggedURLs = urls
        sourceCollectionView = collectionView
        sourceDirectoryState = directoryState
        sourceDirectoryURL = directoryState.currentURL
        dragStartPoint = startPoint
        isDragging = true
        dragStarted = false
    }

    private func handleMouseDragged(_ event: NSEvent) {
        guard isDragging, !draggedURLs.isEmpty else { return }

        let screenPoint = NSEvent.mouseLocation

        if !dragStarted {
            let distance = hypot(screenPoint.x - dragStartPoint.x, screenPoint.y - dragStartPoint.y)
            if distance >= 5 {
                dragStarted = true
                createDragPreviewWindow(at: screenPoint)
            } else {
                return
            }
        }

        updateDragPreviewPosition(at: screenPoint)

        let isCopy = NSEvent.modifierFlags.contains(.option)
        updateCopyBadge(isCopy: isCopy)

        let topWindowNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        if NSApp.window(withWindowNumber: topWindowNumber) != nil {
            clearFinderIconTarget()
            updateTarget(at: screenPoint)
        } else {
            clearInternalTargets()
            // Check if over Finder icon
            if let target = getFinderIconAt(screenPoint: screenPoint) {
                switch target {
                case .folder(let url):
                    finderIconTargetURL = url
                    finderApplicationTargetURL = nil
                case .application(let url):
                    finderApplicationTargetURL = url
                    finderIconTargetURL = nil
                }
            } else {
                finderIconTargetURL = nil
                finderApplicationTargetURL = nil
            }
        }
    }

    private func clearFinderIconTarget() {
        finderIconTargetURL = nil
        finderApplicationTargetURL = nil
    }

    private func clearInternalTargets() {
        currentTargetItem?.isDropTarget = false
        currentTargetItem = nil
        currentTargetURL = nil
        if let sidebar = currentSidebarView {
            sidebar.highlightDropRow(nil)
            sidebar.setShowDropTarget(false)
        }
        currentSidebarView = nil
        currentSidebarAction = nil
        currentDestinationDirectory = nil
        currentDestinationCollectionView = nil
        finderIconTargetURL = nil
    }

    /// Get the Finder icon at the given screen point (if any)
    /// Returns FinderTarget if mouse is over a folder or application icon in Finder
    private func getFinderIconAt(screenPoint: NSPoint) -> FinderTarget? {
        // Check Accessibility permission
        let trusted = AXIsProcessTrusted()
        guard trusted else {

            // Show permission dialog (only once per session)
            showAccessibilityPermissionDialog()
            return nil
        }
        
        // Get the window at screen point
        let windowNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        guard NSApp.window(withWindowNumber: windowNumber) == nil else {
            // It's our window, not Finder
            return nil
        }
        
        return getFinderIconViaAccessibility(screenPoint: screenPoint)
    }
    
    private var hasShownAccessibilityDialog = false
    
    private func showAccessibilityPermissionDialog() {
        guard !hasShownAccessibilityDialog else { return }
        hasShownAccessibilityDialog = true
        
        let alert = NSAlert()
        alert.messageText = "Accessibility Permission Required"
        alert.informativeText = "PathPane needs Accessibility permission to detect Finder icons when dragging files.\n\nPlease click 'Open System Settings' and enable PathPane in Privacy & Security > Accessibility."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            // Open System Preferences to Accessibility
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }
    
    /// Use Accessibility API to get Finder icon at screen point
    private func getFinderIconViaAccessibility(screenPoint: NSPoint) -> FinderTarget? {
        // Get the system-wide accessibility object
        let systemWide = AXUIElementCreateSystemWide()
        
        // macOS Accessibility uses top-left origin, but NSEvent.mouseLocation uses bottom-left origin
        // Convert screen point: flip Y coordinate
        let screenHeight = NSScreen.main?.frame.height ?? 0
        let axPoint = CGPoint(x: screenPoint.x, y: screenHeight - screenPoint.y)

        
        // Get the element at the screen point
        var element: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &element)
        
        guard result == .success, let axElement = element else {

            return nil
        }
        
        // Try to extract target from this element or its ancestors
        return extractTargetFromElement(axElement)
    }
    
    /// Recursively try to extract a FinderTarget from an element and its ancestors
    private func extractTargetFromElement(_ element: AXUIElement) -> FinderTarget? {
        // Get the element's role
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        let roleString = (role as? String) ?? ""
        
        // If this is an application element, try to get its bundle URL
        if roleString == "AXApplication" {
            return extractApplicationFromElement(element)
        }
        
        // Get the element's title
        var title: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
        let titleString = (title as? String) ?? ""
        
        // Try to get URL directly
        var urlValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &urlValue)
        if let url = urlValue as? URL {

            if url.pathExtension.lowercased() == "app" {
                return .application(url)
            } else {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    return .folder(url)
                }
            }
        }
        
        // If we have a title, try to construct URL from Finder's current folder
        if !titleString.isEmpty {
            if let folderURL = getFinderTargetFolder() {
                let itemURL = folderURL.appendingPathComponent(titleString)

                if titleString.hasSuffix(".app") || itemURL.pathExtension.lowercased() == "app" {
                    if FileManager.default.fileExists(atPath: itemURL.path) {
                        return .application(itemURL)
                    }
                } else {
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: itemURL.path, isDirectory: &isDir), isDir.boolValue {
                        return .folder(itemURL)
                    }
                }
            }
        }
        
        // Walk up to parent and try again
        var parent: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent)
        if let parentElement = parent as! AXUIElement? {
            if let result = extractTargetFromElement(parentElement) {
                return result
            }
        }
        
        return nil
    }
    
    /// Extract application URL from an AXApplication element
    private func extractApplicationFromElement(_ element: AXUIElement) -> FinderTarget? {
        // Try to get the bundle URL directly
        var urlValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &urlValue)
        if let url = urlValue as? URL, url.pathExtension.lowercased() == "app" {
            return .application(url)
        }
        
        // Try to get bundle identifier and resolve to URL
        var bundleIdValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &bundleIdValue)
        if let bundleId = bundleIdValue as? String {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                return .application(appURL)
            }
        }
        
        // Get application title and try to find it by name
        var titleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue)
        if let title = titleValue as? String, !title.isEmpty {
            // Try to find app by name in /Applications
            let appsURL = URL(fileURLWithPath: "/Applications")
            let appURL = appsURL.appendingPathComponent("\(title).app")
            if FileManager.default.fileExists(atPath: appURL.path) {
                return .application(appURL)
            }
        }
        
        return nil
    }
    
    /// Find an icon element within a container at the given screen point
    private func findIconInContainer(_ container: AXUIElement, screenPoint: NSPoint) -> FinderTarget? {
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &children)
        
        guard let childArray = children as? [AXUIElement] else {

            return nil
        }
        
        for child in childArray {
            // Get the element's frame
            var frameValue: CFTypeRef?
            AXUIElementCopyAttributeValue(child, "AXFrame" as CFString, &frameValue)
            
            if let frame = frameValue {
                var rect = CGRect.zero
                // frame should be an AXValue wrapping a CGRect
                let axValue = unsafeDowncast(frame, to: AXValue.self)
                if AXValueGetType(axValue) == .cgRect {
                    _ = AXValueGetValue(axValue, .cgRect, &rect)

                    
                    // Convert screen point to window coordinates (flip Y)
                    let screenHeight = NSScreen.main?.frame.height ?? 0
                    let flippedY = screenHeight - screenPoint.y
                    
                    // Check if point is in this element's frame
                    if rect.contains(CGPoint(x: screenPoint.x, y: flippedY)) {

                        
                        // Get the URL
                        var urlValue: CFTypeRef?
                        AXUIElementCopyAttributeValue(child, kAXURLAttribute as CFString, &urlValue)
                        
                        if let url = urlValue as? URL {

                            if url.pathExtension.lowercased() == "app" {
                                return .application(url)
                            } else {
                                var isDir: ObjCBool = false
                                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                                    return .folder(url)
                                }
                            }
                        }
                        
                        // Try title
                        var title: CFTypeRef?
                        AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &title)
                        
                        if let titleString = title as? String, !titleString.isEmpty {

                            if let folderURL = getFinderTargetFolder() {
                                let itemURL = folderURL.appendingPathComponent(titleString)
                                if titleString.hasSuffix(".app") {
                                    return .application(itemURL)
                                } else {
                                    var isDir: ObjCBool = false
                                    if FileManager.default.fileExists(atPath: itemURL.path, isDirectory: &isDir), isDir.boolValue {
                                        return .folder(itemURL)
                                    }
                                }
                            }
                        }
                        
                        // Recursively search in this element
                        if let result = findIconInContainer(child, screenPoint: screenPoint) {
                            return result
                        }
                    }
                }
            }
        }
        
        return nil
    }

    private func getFinderTargetFolder() -> URL? {
        let script = """
            tell application "Finder"
                if (count of windows) > 0 then
                    return POSIX path of (target of front window as alias)
                else
                    return "NO_WINDOWS"
                end if
            end tell
            """

        guard let path = runAppleScript(script), path != "NO_WINDOWS" else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func runAppleScript(_ source: String) -> String? {
        var errorInfo: NSDictionary?
        if let script = NSAppleScript(source: source) {
            let result = script.executeAndReturnError(&errorInfo)
            if let stringValue = result.stringValue {
                return stringValue
            }
        }
        if let error = errorInfo {
            let errorNumber = error[NSAppleScript.errorNumber] as? Int ?? 0
            // Error -1743: Not authorized to send Apple events
            if errorNumber == -1743 {
                showAutomationPermissionDialog()
            }
        }
        return nil
    }

    private func showAutomationPermissionDialog() {
        let alert = NSAlert()
        alert.messageText = "Authorization Required"
        alert.informativeText =
            "PathPane needs automation permission to drag files to Finder windows.\n\nPlease authorize PathPane to control Finder in System Settings."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
            ) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func handleMouseUp(_ event: NSEvent) {
        clearAllSidebarHighlights()

        guard isDragging, dragStarted else {
            cleanup()
            return
        }

        let screenPoint = NSEvent.mouseLocation
        let savedSourceURL = sourceDirectoryURL
        let isCopy = NSEvent.modifierFlags.contains(.option)

        // Determine drop target
        if currentSidebarView != nil || currentTargetURL != nil
            || currentDestinationDirectory != nil || currentTargetApplication != nil
        {
            performInternalDrop(at: screenPoint)
        } else if let appURL = finderApplicationTargetURL, !draggedURLs.isEmpty {
            // Open files with Finder application
            FileDragOperations.openFiles(draggedURLs, withApplication: appURL)
        } else if let finderIconTarget = finderIconTargetURL {
            performTransfer(to: finderIconTarget, isCopy: isCopy)
        } else {
            let topWindowNumber = NSWindow.windowNumber(
                at: screenPoint, belowWindowWithWindowNumber: 0)
            let isOutsideApp = NSApp.window(withWindowNumber: topWindowNumber) == nil

            if isOutsideApp {
                if let finderTarget = getFinderTargetFolder() {
                    performTransfer(to: finderTarget, isCopy: isCopy)
                } else if let desktopURL = FileManager.default.urls(
                    for: .desktopDirectory, in: .userDomainMask
                ).first {
                    performTransfer(to: desktopURL, isCopy: isCopy)
                }
            }
        }

        cleanup()

        if let sourceURL = savedSourceURL {
            restoreSidebarSelection(to: sourceURL)
        }
    }

    private func clearAllSidebarHighlights() {
        for window in NSApp.windows {
            if let sidebar = findSidebarView(in: window) {
                sidebar.highlightDropRow(nil)
                sidebar.setShowDropTarget(false)
            }
        }
    }

    private func restoreSidebarSelection(to url: URL) {
        for window in NSApp.windows {
            if let sidebar = findSidebarView(in: window) {
                sidebar.selectItem(for: url)
                break
            }
        }
    }

    // MARK: - Target Detection

    private func updateTarget(at screenPoint: NSPoint) {
        currentTargetItem?.isDropTarget = false
        currentTargetItem = nil
        currentTargetURL = nil
        currentTargetApplication = nil  // Clear application target
        if let sidebar = currentSidebarView {
            sidebar.highlightDropRow(nil)
            sidebar.setShowDropTarget(false)
        }
        currentSidebarView = nil
        currentSidebarAction = nil
        currentDestinationDirectory = nil
        currentDestinationCollectionView = nil

        for window in NSApp.windows {
            if window.attachedSheet != nil { continue }

            let windowPoint = window.convertPoint(fromScreen: screenPoint)

            // Check sidebar
            if let sidebar = findSidebarView(in: window) {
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

            // Check collection views
            enumerateCollectionViews(in: window) { collectionView, dirState in
                let localPoint = collectionView.convert(windowPoint, from: nil)

                guard collectionView.bounds.contains(localPoint) else { return }

                for item in collectionView.visibleItems() {
                    guard let gridItem = item as? IconGridItem,
                        let indexPath = collectionView.indexPath(for: item),
                        indexPath.item < dirState.filteredItems.count
                    else { continue }

                    let fileItem = dirState.filteredItems[indexPath.item]
                    guard !draggedURLs.contains(fileItem.url) else { continue }

                    let iconFrame = gridItem.view.convert(
                        gridItem.iconView.frame, to: collectionView)
                    if iconFrame.contains(localPoint) {
                        // Check if target is an application
                        if fileItem.isApplication {
                            // Allow dropping on applications to open files
                            gridItem.isDropTarget = true
                            currentTargetItem = gridItem
                            currentTargetApplication = fileItem.url
                            return
                        }
                        
                        // Check if target is a directory
                        if fileItem.isDirectory {
                            gridItem.isDropTarget = true
                            currentTargetItem = gridItem
                            currentTargetURL = fileItem.url
                            return
                        }
                    }
                }

                let sourceDir = draggedURLs.first?.deletingLastPathComponent()
                let destDir = dirState.currentURL

                if sourceDir != destDir {
                    currentDestinationDirectory = destDir
                    currentDestinationCollectionView = collectionView
                }
                return
            }
        }
    }

    // MARK: - Drop Handling

    private func performInternalDrop(at screenPoint: NSPoint) {
        let isCopy = NSEvent.modifierFlags.contains(.option)

        // If dropping on an application, open files with that application
        if let appURL = currentTargetApplication, !draggedURLs.isEmpty {
            FileDragOperations.openFiles(draggedURLs, withApplication: appURL)
            return
        }

        if let sidebar = currentSidebarView, let action = currentSidebarAction, !draggedURLs.isEmpty
        {
            _ = sidebar.performDropAction(action, urls: draggedURLs, isCopy: isCopy)
            sourceDirectoryState?.reload()
            sourceCollectionView?.reloadData()
            sourceCollectionView?.deselectAll(nil)
        } else if let targetURL = currentTargetURL, !draggedURLs.isEmpty {
            performTransfer(to: targetURL, isCopy: isCopy)
        } else if let destDir = currentDestinationDirectory, !draggedURLs.isEmpty {
            performTransfer(to: destDir, isCopy: isCopy)
            currentDestinationCollectionView?.reloadData()
        }
    }

    // MARK: - File Transfer

    private func performTransfer(to targetURL: URL, isCopy: Bool) {
        let sourceDirectory = draggedURLs.first?.deletingLastPathComponent()
        if sourceDirectory == targetURL { return }

        for sourceURL in draggedURLs {
            let destURL = targetURL.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                    FileUndoManager.shared.registerCopy(
                        source: sourceURL, destination: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                    FileUndoManager.shared.registerMove(
                        source: sourceURL, destination: finalDestURL)
                }
            } catch {
    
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
            newURL = directory.appendingPathComponent(newFileName).appendingPathExtension(
                fileExtension)
            counter += 1
        }

        return newURL
    }

    // MARK: - Preview Window

    private func createDragPreviewWindow(at screenPoint: NSPoint) {
        let panel = NSPanel(
            contentRect: NSRect(
                x: screenPoint.x - 40, y: screenPoint.y - 40, width: 80, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Use a level higher than Dock so preview appears on top of Dock icons
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.draggingWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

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
                imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 64),
            ])
        }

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
                countLabel.heightAnchor.constraint(equalToConstant: 16),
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
                    plusLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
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
            let item = sourceCollectionView?.item(at: indexPath) as? IconGridItem
        else { return nil }
        return item.iconView.image
    }

    // MARK: - Cleanup

    private func cleanup() {
        currentTargetItem?.isDropTarget = false
        currentSidebarView?.highlightDropRow(nil)
        currentSidebarView?.setShowDropTarget(false)

        dragPreviewWindow?.orderOut(nil)
        dragPreviewWindow = nil
        dragPreviewView = nil
        copyBadge = nil

        draggedIndexPaths = []
        draggedURLs = []
        sourceCollectionView = nil
        sourceDirectoryState = nil
        isDragging = false
        dragStarted = false
        currentTargetURL = nil
        currentTargetApplication = nil
        currentTargetItem = nil
        currentSidebarView = nil
        currentSidebarAction = nil
        currentDestinationDirectory = nil
        currentDestinationCollectionView = nil
        sourceDirectoryURL = nil
        finderIconTargetURL = nil
        finderApplicationTargetURL = nil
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

    private func enumerateCollectionViews(
        in window: NSWindow, handler: (NSCollectionView, DirectoryState) -> Void
    ) {
        enumerateSubviews(window.contentView) { view in
            if let collectionView = view as? NSCollectionView {
                // Get directory state from any view controller type
                let dirState: DirectoryState?
                if let vc = collectionView.delegate as? IconGridViewController {
                    dirState = vc.directoryState
                } else if let vc = collectionView.delegate as? ThumbnailGridViewController {
                    dirState = vc.directoryState
                } else if let vc = collectionView.delegate as? FileListViewController {
                    dirState = vc.directoryState
                } else {
                    dirState = nil
                }
                
                if let dirState = dirState {
                    handler(collectionView, dirState)
                }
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
