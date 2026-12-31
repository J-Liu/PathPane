// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import Citadel

// MARK: - SFTP File System Provider

/// File system provider for SFTP servers using Citadel library
final class SFTPFileSystemProvider: FileSystemProvider, @unchecked Sendable {

    // MARK: - Properties

    var rootURL: URL
    let displayName: String
    private(set) var isConnected: Bool = false
    let isWritable: Bool = true  // SFTP is typically writable

    private let config: FileSystemConnectionConfig
    private var sshClient: SSHClient?
    private var sftpClient: SFTPClient?
    
    // MARK: - Initialization
    
    init(config: FileSystemConnectionConfig) {
        self.config = config
        self.rootURL = config.url ?? URL(fileURLWithPath: "/")
        self.displayName = config.displayName
        PPLog("SFTP: init - config.path = \(config.path ?? "nil")")
        PPLog("SFTP: init - config.url = \(config.url?.path ?? "nil")")
        PPLog("SFTP: init - rootURL = \(rootURL.path)")
    }
    
    // MARK: - Directory Operations
    
    func listContents(of url: URL, showHidden: Bool) async throws -> [FileItem] {
        PPLog("SFTP: listContents called for \(url.path)")
        guard isConnected, let sftp = sftpClient else {
            PPLog("SFTP: listContents - not connected")
            throw FileSystemProviderError.notConnected
        }
        
        let path = url.path
        PPLog("SFTP: listContents - listing \(path)")
        let names = try await sftp.listDirectory(atPath: path)
        PPLog("SFTP: listContents - got \(names.count) items")
        
        // names is [SFTPMessage.Name], each contains [SFTPPathComponent]
        var items: [FileItem] = []
        
        for name in names {
            for component in name.components {
                let name = component.filename
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                if !showHidden && name.hasPrefix(".") { continue }
                
                let attrs = component.attributes
                let isDirectory = Self.isDirectory(attrs)
                let isSymlink = Self.isSymlink(attrs)
                
                // Debug logging for directory detection
                if isDirectory {
                    PPLog("SFTP: \(name) is directory, permissions: \(attrs.permissions ?? 0)")
                }
                
                let fileUrl = url.appendingPathComponent(name)
                
                let item = FileItem(
                    url: fileUrl,
                    name: name,
                    isDirectory: isDirectory,
                    isHidden: name.hasPrefix("."),
                    size: attrs.size ?? 0,
                    modifiedDate: attrs.accessModificationTime?.modificationTime ?? Date.distantPast,
                    createdDate: Date.distantPast,
                    isSymlink: isSymlink,
                    kind: isDirectory ? "Folder" : "Document"
                )
                items.append(item)
            }
        }
        
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
    
    func createDirectory(at url: URL) async throws {
        guard isConnected, let sftp = sftpClient else {
            throw FileSystemProviderError.notConnected
        }
        
        let path = url.path
        try await sftp.createDirectory(atPath: path)
    }
    
    // MARK: - File Operations
    
    func copyItem(at source: URL, to destination: URL) async throws {
        // SFTP doesn't have native copy command
        throw FileSystemProviderError.operationNotSupported
    }
    
    func moveItem(at source: URL, to destination: URL) async throws {
        guard isConnected, let sftp = sftpClient else {
            throw FileSystemProviderError.notConnected
        }
        
        try await sftp.rename(at: source.path, to: destination.path)
    }
    
    func deleteItem(at url: URL) async throws {
        guard isConnected, let sftp = sftpClient else {
            throw FileSystemProviderError.notConnected
        }
        
        let path = url.path
        // Check if it's a directory or file
        let attrs = try await sftp.getAttributes(at: path)
        if Self.isDirectory(attrs) {
            try await sftp.rmdir(at: path)
        } else {
            try await sftp.remove(at: path)
        }
    }
    
    func trashItem(at url: URL) async throws -> URL? {
        // SFTP doesn't have trash
        throw FileSystemProviderError.operationNotSupported
    }
    
    func renameItem(at url: URL, to newName: String) async throws {
        let destPath = url.deletingLastPathComponent().appendingPathComponent(newName).path
        try await moveItem(at: url, to: URL(fileURLWithPath: destPath))
    }
    
    // MARK: - Connection
    
    func connect() async throws {
        guard !isConnected else {
            PPLog("SFTP: Already connected")
            return
        }
        
        let host = config.host
        let port = config.port ?? 22
        let username = config.username ?? ""
        let password = config.password ?? ""
        
        PPLog("SFTP: Connecting to \(host):\(port)")
        
        // Create SSH client
        PPLog("SFTP: Creating SSH client...")
        let client = try await SSHClient.connect(
            host: host,
            port: port,
            authenticationMethod: .passwordBased(username: username, password: password),
            hostKeyValidator: .acceptAnything(),
            reconnect: .never
        )
        PPLog("SFTP: SSH client connected")
        
        self.sshClient = client
        
        // Create SFTP client
        PPLog("SFTP: Opening SFTP...")
        let sftp = try await client.openSFTP()
        PPLog("SFTP: SFTP opened")
        self.sftpClient = sftp
        
        isConnected = true
        
        // Resolve ~ to actual home directory path
        if let path = config.path, path == "~" || path.hasPrefix("~/") {
            PPLog("SFTP: Resolving home directory path for \(path)")
            
            // Try different methods to find home directory
            var homePath: String?
            
            // Method 1: Try realpath with "~" (some servers support this)
            do {
                let resolved = try await sftp.getRealPath(atPath: "~")
                PPLog("SFTP: realpath('~') = \(resolved)")
                homePath = resolved
            } catch {
                PPLog("SFTP: realpath('~') failed: \(error)")
            }
            
            // Method 2: For root user, try /root
            if homePath == nil, config.username == "root" {
                do {
                    let attrs = try await sftp.getAttributes(at: "/root")
                    // Check if it's a directory
                    if Self.isDirectory(attrs) {
                        PPLog("SFTP: Found /root as home directory for root user")
                        homePath = "/root"
                    }
                } catch {
                    PPLog("SFTP: /root not accessible: \(error)")
                }
            }
            
            // Method 3: For regular users, try /home/username
            if homePath == nil, let username = config.username, username != "root" {
                let potentialHome = "/home/\(username)"
                do {
                    let attrs = try await sftp.getAttributes(at: potentialHome)
                    if Self.isDirectory(attrs) {
                        PPLog("SFTP: Found \(potentialHome) as home directory")
                        homePath = potentialHome
                    }
                } catch {
                    PPLog("SFTP: \(potentialHome) not accessible: \(error)")
                }
            }
            
            // Method 4: Try realpath(".") - current working directory might be home
            if homePath == nil {
                do {
                    let cwd = try await sftp.getRealPath(atPath: ".")
                    PPLog("SFTP: realpath('.') = \(cwd)")
                    // Check if this looks like a home directory
                    if cwd.contains("/home/") || cwd == "/root" || cwd.hasSuffix("/" + (config.username ?? "")) {
                        homePath = cwd
                    }
                } catch {
                    PPLog("SFTP: realpath('.') failed: \(error)")
                }
            }
            
            // Update rootURL with resolved path
            if let resolvedHome = homePath {
                var components = URLComponents()
                components.scheme = config.serverType.rawValue
                components.host = config.host
                if let port = config.port { components.port = port }
                if let username = config.username { components.user = username }
                
                if path == "~" {
                    components.path = resolvedHome
                } else {
                    // Replace ~/ with resolvedHome/
                    let subPath = String(path.dropFirst(2))
                    components.path = resolvedHome + "/" + subPath
                }
                self.rootURL = components.url ?? URL(fileURLWithPath: resolvedHome)
                PPLog("SFTP: Home directory resolved to \(rootURL.path)")
            } else {
                PPLog("SFTP: Could not resolve home directory, using path as-is")
            }
        }
        
        PPLog("SFTP: Connection complete, rootURL = \(rootURL.path)")
    }
    
    func disconnect() async {
        if let sftp = sftpClient {
            try? await sftp.close()
        }
        if let ssh = sshClient {
            try? await ssh.close()
        }
        sftpClient = nil
        sshClient = nil
        isConnected = false
    }
    
    // MARK: - Private Helpers
    
    private static func isDirectory(_ attrs: SFTPFileAttributes) -> Bool {
        guard let perms = attrs.permissions else { return false }
        // Unix file type is in the high 4 bits (0o170000 mask)
        // Directory is 0o040000
        return (perms & 0o170000) == 0o040000
    }
    
    private static func isSymlink(_ attrs: SFTPFileAttributes) -> Bool {
        guard let perms = attrs.permissions else { return false }
        // Symlink is 0o120000
        return (perms & 0o170000) == 0o120000
    }
}