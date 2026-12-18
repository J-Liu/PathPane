// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import UniformTypeIdentifiers

// MARK: - File Item Model

struct FileItem: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let name: String
    let isDirectory: Bool
    let isHidden: Bool
    let size: UInt64
    let modifiedDate: Date
    let createdDate: Date
    let isSymlink: Bool
    let kind: String
    let contentType: UTType?
    
    // MARK: - Initialization

    init(url: URL, name: String, isDirectory: Bool, isHidden: Bool, size: UInt64, modifiedDate: Date, createdDate: Date, isSymlink: Bool, kind: String, contentType: UTType? = nil) {
        self.id = UUID()
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isHidden = isHidden
        self.size = size
        self.modifiedDate = modifiedDate
        self.createdDate = createdDate
        self.isSymlink = isSymlink
        self.kind = kind
        self.contentType = contentType
    }

    /// Create FileItem from URL, automatically fetching file attributes
    init?(url: URL) {
        self.id = UUID()
        self.url = url

        do {
            let resourceValues = try url.resourceValues(forKeys: [
                .nameKey, .isDirectoryKey, .isHiddenKey, .fileSizeKey,
                .contentModificationDateKey, .creationDateKey, .isSymbolicLinkKey,
                .contentTypeKey, .typeIdentifierKey
            ])

            self.name = resourceValues.name ?? url.lastPathComponent
            self.isDirectory = resourceValues.isDirectory ?? false
            self.isHidden = resourceValues.isHidden ?? false
            self.size = UInt64(resourceValues.fileSize ?? 0)
            self.modifiedDate = resourceValues.contentModificationDate ?? Date.distantPast
            self.createdDate = resourceValues.creationDate ?? Date.distantPast
            self.isSymlink = resourceValues.isSymbolicLink ?? false
            self.contentType = resourceValues.contentType ?? (resourceValues.typeIdentifier.flatMap { UTType($0) })

            // Determine kind
            if let contentType = self.contentType {
                kind = contentType.localizedDescription ?? "Document"
            } else if isDirectory {
                kind = "Folder"
            } else {
                kind = url.pathExtension.isEmpty ? "Document" : url.pathExtension.uppercased()
            }
        } catch {
            return nil
        }
    }
    
    // MARK: - Convenience Properties
    
    /// File extension (without dot)
    var fileExtension: String {
        url.pathExtension
    }
    
    /// Whether the item is a package (directory that appears as a file)
    var isPackage: Bool {
        isDirectory && !url.pathExtension.isEmpty
    }

    /// Whether the item is an application bundle
    var isApplication: Bool {
        if let contentType = contentType {
            return contentType.conforms(to: .application)
        }
        // Fallback: check extension
        return url.pathExtension.lowercased() == "app"
    }
    
    /// Formatted file size
    var formattedSize: String {
        if isDirectory {
            return "--"
        }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(size))
    }
    
    /// Formatted modification date
    var formattedModifiedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: modifiedDate)
    }
    
    /// Formatted creation date
    var formattedCreatedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: createdDate)
    }
    
    // MARK: - Hashable
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(url)
    }
    
    static func == (lhs: FileItem, rhs: FileItem) -> Bool {
        lhs.url == rhs.url
    }
}