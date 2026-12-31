// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Drop Target View

@MainActor
protocol DropTargetViewDelegate: AnyObject {
    func dropTargetView(_ view: DropTargetView, performDragOperation sender: NSDraggingInfo) -> Bool
    func dropTargetView(_ view: DropTargetView, draggingEntered sender: NSDraggingInfo) -> NSDragOperation
    func dropTargetView(_ view: DropTargetView, draggingUpdated sender: NSDraggingInfo) -> NSDragOperation
    func dropTargetView(_ view: DropTargetView, draggingExited sender: NSDraggingInfo?)
}

extension DropTargetViewDelegate {
    func dropTargetView(_ view: DropTargetView, draggingExited sender: NSDraggingInfo?) {}
}

class DropTargetView: NSView {

    weak var delegate: DropTargetViewDelegate?

    // Key down handler
    var onKeyDown: ((NSEvent) -> Void)?

    // Mouse down handler for pane activation
    var onMouseDown: (() -> Void)?

    // Whether this drop target is currently being targeted
    private(set) var isTargeted: Bool = false {
        didSet {
            updateAppearance()
        }
    }
    
    // Track if we're in an active drag session (even if false draggingExited was called)
    private var isInDragSession: Bool = false
    
    // Whether to show highlight when targeted
    var showHighlight: Bool = true
    
    // Highlight color
    var highlightColor: NSColor = .controlAccentColor

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override var acceptsFirstResponder: Bool {
        return true
    }
    
    override func keyDown(with event: NSEvent) {
        // Let subviews handle first, then pass to handler
        super.keyDown(with: event)
        onKeyDown?(event)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        onMouseDown?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Don't set isTargeted = true here - let the delegate control per-item highlighting
        isInDragSession = true
        guard let delegate = delegate else { return [] }
        return delegate.dropTargetView(self, draggingEntered: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isInDragSession = true
        guard let delegate = delegate else { return [] }
        return delegate.dropTargetView(self, draggingUpdated: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        // Check if mouse is still within bounds - this means it's a false exit
        // But still notify delegate so it can handle the drop
        if let location = sender?.draggingLocation {
            let localLocation = convert(location, from: nil)
            if bounds.contains(localLocation) {
                delegate?.dropTargetView(self, draggingExited: sender)
                return
            }
        }

        // Real exit - notify delegate
        delegate?.dropTargetView(self, draggingExited: sender)
        isInDragSession = false
        isTargeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTargeted = false
        isInDragSession = false
        guard let delegate = delegate else { return false }
        return delegate.dropTargetView(self, performDragOperation: sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        isTargeted = false
        isInDragSession = false
    }
    
    // MARK: - Appearance
    
    private func updateAppearance() {
        if showHighlight && isTargeted {
            // Show highlight border
            layer?.borderWidth = 2
            layer?.borderColor = highlightColor.cgColor
            layer?.backgroundColor = highlightColor.withAlphaComponent(0.1).cgColor
        } else {
            // Remove highlight
            layer?.borderWidth = 0
            layer?.borderColor = nil
            layer?.backgroundColor = nil
        }
    }
}

// MARK: - Folder Drop Target View

/// A specialized drop target for folders in collection views
class FolderDropTargetView: NSView {
    
    // MARK: - Properties
    
    var folderURL: URL?
    weak var directoryState: DirectoryState?
    
    private(set) var isTargeted: Bool = false {
        didSet {
            updateAppearance()
        }
    }
    
    /// Whether the folder accepts drops (based on file system writability)
    private var canAcceptDrop: Bool {
        guard let directoryState = directoryState else { return false }
        return directoryState.isWritable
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
    
    private func setupView() {
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }
    
    // MARK: - Drag and Drop
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard folderURL != nil else { return [] }
        isTargeted = true
        return FileDragOperations.dragOperation(for: sender, isWritable: canAcceptDrop)
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return FileDragOperations.dragOperation(for: sender, isWritable: canAcceptDrop)
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        isTargeted = false
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTargeted = false
        guard let folderURL = folderURL else { return false }
        guard canAcceptDrop else { return false }

        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        // Filter out items that are already in the destination directory
        let urlsToMove = urls.filter { sourceURL in
            let sourceDir = sourceURL.deletingLastPathComponent()
            // Skip if source is already in the destination directory (no-op drag)
            return sourceDir != folderURL
        }

        guard !urlsToMove.isEmpty else {
            // No files to move - this was a no-op drag
            return true
        }

        let isCopy = NSEvent.modifierFlags.contains(.option)
        
        // Use FileSystemProvider for remote file systems
        if let directoryState = directoryState, directoryState.isNetworkProvider {
            Task {
                let provider = directoryState.fileSystemProvider
                for sourceURL in urlsToMove {
                    let destURL = folderURL.appendingPathComponent(sourceURL.lastPathComponent)
                    do {
                        if isCopy {
                            try await provider.copyItem(at: sourceURL, to: destURL)
                        } else {
                            try await provider.moveItem(at: sourceURL, to: destURL)
                        }
                    } catch {
                        print("Error dragging file: \(error)")
                    }
                }
                directoryState.reload()
            }
            return true
        }

        // Local file system
        var success = false
        for sourceURL in urlsToMove {
            let destURL = folderURL.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                }
                success = true
            } catch {
                print("Error dragging file: \(error)")
            }
        }

        if success {
            directoryState?.reload()
        }
        return success
    }
    
    // MARK: - Appearance
    
    private func updateAppearance() {
        if isTargeted {
            wantsLayer = true
            // Show red tint if not writable
            if canAcceptDrop {
                layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
                layer?.borderColor = NSColor.controlAccentColor.cgColor
            } else {
                layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.22).cgColor
                layer?.borderColor = NSColor.systemRed.cgColor
            }
            layer?.borderWidth = 2
            layer?.cornerRadius = 5
        } else {
            layer?.backgroundColor = nil
            layer?.borderWidth = 0
            layer?.cornerRadius = 0
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Re-apply background color when appearance changes (dark/light mode)
        updateAppearance()
    }
    
    // MARK: - Helpers
    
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
}

// MARK: - Background Drop Handler

/// Handles drops on the background of a view (not on specific items)
@MainActor
class BackgroundDropHandler {
    
    private weak var view: NSView?
    private weak var directoryState: DirectoryState?
    
    init(view: NSView, directoryState: DirectoryState) {
        self.view = view
        self.directoryState = directoryState
        view.registerForDraggedTypes([.fileURL])
    }
    
    /// Whether the current directory accepts drops
    private var canAcceptDrop: Bool {
        guard let directoryState = directoryState else { return false }
        return directoryState.isWritable
    }
    
    func handleDragEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard directoryState?.currentURL != nil else { return [] }
        return FileDragOperations.dragOperation(for: sender, isWritable: canAcceptDrop)
    }
    
    func handleDragUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return FileDragOperations.dragOperation(for: sender, isWritable: canAcceptDrop)
    }
    
    func handleDragExited(_ sender: NSDraggingInfo?) {
        // Nothing to do
    }
    
    func handlePerformDrag(_ sender: NSDraggingInfo) -> Bool {
        guard let directoryState = directoryState else { return false }
        guard canAcceptDrop else { return false }
        let destination = directoryState.currentURL

        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            return false
        }

        // Filter out items that are already in the destination directory
        let urlsToMove = urls.filter { sourceURL in
            let sourceDir = sourceURL.deletingLastPathComponent()
            // Skip if source is already in the destination directory (no-op drag)
            return sourceDir != destination
        }

        guard !urlsToMove.isEmpty else {
            // No files to move - this was a no-op drag
            return true
        }

        let isCopy = NSEvent.modifierFlags.contains(.option)
        
        // Use FileSystemProvider for remote file systems
        if directoryState.isNetworkProvider {
            Task {
                let provider = directoryState.fileSystemProvider
                for sourceURL in urlsToMove {
                    let destURL = destination.appendingPathComponent(sourceURL.lastPathComponent)
                    do {
                        if isCopy {
                            try await provider.copyItem(at: sourceURL, to: destURL)
                        } else {
                            try await provider.moveItem(at: sourceURL, to: destURL)
                        }
                    } catch {
                        print("Error dragging file to background: \(error)")
                    }
                }
                directoryState.reload()
            }
            return true
        }

        // Local file system
        var success = false
        for sourceURL in urlsToMove {
            let destURL = destination.appendingPathComponent(sourceURL.lastPathComponent)
            let finalDestURL = uniqueURL(for: destURL)

            do {
                if isCopy {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                } else {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                }
                success = true
            } catch {
                print("Error dragging file to background: \(error)")
            }
        }

        if success {
            directoryState.reload()
        }
        return success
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
}