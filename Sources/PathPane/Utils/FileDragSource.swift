// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// A pasteboard writer that provides file URL for dragging
class FileDragSource: NSObject, NSPasteboardWriting {
    
    let url: URL
    
    init(url: URL) {
        self.url = url
        super.init()
    }
    
    // MARK: - NSPasteboardWriting
    
    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        return [.fileURL]
    }
    
    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        guard type == .fileURL else { return nil }
        return url.path
    }
}