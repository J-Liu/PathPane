// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Result of a file conflict dialog
enum FileConflictResult {
    case replace
    case keepBoth
    case cancel
}

/// Dialog for resolving file conflicts during copy/move operations
@MainActor
final class FileConflictDialog {
    
    // MARK: - Public
    
    /// Show dialog and get result
    static func show(sourceURL: URL, destinationURL: URL) async -> FileConflictResult {
        let alert = NSAlert()
        alert.messageText = L("conflict.title")
        alert.informativeText = L("conflict.message")
        alert.alertStyle = .warning
        
        // Add buttons (in order: Replace, Keep Both, Cancel)
        alert.addButton(withTitle: L("conflict.replace"))
        alert.addButton(withTitle: L("conflict.keepBoth"))
        alert.addButton(withTitle: L("conflict.cancel"))
        
        // Set default and cancel buttons
        alert.buttons[0].keyEquivalent = "\r"  // Enter
        alert.buttons[2].keyEquivalent = "\u{1b}"  // Escape
        
        // Build accessory view with file info
        let accessoryView = createAccessoryView(sourceURL: sourceURL, destinationURL: destinationURL)
        alert.accessoryView = accessoryView
        
        // Show as sheet attached to key window, or as modal if no key window
        let response: NSApplication.ModalResponse
        if let keyWindow = NSApp.keyWindow {
            response = await alert.beginSheetModal(for: keyWindow)
        } else {
            response = alert.runModal()
        }
        
        // Map response to result
        switch response {
        case .alertFirstButtonReturn:
            return .replace
        case .alertSecondButtonReturn:
            return .keepBoth
        default:
            return .cancel
        }
    }
    
    // MARK: - Private
    
    private static func createAccessoryView(sourceURL: URL, destinationURL: URL) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 90))
        
        // Source info
        let sourceTitle = NSTextField(labelWithString: L("conflict.source"))
        sourceTitle.font = .systemFont(ofSize: 11, weight: .medium)
        sourceTitle.frame = NSRect(x: 0, y: 70, width: 190, height: 16)
        
        let sourceInfo = createInfoLabel(for: sourceURL)
        sourceInfo.frame = NSRect(x: 0, y: 0, width: 190, height: 65)
        
        // Arrow
        let arrow = NSTextField(labelWithString: "→")
        arrow.font = .systemFont(ofSize: 18)
        arrow.textColor = .secondaryLabelColor
        arrow.alignment = .center
        arrow.frame = NSRect(x: 195, y: 35, width: 20, height: 20)
        
        // Destination info
        let destTitle = NSTextField(labelWithString: L("conflict.destination"))
        destTitle.font = .systemFont(ofSize: 11, weight: .medium)
        destTitle.frame = NSRect(x: 220, y: 70, width: 180, height: 16)
        
        let destInfo = createInfoLabel(for: destinationURL)
        destInfo.frame = NSRect(x: 220, y: 0, width: 180, height: 65)
        
        container.addSubview(sourceTitle)
        container.addSubview(sourceInfo)
        container.addSubview(arrow)
        container.addSubview(destTitle)
        container.addSubview(destInfo)
        
        return container
    }
    
    private static func createInfoLabel(for url: URL) -> NSTextField {
        var infoString = url.lastPathComponent
        
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
            let size = attrs[.size] as? Int64 ?? 0
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            let sizeStr = formatter.string(fromByteCount: size)
            infoString += "\n\(sizeStr)"
            
            if let modDate = attrs[.modificationDate] as? Date {
                let df = DateFormatter()
                df.dateStyle = .medium
                df.timeStyle = .short
                infoString += "\n\(df.string(from: modDate))"
            }
        }
        
        let label = NSTextField(wrappingLabelWithString: infoString)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.maximumNumberOfLines = 3
        
        return label
    }
}