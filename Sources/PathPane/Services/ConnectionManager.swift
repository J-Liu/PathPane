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
    private(set) var referenceCount: Int = 0
    
    init(provider: FileSystemProvider) {
        self.provider = provider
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
    
    // MARK: - Properties
    
    /// Active connections indexed by connection key
    private var connections: [ConnectionKey: ConnectionEntry] = [:]
    
    /// Saved connections for sidebar (persisted across sessions)
    private(set) var savedConnections: [FileSystemConnectionConfig] = []
    
    // MARK: - Initialization
    
    private init() {
        loadSavedConnections()
    }
    
    // MARK: - Connection Management
    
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
        
        let entry = ConnectionEntry(provider: provider)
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
        }
    }
    
    /// Connect a provider (establish connection)
    /// - Parameter provider: Provider to connect
    func connect(_ provider: FileSystemProvider) async throws {
        try await provider.connect()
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
    
    // MARK: - Saved Connections (Sidebar)
    
    /// Notification posted when saved connections change
    static let savedConnectionsChanged = Notification.Name("PathPane.savedConnectionsChanged")
    
    /// Save a connection configuration for sidebar
    func saveConnection(_ config: FileSystemConnectionConfig) {
        // Avoid duplicates
        let key = ConnectionKey(config: config)
        if savedConnections.contains(where: { ConnectionKey(config: $0) == key }) {
            return
        }
        savedConnections.append(config)
        persistSavedConnections()
        NotificationCenter.default.post(name: Self.savedConnectionsChanged, object: nil)
    }
    
    /// Remove a saved connection
    func removeSavedConnection(_ config: FileSystemConnectionConfig) {
        let key = ConnectionKey(config: config)
        savedConnections.removeAll { ConnectionKey(config: $0) == key }
        persistSavedConnections()
        NotificationCenter.default.post(name: Self.savedConnectionsChanged, object: nil)
    }
    
    /// Update a saved connection
    func updateSavedConnection(_ oldConfig: FileSystemConnectionConfig, newConfig: FileSystemConnectionConfig) {
        let key = ConnectionKey(config: oldConfig)
        if let index = savedConnections.firstIndex(where: { ConnectionKey(config: $0) == key }) {
            savedConnections[index] = newConfig
            persistSavedConnections()
        }
    }
    
    // MARK: - Persistence
    
    private let savedConnectionsKey = "savedConnections"
    
    private func loadSavedConnections() {
        guard let data = UserDefaults.standard.data(forKey: savedConnectionsKey),
              let configs = try? JSONDecoder().decode([FileSystemConnectionConfig].self, from: data) else {
            return
        }
        savedConnections = configs
    }
    
    private func persistSavedConnections() {
        guard let data = try? JSONEncoder().encode(savedConnections) else { return }
        UserDefaults.standard.set(data, forKey: savedConnectionsKey)
    }
}