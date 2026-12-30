// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - File Clipboard

@MainActor
final class FileClipboard {
    
    // MARK: - Singleton
    
    static let shared = FileClipboard()
    
    // MARK: - Properties
    
    private(set) var urls: [URL] = []
    private(set) var isCut: Bool = false
    private var changeCount: Int = 0
    
    let pasteboard = NSPasteboard.general
    
    // Notification when clipboard changes
    static let didChange = Notification.Name("FileClipboardDidChange")
    
    // MARK: - Initialization
    
    private init() {
        refresh()
    }
    
    // MARK: - Public Methods
    
    /// Write URLs to clipboard
    /// - Parameters:
    ///   - urls: URLs to write
    ///   - cut: Whether this is a cut operation
    func write(_ urls: [URL], cut: Bool) {
        self.urls = urls
        self.isCut = cut
        changeCount = pasteboard.changeCount
        
        pasteboard.clearContents()
        
        // Write URLs
        pasteboard.writeObjects(urls as [NSURL])
        
        // Write paths as string for compatibility
        let paths = urls.map { $0.path }.joined(separator: "\n")
        pasteboard.setString(paths, forType: .string)
        
        // Store cut state in UserDefaults for cross-process persistence
        UserDefaults.standard.set(cut, forKey: "PathPane_IsCutOperation")
        
        // Post notification
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
    
    /// Refresh clipboard state from system pasteboard
    func refresh() {
        // Check if pasteboard has file URLs
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            self.urls = urls
            
            // Check our own UserDefaults marker for cut state
            self.isCut = UserDefaults.standard.bool(forKey: "PathPane_IsCutOperation")
        } else {
            self.urls = []
            self.isCut = false
        }
    }
    
    /// Clear clipboard after operation completes
    func clear() {
        urls = []
        isCut = false
        pasteboard.clearContents()
        UserDefaults.standard.set(false, forKey: "PathPane_IsCutOperation")
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
    
    /// Mark clipboard operation as complete
    /// - Parameter successful: Whether the operation was successful
    func finish(_ successful: Bool, changeCount: Int) {
        if successful && isCut {
            clear()
        }
    }
    
    /// Get opacity for a file path (for cut appearance)
    /// - Parameter path: File path to check
    /// - Returns: Opacity value (0.5 if cut, 1.0 otherwise)
    func opacity(for path: String) -> Double {
        guard isCut else { return 1.0 }
        return urls.contains { $0.path == path } ? 0.5 : 1.0
    }
    
    /// Check if a URL is in the clipboard
    /// - Parameter url: URL to check
    /// - Returns: Whether the URL is in clipboard
    func contains(_ url: URL) -> Bool {
        return urls.contains { $0.path == url.path }
    }
    
    /// Check if clipboard has any content
    /// - Returns: Whether clipboard has content
    func hasContent() -> Bool {
        return !urls.isEmpty
    }
}

// MARK: - File Transfer Operations

extension FileClipboard {
    
    /// Transfer files to destination with conflict handling
    /// - Parameters:
    ///   - sourceURLs: Source URLs
    ///   - destination: Destination URL
    ///   - move: Whether to move (true) or copy (false)
    ///   - completion: Completion handler with successful transfers
    func transfer(_ sourceURLs: [URL], to destination: URL, move: Bool, completion: (([URL]) -> Void)? = nil) {
        Task {
            let result = await transferAsync(sourceURLs, to: destination, move: move)
            completion?(result)
        }
    }
    
    /// Async transfer with conflict dialog support
    func transferAsync(_ sourceURLs: [URL], to destination: URL, move: Bool) async -> [URL] {
        guard !sourceURLs.isEmpty else { return [] }
        
        var successful: [URL] = []
        
        for sourceURL in sourceURLs {
            let destURL = destination.appendingPathComponent(sourceURL.lastPathComponent)
            
            // Check for conflict
            let finalDestURL: URL
            if FileManager.default.fileExists(atPath: destURL.path) {
                // Show conflict dialog
                let result = await FileConflictDialog.show(sourceURL: sourceURL, destinationURL: destURL)
                
                switch result {
                case .replace:
                    // Delete destination first
                    do {
                        try FileManager.default.removeItem(at: destURL)
                        finalDestURL = destURL
                    } catch {
                        print("Error removing destination: \(error)")
                        continue
                    }
                case .keepBoth:
                    finalDestURL = uniqueURL(for: destURL)
                case .cancel:
                    return successful // Cancel entire operation
                }
            } else {
                finalDestURL = destURL
            }
            
            do {
                if move {
                    try FileManager.default.moveItem(at: sourceURL, to: finalDestURL)
                    // Register undo for move
                    FileUndoManager.shared.registerMove(source: sourceURL, destination: finalDestURL)
                } else {
                    try FileManager.default.copyItem(at: sourceURL, to: finalDestURL)
                    // Register undo for copy
                    FileUndoManager.shared.registerCopy(source: sourceURL, destination: finalDestURL)
                }
                successful.append(finalDestURL)
            } catch {
                print("Error transferring \(sourceURL): \(error)")
            }
        }
        
        return successful
    }
    
    /// Generate unique URL for a file (for "Keep Both" option)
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

// MARK: - File Drag Operations

@MainActor
enum FileDragOperations {
    
    /// Accept drag operation
    /// - Parameters:
    ///   - providers: Item providers from drag
    ///   - folder: Destination folder
    ///   - directoryState: Directory state for reload
    static func accept(_ providers: [NSItemProvider], into folder: URL, directoryState: DirectoryState) async -> Bool {
        var urls: [URL] = []
        
        for provider in providers {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { value, _ in
                    continuation.resume(returning: value)
                }
            }
            if let url {
                urls.append(url)
            }
        }
        
        guard !urls.isEmpty else { return false }
        
        // Check for Option key - copy if held, move otherwise
        let isCopy = NSEvent.modifierFlags.contains(.option)
        
        // Perform transfer
        FileClipboard.shared.transfer(urls, to: folder, move: !isCopy) { _ in
            directoryState.reload()
        }
        
        return true
    }
    
    /// Get drag operation based on modifiers
    /// - Returns: Drag operation
    static func dragOperation(for info: NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        
        // If Option is held, copy
        if NSEvent.modifierFlags.contains(.option) {
            return .copy
        }
        
        // Otherwise, move if source allows it
        if mask.contains(.move) {
            return .move
        }
        
        return .copy
    }
}