// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Path TextField

class PathTextField: NSTextField {
    
    // MARK: - Properties
    
    // Using delegate methods for keyboard handling in macOS
    // The field editor handles keyboard events, not the text field directly
    
    // MARK: - Initialization
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}