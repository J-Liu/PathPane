// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Tab Model

/// A tab represents an independent navigation context with its own connection.
/// Each tab can belong to a different file system connection (local, SMB, SFTP, etc.).
@MainActor
class Tab {

    // MARK: - Properties

    /// Unique identifier for this tab
    let id: UUID
    
    /// The directory state for this tab (manages current directory, file list, navigation history)
    var directoryState: DirectoryState
    
    /// The connection configuration for this tab (nil = local)
    var connectionConfig: FileSystemConnectionConfig?
    
    /// Whether this tab is connected to a remote file system
    var isRemote: Bool {
        return connectionConfig != nil && directoryState.isNetworkProvider
    }

    // MARK: - Initialization

    /// Create a tab with an existing provider (for inheriting connections)
    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser, provider: FileSystemProvider? = nil, config: FileSystemConnectionConfig? = nil) {
        self.id = UUID()
        self.connectionConfig = config
        self.directoryState = DirectoryState(initialURL: initialURL, provider: provider)
    }
    
    /// Create a tab by inheriting from another tab's connection
    init(inheritingFrom sourceTab: Tab, initialURL: URL? = nil) {
        self.id = UUID()
        self.connectionConfig = sourceTab.connectionConfig
        
        // Inherit the provider if available
        if let config = sourceTab.connectionConfig {
            // Try to get provider from ConnectionManager
            if let provider = try? ConnectionManager.shared.getProvider(for: config) {
                let url = initialURL ?? provider.rootURL
                self.directoryState = DirectoryState(initialURL: url, provider: provider)
            } else {
                // Fallback to local
                let url = initialURL ?? FileManager.default.homeDirectoryForCurrentUser
                self.directoryState = DirectoryState(initialURL: url, provider: nil)
                self.connectionConfig = nil
            }
        } else {
            // Local tab
            let url = initialURL ?? sourceTab.directoryState.currentURL
            self.directoryState = DirectoryState(initialURL: url, provider: nil)
        }
    }
    
    // MARK: - Connection Management
    
    /// Switch this tab to a different connection
    /// - Parameters:
    ///   - config: New connection config (nil for local)
    ///   - path: Optional path to navigate to
    func switchConnection(to config: FileSystemConnectionConfig?, path: String? = nil) {
        // Determine the new provider
        let newProvider: FileSystemProvider?
        if let config = config {
            // Get or create connection from ConnectionManager
            newProvider = try? ConnectionManager.shared.getProvider(for: config)
        } else {
            newProvider = nil  // Local
        }
        
        // Determine the new URL
        let newURL: URL
        if let path = path, !path.isEmpty {
            newURL = URL(fileURLWithPath: path)
        } else if let provider = newProvider {
            newURL = provider.rootURL
        } else {
            newURL = FileManager.default.homeDirectoryForCurrentUser
        }
        
        // Update the tab's state
        self.connectionConfig = config
        self.directoryState = DirectoryState(initialURL: newURL, provider: newProvider)
    }
    
    /// Navigate to a URL within the current connection
    /// - Parameter url: URL to navigate to
    func navigate(to url: URL) {
        directoryState.load(url: url)
    }
    
    // Note: No deinit - connection is managed by ConnectionManager
    // Connection persists until explicitly disconnected via sidebar or Cmd+E
}