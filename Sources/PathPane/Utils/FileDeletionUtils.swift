// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

/// Utility class for unified file deletion
enum FileDeletionUtils {

    /// Move items to trash
    /// - Parameter items: Items to trash
    /// - Returns: URLs of successfully trashed items
    @discardableResult
    @MainActor
    static func trashItems(_ items: [FileItem]) -> [URL] {
        var trashed: [URL] = []
        for item in items {
            do {
                var trashURL: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &trashURL)
                trashed.append(item.url)
                // Register undo for delete
                if let trashItemURL = trashURL as URL? {
                    FileUndoManager.shared.registerDelete(source: item.url, trashURL: trashItemURL)
                }
            } catch {
                print("Error trashing \(item.name): \(error)")
            }
        }
        return trashed
    }
}