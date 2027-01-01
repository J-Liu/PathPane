// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Tab Model

@MainActor
class Tab {

    // MARK: - Properties

    let id: UUID
    let directoryState: DirectoryState
    let connectionConfig: FileSystemConnectionConfig?
    
    /// Unique key for the connection (for reference counting)
    let connectionKey: ConnectionKey?

    // MARK: - Initialization

    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser, provider: FileSystemProvider? = nil, config: FileSystemConnectionConfig? = nil) {
        self.id = UUID()
        self.connectionConfig = config
        self.connectionKey = config.map { ConnectionKey(config: $0) }
        
        if let provider = provider {
            // Use existing provider (from ConnectionManager)
            self.directoryState = DirectoryState(initialURL: initialURL, provider: provider)
        } else if let config = config {
            // Get provider from ConnectionManager
            do {
                let provider = try ConnectionManager.shared.getProvider(for: config)
                self.directoryState = DirectoryState(initialURL: initialURL, provider: provider)
            } catch {
                // Fallback to local
                self.directoryState = DirectoryState(initialURL: initialURL, provider: nil)
            }
        } else {
            // Local file system
            self.directoryState = DirectoryState(initialURL: initialURL, provider: nil)
        }
    }
    
    deinit {
        // Release connection when tab is deallocated
        if let config = connectionConfig {
            Task { @MainActor in
                await ConnectionManager.shared.releaseConnection(for: config)
            }
        }
    }
}