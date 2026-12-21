// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Foundation

/// Utility class for unified file/folder creation
enum FileCreationUtils {

    /// Generate a unique folder name in the specified directory
    static func generateUniqueFolderName(in directory: URL) -> String {
        var name = "New Folder"
        var counter = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            name = "New Folder \(counter)"
            counter += 1
        }
        return name
    }

    /// Generate a unique text file name in the specified directory
    static func generateUniqueTextFileName(in directory: URL) -> String {
        var name = "New Text File.txt"
        var counter = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            name = "New Text File \(counter).txt"
            counter += 1
        }
        return name
    }

    /// Create a new folder in the specified directory
    /// - Parameters:
    ///   - directory: Target directory
    ///   - pauseWatcherHandler: Optional handler to pause file system watcher
    /// - Returns: URL of the created folder, or nil if creation failed
    static func createFolder(in directory: URL, pauseWatcherHandler: (() -> Void)? = nil) -> URL? {
        let folderName = generateUniqueFolderName(in: directory)
        let folderURL = directory.appendingPathComponent(folderName)

        do {
            pauseWatcherHandler?()
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: false)
            return folderURL
        } catch {
            // Show error to user
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Cannot Create Folder"
                alert.informativeText = "The folder cannot be created.\n\nError: \(error.localizedDescription)"
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
            return nil
        }
    }

    /// Create a new text file in the specified directory
    /// - Parameters:
    ///   - directory: Target directory
    ///   - pauseWatcherHandler: Optional handler to pause file system watcher
    /// - Returns: URL of the created file, or nil if creation failed
    static func createTextFile(in directory: URL, pauseWatcherHandler: (() -> Void)? = nil) -> URL? {
        let fileName = generateUniqueTextFileName(in: directory)
        let fileURL = directory.appendingPathComponent(fileName)

        do {
            pauseWatcherHandler?()
            try "".write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            // Show error to user
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Cannot Create File"
                alert.informativeText = "The file cannot be created.\n\nError: \(error.localizedDescription)"
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
            return nil
        }
    }
}