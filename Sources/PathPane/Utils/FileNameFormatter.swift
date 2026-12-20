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

        // If no extension or very short extension, truncate with ellipsis in middle
        if fileExtension.isEmpty || fileExtension.count > 5 {
            let available = maxLength - 1 // Reserve space for "…"
            let prefixLen = available / 2
            let suffixLen = available - prefixLen
            let prefix = String(nameWithoutExtension.prefix(prefixLen))
            let suffix = String(nameWithoutExtension.suffix(suffixLen))
            return prefix + "…" + suffix
        }

        // Calculate available space for name part
        // Reserve space for extension + dot + ellipsis
        let availableForName = maxLength - fileExtension.count - 4 // 4 = dot + "…" + padding

        if availableForName < 8 {
            // Not enough space for both prefix and suffix, fall back to prefix only
            let prefix = String(nameWithoutExtension.prefix(maxLength - fileExtension.count - 2))
            return prefix + "…" + "." + fileExtension
        }

        // Split available space between prefix and suffix
        let prefixLen = availableForName / 2
        let suffixLen = availableForName - prefixLen
        let prefix = String(nameWithoutExtension.prefix(prefixLen))
        let suffix = String(nameWithoutExtension.suffix(suffixLen))
        return prefix + "…" + suffix + "." + fileExtension
    }
}