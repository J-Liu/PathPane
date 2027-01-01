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

    // MARK: - Initialization

    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser, provider: FileSystemProvider? = nil, config: FileSystemConnectionConfig? = nil) {
        self.id = UUID()
        self.connectionConfig = config
        
        if let provider = provider {
            // Use existing provider from ConnectionManager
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
    
    // Note: No deinit - connection is managed by ConnectionManager
    // Connection persists until explicitly disconnected via sidebar or Cmd+E
}