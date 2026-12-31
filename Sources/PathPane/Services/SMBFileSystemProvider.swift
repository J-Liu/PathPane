// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import SMBClient

// MARK: - SMB Error

enum SMBError: LocalizedError {
    case timeout
    case noDiskShares
    
    var errorDescription: String? {
        switch self {
        case .timeout:
            return "Connection timed out. Please check if the server is reachable."
        case .noDiskShares:
            return "No shared folders found on this server."
        }
    }
}

// MARK: - SMB File System Provider

/// File system provider for SMB/CIFS shares using SMBClient library
final class SMBFileSystemProvider: FileSystemProvider, @unchecked Sendable {

    // MARK: - Properties

    private(set) var rootURL: URL  // Updated after connection when share is auto-selected
    let displayName: String
    private(set) var isConnected: Bool = false
    let isWritable: Bool = true  // SMB is typically writable

    private let config: FileSystemConnectionConfig
    private var client: SMBClient?
    private var connectedShare: String?
    
    /// The connected share name (for reconnection)
    var connectedShareName: String? { connectedShare }
    
    // MARK: - Initialization
    
    init(config: FileSystemConnectionConfig) {
        self.config = config
        // Build SMB URL
        var urlComponents = URLComponents()
        urlComponents.scheme = "smb"
        urlComponents.host = config.host
        if let path = config.path {
            urlComponents.path = path
        }
        self.rootURL = urlComponents.url ?? URL(fileURLWithPath: "/")
        self.displayName = "SMB: \(config.host)"
    }
    
    // MARK: - Directory Operations
    
    func listContents(of url: URL, showHidden: Bool) async throws -> [FileItem] {
        guard isConnected, let client = client else {
            throw FileSystemProviderError.notConnected
        }
        
        let path = url.path
        let files = try await client.listDirectory(path: path)
        
        return files.compactMap { file -> FileItem? in
            let name = file.name
            guard !name.isEmpty, name != ".", name != ".." else { return nil }
            if !showHidden && file.isHidden { return nil }
            
            let isDirectory = file.isDirectory
            let fileUrl = url.appendingPathComponent(name)
            
            return FileItem(
                url: fileUrl,
                name: name,
                isDirectory: isDirectory,
                isHidden: file.isHidden,
                size: file.size,
                modifiedDate: file.lastWriteTime,
                createdDate: file.creationTime,
                isSymlink: false,
                kind: isDirectory ? "Folder" : "Document"
            )
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
    
    func createDirectory(at url: URL) async throws {
        guard isConnected, let client = client else {
            throw FileSystemProviderError.notConnected
        }
        
        try await client.createDirectory(path: url.path)
    }
    
    // MARK: - File Operations
    
    func copyItem(at source: URL, to destination: URL) async throws {
        // SMB doesn't have native copy command
        throw FileSystemProviderError.operationNotSupported
    }
    
    func moveItem(at source: URL, to destination: URL) async throws {
        guard isConnected, let client = client else {
            throw FileSystemProviderError.notConnected
        }
        
        try await client.move(from: source.path, to: destination.path)
    }
    
    func deleteItem(at url: URL) async throws {
        guard isConnected, let client = client else {
            throw FileSystemProviderError.notConnected
        }
        
        // Check if it's a directory or file
        let fileStat = try await client.fileStat(path: url.path)
        if fileStat.isDirectory {
            try await client.deleteDirectory(path: url.path)
        } else {
            try await client.deleteFile(path: url.path)
        }
    }
    
    func trashItem(at url: URL) async throws -> URL? {
        // SMB doesn't have trash
        throw FileSystemProviderError.operationNotSupported
    }
    
    func renameItem(at url: URL, to newName: String) async throws {
        let destPath = url.deletingLastPathComponent().appendingPathComponent(newName).path
        try await moveItem(at: url, to: URL(fileURLWithPath: destPath))
    }
    
    // MARK: - Connection
    
    func connect() async throws {
        guard !isConnected else { return }
        
        let host = config.host
        let username = config.username
        let password = config.password
        
        PPLog("SMB: Connecting to \(host)")
        
        // Create client
        let client = SMBClient(host: host)
        
        // Login
        PPLog("SMB: Logging in with username: \(username ?? "nil")")
        try await client.login(username: username, password: password)
        PPLog("SMB: Login successful")
        
        // Connect to share (use path as share name, or first available share)
        let shareName = config.path?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        PPLog("SMB: Attempting to connect to share: '\(shareName)' (empty = auto-select)")
        
        if !shareName.isEmpty {
            PPLog("SMB: Connecting to specified share: \(shareName)")
            try await client.connectShare(shareName)
            self.connectedShare = shareName
        } else {
            // List shares and connect to the first disk share
            PPLog("SMB: Listing available shares...")
            let shares = try await client.listShares()
            PPLog("SMB: Found \(shares.count) shares: \(shares.map { $0.name })")
            
            if let firstShare = shares.first(where: { $0.type == .diskTree || $0.type.isEmpty }) {
                PPLog("SMB: Auto-connecting to share: \(firstShare.name)")
                try await client.connectShare(firstShare.name)
                self.connectedShare = firstShare.name
                // rootURL should be "/" (share root), the share name is tracked in connectedShare
                self.rootURL = URL(fileURLWithPath: "/")
            } else {
                PPLog("SMB: No disk shares found")
                throw SMBError.noDiskShares
            }
        }
        
        self.client = client
        isConnected = true
        PPLog("SMB: Connection complete, connected to share: \(self.connectedShare ?? "nil")")
        PPLog("SMB: rootURL = \(self.rootURL.path)")
    }
    
    func disconnect() async {
        if let client = client {
            _ = try? await client.disconnectShare()
            _ = try? await client.logoff()
        }
        client = nil
        connectedShare = nil
        isConnected = false
    }
}