// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - File Name Formatter

struct FileNameFormatter {

    /// Format a filename for display, truncating if too long while preserving the extension
    /// - Parameters:
    ///   - filename: The original filename
    ///   - maxLength: Maximum length before truncation (default: 30)
    /// - Returns: Formatted filename with ellipsis in the middle if needed
    static func format(_ filename: String, maxLength: Int = 30) -> String {
        // If filename is short enough, return as-is
        if filename.count <= maxLength {
            return filename
        }

        // Split into name and extension
        let nameWithoutExtension = (filename as NSString).deletingPathExtension
        let fileExtension = (filename as NSString).pathExtension

        // If no extension or very short extension, just truncate with ellipsis at end
        if fileExtension.isEmpty || fileExtension.count > 5 {
            let prefix = String(nameWithoutExtension.prefix(maxLength - 3))
            return prefix + "…"
        }

        // Calculate available space for name part
        // Reserve space for extension + dot + ellipsis (3 chars)
        let availableForName = maxLength - fileExtension.count - 4 // 4 = dot + "…" + padding

        if availableForName < 5 {
            // Not enough space, just truncate the whole name
            let prefix = String(filename.prefix(maxLength - 1))
            return prefix + "…"
        }

        // Take prefix of name and add ellipsis
        let namePrefix = String(nameWithoutExtension.prefix(availableForName))
        return namePrefix + "…" + "." + fileExtension
    }
}