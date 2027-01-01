// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Connection Key

/// Key for identifying a unique connection
/// Uses serverType + host + port + username (excludes path and password)
struct ConnectionKey: Hashable, Sendable {
    let serverType: FileSystemConnectionConfig.ServerType
    let host: String
    let port: Int?
    let username: String?
    
    init(config: FileSystemConnectionConfig) {
        self.serverType = config.serverType
        self.host = config.host
        self.port = config.port
        self.username = config.username
    }
}

// MARK: - Connection Entry

/// Entry in the connection pool with reference counting
final class ConnectionEntry: @unchecked Sendable {
    let provider: FileSystemProvider
    let config: FileSystemConnectionConfig
    private(set) var referenceCount: Int = 0
    
    init(provider: FileSystemProvider, config: FileSystemConnectionConfig) {
        self.provider = provider
        self.config = config
    }
    
    func increment() {
        referenceCount += 1
    }
    
    func decrement() -> Int {
        referenceCount -= 1
        return referenceCount
    }
}

// MARK: - Connection Manager

/// Manages shared remote file system connections
/// Provides connection pooling with reference counting
@MainActor
final class ConnectionManager {
    
    static let shared = ConnectionManager()
    
    /// Notification posted when active connections change
    static let activeConnectionsChanged = Notification.Name("PathPane.activeConnectionsChanged")
    
    // MARK: - Properties
    
    /// Active connections indexed by connection key
    private var connections: [ConnectionKey: ConnectionEntry] = [:]
    
    // MARK: - Initialization
    
    private init() {}
    
    // MARK: - Connection Management
    
    /// Get all active connections (for sidebar display)
    var activeConnections: [FileSystemConnectionConfig] {
        connections.values.filter { $0.provider.isConnected }.map { $0.config }
    }
    
    /// Get or create a connection for the given configuration
    /// - Parameter config: Connection configuration
    /// - Returns: File system provider for the connection
    /// - Note: Increments reference count
    func getProvider(for config: FileSystemConnectionConfig) throws -> FileSystemProvider {
        let key = ConnectionKey(config: config)
        
        // Check for existing connection
        if let entry = connections[key] {
            entry.increment()
            return entry.provider
        }
        
        // Create new connection
        let provider: FileSystemProvider
        switch config.serverType {
        case .local:
            provider = LocalFileSystemProvider()
        case .sftp:
            provider = SFTPFileSystemProvider(config: config)
        case .smb:
            provider = SMBFileSystemProvider(config: config)
        case .ftp:
            provider = FTPFileSystemProvider(config: config)
        }
        
        let entry = ConnectionEntry(provider: provider, config: config)
        entry.increment()
        connections[key] = entry
        
        return provider
    }
    
    /// Release a connection
    /// - Parameter config: Connection configuration
    /// - Note: Decrements reference count, disconnects when reaching zero
    func releaseConnection(for config: FileSystemConnectionConfig) async {
        let key = ConnectionKey(config: config)
        
        guard let entry = connections[key] else { return }
        
        let remainingCount = entry.decrement()
        
        if remainingCount <= 0 {
            // No more references, disconnect and remove
            await entry.provider.disconnect()
            connections.removeValue(forKey: key)
            NotificationCenter.default.post(name: Self.activeConnectionsChanged, object: nil)
        }
    }
    
    /// Connect a provider (establish connection)
    /// - Parameter provider: Provider to connect
    func connect(_ provider: FileSystemProvider) async throws {
        do {
            try await provider.connect()
            // Notify sidebar to refresh
            NotificationCenter.default.post(name: Self.activeConnectionsChanged, object: nil)
        } catch {
            // Connection failed, clean up the entry
            if let key = connections.first(where: { $0.value.provider === provider })?.key {
                connections.removeValue(forKey: key)
            }
            throw error
        }
    }
    
    /// Disconnect a specific connection (like ejecting a volume)
    /// - Parameter config: Connection configuration
    func disconnect(_ config: FileSystemConnectionConfig) async {
        let key = ConnectionKey(config: config)
        
        guard let entry = connections[key] else { return }
        
        await entry.provider.disconnect()
        connections.removeValue(forKey: key)
        NotificationCenter.default.post(name: Self.activeConnectionsChanged, object: nil)
    }
    
    /// Check if a connection is active
    /// - Parameter config: Connection configuration
    /// - Returns: True if connection exists and is connected
    func isConnected(for config: FileSystemConnectionConfig) -> Bool {
        let key = ConnectionKey(config: config)
        guard let entry = connections[key] else { return false }
        return entry.provider.isConnected
    }
    
    /// Get provider if connection exists
    /// - Parameter config: Connection configuration
    /// - Returns: Provider if exists, nil otherwise
    func getExistingProvider(for config: FileSystemConnectionConfig) -> FileSystemProvider? {
        let key = ConnectionKey(config: config)
        return connections[key]?.provider
    }
    
    /// Get config for an active connection by key
    func getConfig(for key: ConnectionKey) -> FileSystemConnectionConfig? {
        return connections[key]?.config
    }
}