// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - FTP File System Provider

/// File system provider for FTP servers using URLSession
final class FTPFileSystemProvider: FileSystemProvider, @unchecked Sendable {

    // MARK: - Properties

    let rootURL: URL
    let displayName: String
    private(set) var isConnected: Bool = false
    var isWritable: Bool { config.username != nil && config.password != nil }  // FTP is writable only with credentials

    private let config: FileSystemConnectionConfig
    private var session: URLSession?
    
    // MARK: - Initialization
    
    init(config: FileSystemConnectionConfig) {
        self.config = config
        
        // Build FTP URL with credentials embedded for anonymous login support
        var urlComponents = URLComponents()
        urlComponents.scheme = "ftp"
        urlComponents.host = config.host
        if let port = config.port {
            urlComponents.port = port
        }
        // Embed credentials in URL for anonymous FTP support
        if let username = config.username, !username.isEmpty {
            urlComponents.user = username
            if let password = config.password {
                urlComponents.password = password
            }
        } else {
            // Anonymous FTP
            urlComponents.user = "anonymous"
            urlComponents.password = "ftp@example.com"
        }
        if let path = config.path {
            urlComponents.path = path
        } else {
            urlComponents.path = "/"
        }
        self.rootURL = urlComponents.url ?? URL(fileURLWithPath: "/")
        self.displayName = config.displayName
        
        // Create URLSession with credential handling
        let delegate = FTPSessionDelegate(config: config)
        self.session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
    }
    
    // MARK: - Directory Operations
    
    func listContents(of url: URL, showHidden: Bool) async throws -> [FileItem] {
        let fileManager = FileManager()
        var items: [FileItem] = []

        do {
            // Use options to not follow symlinks when getting properties
            let contents = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [
                .isDirectoryKey,
                .fileSizeKey,
                .contentModificationDateKey,
                .isHiddenKey,
                .isSymbolicLinkKey
            ], options: showHidden ? [] : [.skipsHiddenFiles])

            for itemUrl in contents {
                // Get symlink status without following it
                let resourceValues = try itemUrl.resourceValues(forKeys: [
                    .isDirectoryKey,
                    .fileSizeKey,
                    .contentModificationDateKey,
                    .isHiddenKey,
                    .isSymbolicLinkKey
                ])

                let name = itemUrl.lastPathComponent
                let isSymlink = resourceValues.isSymbolicLink ?? false
                var isDirectory = resourceValues.isDirectory ?? false
                let size = resourceValues.fileSize ?? 0
                let modifiedDate = resourceValues.contentModificationDate ?? Date.distantPast
                let isHidden = resourceValues.isHidden ?? false

                // For symlinks, the isDirectory from resourceValues might not follow the link
                // We need to check if the target is a directory
                if isSymlink {
                    do {
                        let targetAttrs = try itemUrl.resourceValues(forKeys: [.isDirectoryKey])
                        isDirectory = targetAttrs.isDirectory ?? false
                    } catch { }
                }

                let item = FileItem(
                    url: itemUrl,
                    name: name,
                    isDirectory: isDirectory,
                    isHidden: isHidden,
                    size: UInt64(size),
                    modifiedDate: modifiedDate,
                    createdDate: Date.distantPast,
                    isSymlink: isSymlink,
                    kind: isDirectory ? "Folder" : "Document"
                )
                items.append(item)
            }
        } catch {
            throw error
        }
        
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
    
    func createDirectory(at url: URL) async throws {
        guard let session = session else {
            throw FileSystemProviderError.notConnected
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "MKD"
        
        let (_, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 || httpResponse.statusCode == 257 else {
            throw FileSystemProviderError.itemNotFound
        }
    }
    
    // MARK: - File Operations
    
    func copyItem(at source: URL, to destination: URL) async throws {
        // FTP doesn't have native copy command
        throw FileSystemProviderError.operationNotSupported
    }
    
    func moveItem(at source: URL, to destination: URL) async throws {
        guard let session = session else {
            throw FileSystemProviderError.notConnected
        }
        
        var request = URLRequest(url: source)
        request.httpMethod = "RNFR"
        
        // Rename: first RNFR (rename from), then RNTO (rename to)
        let (_, response1) = try await session.data(for: request)
        
        guard let httpResponse1 = response1 as? HTTPURLResponse,
              httpResponse1.statusCode == 350 else {
            throw FileSystemProviderError.itemNotFound
        }
        
        // Now send RNTO
        var request2 = URLRequest(url: destination)
        request2.httpMethod = "RNTO"
        
        let (_, response2) = try await session.data(for: request2)
        
        guard let httpResponse2 = response2 as? HTTPURLResponse,
              httpResponse2.statusCode == 250 else {
            throw FileSystemProviderError.itemNotFound
        }
    }
    
    func deleteItem(at url: URL) async throws {
        guard let session = session else {
            throw FileSystemProviderError.notConnected
        }
        
        // Try to delete as file first, if fails try as directory
        var request = URLRequest(url: url)
        request.httpMethod = "DELE"
        
        let (_, response) = try await session.data(for: request)
        
        if let httpResponse = response as? HTTPURLResponse,
           httpResponse.statusCode == 250 {
            return // Successfully deleted as file
        }
        
        // Try as directory
        request.httpMethod = "RMD"
        
        let (_, response2) = try await session.data(for: request)
        
        guard let httpResponse2 = response2 as? HTTPURLResponse,
              httpResponse2.statusCode == 250 else {
            throw FileSystemProviderError.itemNotFound
        }
    }
    
    func trashItem(at url: URL) async throws -> URL? {
        // FTP doesn't have trash
        throw FileSystemProviderError.operationNotSupported
    }
    
    func renameItem(at url: URL, to newName: String) async throws {
        let destPath = url.deletingLastPathComponent().appendingPathComponent(newName)
        try await moveItem(at: url, to: destPath)
    }
    
    // MARK: - Connection
    
    func connect() async throws {
        guard !isConnected else { return }

        // Test connection by listing root
        do {
            _ = try await listContents(of: rootURL, showHidden: false)
            isConnected = true
        } catch {
            throw FileSystemProviderError.notConnected
        }
    }
    
    func disconnect() async {
        session?.invalidateAndCancel()
        session = nil
        isConnected = false
    }
    
    // MARK: - Keep Alive
    
    func keepAlive() async throws -> Bool {
        guard isConnected, let session = session else {
            return false
        }
        
        // Send PWD command as keep-alive
        var request = URLRequest(url: rootURL)
        request.httpMethod = "PWD"
        
        let (_, response) = try await session.data(for: request)
        
        if let httpResponse = response as? HTTPURLResponse {
            // PWD returns 257 on success
            return httpResponse.statusCode == 257
        }
        return false
    }
    
    // MARK: - Private Methods
    
    private func parseListOutput(_ output: String, baseURL: URL, showHidden: Bool) -> [FileItem] {
        var items: [FileItem] = []
        
        let lines = output.components(separatedBy: "\n")
        for line in lines {
            guard !line.isEmpty else { continue }
            
            // Parse FTP dir output
            // Format: permissions links owner group size month day time/year name
            // Or: -rw-r--r--   1 owner group      12345 Jan  1 12:00 filename
            let components = line.split(separator: " ", omittingEmptySubsequences: true)
            guard components.count >= 9 else { continue }
            
            let permissions = String(components[0])
            let isDirectory = permissions.hasPrefix("d")
            let isSymlink = permissions.hasPrefix("l")
            
            // Size is at index 4
            guard let fileSize = UInt64(String(components[4])) else { continue }
            
            // Name is the last component
            let name = components.suffix(1).first.map(String.init) ?? ""
            guard !name.isEmpty, name != ".", name != ".." else { continue }
            
            // Check if hidden
            let isHidden = name.hasPrefix(".")
            if !showHidden && isHidden { continue }
            
            // Try to parse date
            var modificationDate: Date? = nil
            if let monthIdx = components.indices.first(where: { $0 >= 5 }),
               monthIdx + 2 < components.count {
                let month = String(components[monthIdx])
                let day = String(components[monthIdx + 1])
                let timeOrYear = String(components[monthIdx + 2])
                
                // Try to parse date string
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "MMM d yyyy"
                if let date = dateFormatter.date(from: "\(month) \(day) \(timeOrYear)") {
                    modificationDate = date
                } else {
                    dateFormatter.dateFormat = "MMM d HH:mm"
                    if let date = dateFormatter.date(from: "\(month) \(day) \(timeOrYear)") {
                        modificationDate = date
                    }
                }
            }
            
            let url = baseURL.appendingPathComponent(name)
            
            let kind = isDirectory ? "Folder" : "Document"
            
            let item = FileItem(
                url: url,
                name: name,
                isDirectory: isDirectory,
                isHidden: isHidden,
                size: fileSize,
                modifiedDate: modificationDate ?? Date.distantPast,
                createdDate: Date.distantPast,
                isSymlink: isSymlink,
                kind: kind
            )
            
            items.append(item)
        }
        
        // Sort: directories first, then by name
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

// MARK: - FTP Session Delegate

private final class FTPSessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, Sendable {
    private let config: FileSystemConnectionConfig
    
    init(config: FileSystemConnectionConfig) {
        self.config = config
    }
    
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Handle FTP authentication
        let username = config.username?.isEmpty == false ? config.username! : "anonymous"
        let password = config.password?.isEmpty == false ? config.password! : "ftp@example.com"
        let credential = URLCredential(user: username, password: password, persistence: .forSession)
        completionHandler(.useCredential, credential)
    }
    
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Handle task-level authentication
        let username = config.username?.isEmpty == false ? config.username! : "anonymous"
        let password = config.password?.isEmpty == false ? config.password! : "ftp@example.com"
        let credential = URLCredential(user: username, password: password, persistence: .forSession)
        completionHandler(.useCredential, credential)
    }
}