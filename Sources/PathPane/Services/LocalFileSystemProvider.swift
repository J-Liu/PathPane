// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import UniformTypeIdentifiers

// MARK: - Local File System Provider

/// File system provider for local file system
final class LocalFileSystemProvider: FileSystemProvider, @unchecked Sendable {

    // MARK: - Properties

    let rootURL: URL
    let displayName: String
    private(set) var isConnected: Bool = true
    let isWritable: Bool = true  // Local file system is always writable

    // MARK: - Initialization

    init(rootURL: URL = URL(fileURLWithPath: "/")) {
        self.rootURL = rootURL
        self.displayName = "Local"
    }

    // MARK: - Directory Operations

    func listContents(of url: URL, showHidden: Bool) async throws -> [FileItem] {
        // Prefetch attributes to avoid multiple stat calls
        let resourceKeys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey,
            .isSymbolicLinkKey,
            .contentTypeKey,
            .typeIdentifierKey
        ]

        let options: FileManager.DirectoryEnumerationOptions = showHidden
            ? [.skipsSubdirectoryDescendants]
            : [.skipsSubdirectoryDescendants, .skipsHiddenFiles]

        // Get directory contents
        let contents = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: resourceKeys,
            options: options
        )

        // Convert to FileItem objects
        let items = try contents.map { url in
            try createFileItem(from: url)
        }

        // Sort: directories first, then by name
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Synchronous version for faster initial load
    func listContentsSync(of url: URL, showHidden: Bool) throws -> [FileItem] {
        let resourceKeys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey,
            .isSymbolicLinkKey,
            .contentTypeKey,
            .typeIdentifierKey
        ]

        let options: FileManager.DirectoryEnumerationOptions = showHidden
            ? [.skipsSubdirectoryDescendants]
            : [.skipsSubdirectoryDescendants, .skipsHiddenFiles]

        let contents = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: resourceKeys,
            options: options
        )

        let items = try contents.map { url in
            try createFileItem(from: url)
        }

        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func createDirectory(at url: URL) async throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    }

    // MARK: - File Operations

    func copyItem(at source: URL, to destination: URL) async throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    func moveItem(at source: URL, to destination: URL) async throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }

    func deleteItem(at url: URL) async throws {
        try FileManager.default.removeItem(at: url)
    }

    func trashItem(at url: URL) async throws -> URL? {
        var resultURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultURL)
        return resultURL as URL?
    }

    func renameItem(at url: URL, to newName: String) async throws {
        let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        try FileManager.default.moveItem(at: url, to: newURL)
    }

    // MARK: - Connection

    func connect() async throws {
        // Local file system is always connected
        isConnected = true
    }

    func disconnect() async {
        // Local file system cannot be disconnected
    }
    
    // MARK: - Keep Alive
    
    func keepAlive() async throws -> Bool {
        // Local file system is always connected
        return true
    }

    // MARK: - Private Methods

    private func createFileItem(from url: URL) throws -> FileItem {
        // Get resource values
        let resourceValues = try url.resourceValues(forKeys: [
            .nameKey,
            .isDirectoryKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey,
            .isSymbolicLinkKey,
            .contentTypeKey,
            .typeIdentifierKey
        ])

        let name = resourceValues.name ?? url.lastPathComponent
        let isDirectory = resourceValues.isDirectory ?? false
        let isHidden = resourceValues.isHidden ?? false
        let size = UInt64(resourceValues.fileSize ?? 0)
        let modifiedDate = resourceValues.contentModificationDate ?? Date.distantPast
        let createdDate = resourceValues.creationDate ?? Date.distantPast
        let isSymlink = resourceValues.isSymbolicLink ?? false
        let contentType = resourceValues.contentType ?? (resourceValues.typeIdentifier.flatMap { UTType($0) })

        // Determine kind (file type description)
        let kind: String
        if let contentType = contentType {
            kind = contentType.localizedDescription ?? "Document"
        } else if isDirectory {
            kind = "Folder"
        } else {
            // Fallback based on extension
            let ext = url.pathExtension.lowercased()
            switch ext {
            case "app": kind = "Application"
            case "dmg": kind = "Disk Image"
            case "zip", "rar", "tar", "gz": kind = "Archive"
            case "pdf": kind = "PDF Document"
            case "txt", "md", "rtf": kind = "Text Document"
            case "jpg", "jpeg", "png", "gif", "heic", "tiff": kind = "Image"
            case "mp3", "wav", "aac", "flac", "m4a": kind = "Audio"
            case "mp4", "mov", "avi", "mkv": kind = "Video"
            case "swift", "h", "m", "mm", "cpp", "c", "py", "js", "ts", "rb", "go", "rs", "java", "kt": kind = "Source Code"
            case "json", "xml", "yaml", "yml", "plist": kind = "Configuration"
            case "doc", "docx": kind = "Word Document"
            case "xls", "xlsx": kind = "Spreadsheet"
            case "ppt", "pptx": kind = "Presentation"
            default: kind = "Document"
            }
        }

        return FileItem(
            url: url,
            name: name,
            isDirectory: isDirectory,
            isHidden: isHidden,
            size: size,
            modifiedDate: modifiedDate,
            createdDate: createdDate,
            isSymlink: isSymlink,
            kind: kind,
            contentType: contentType
        )
    }
}