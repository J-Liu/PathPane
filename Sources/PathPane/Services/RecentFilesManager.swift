// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import AppKit

// MARK: - Recent Files Manager

@MainActor
class RecentFilesManager {
    
    // MARK: - Singleton
    
    static let shared = RecentFilesManager()
    
    // MARK: - Properties
    
    private let defaults = UserDefaults.standard
    private let maxRecentItems = 50
    
    private let recentFilesKey = "recentFiles"
    private let recentFoldersKey = "recentFolders"
    
    private(set) var recentFiles: [URL] = []
    private(set) var recentFolders: [URL] = []
    
    // MARK: - Initialization
    
    private init() {
        loadRecentItems()
    }
    
    // MARK: - Loading
    
    private func loadRecentItems() {
        if let paths = defaults.array(forKey: recentFilesKey) as? [String] {
            recentFiles = paths.compactMap { path in
                let url = URL(fileURLWithPath: path)
                return FileManager.default.fileExists(atPath: path) ? url : nil
            }
        }
        
        if let paths = defaults.array(forKey: recentFoldersKey) as? [String] {
            recentFolders = paths.compactMap { path in
                let url = URL(fileURLWithPath: path)
                return FileManager.default.fileExists(atPath: path) ? url : nil
            }
        }
    }
    
    // MARK: - Adding Items
    
    func addRecentFile(_ url: URL) {
        // Remove if already exists
        recentFiles.removeAll { $0 == url }
        
        // Add to beginning
        recentFiles.insert(url, at: 0)
        
        // Trim to max
        if recentFiles.count > maxRecentItems {
            recentFiles = Array(recentFiles.prefix(maxRecentItems))
        }
        
        saveRecentFiles()
    }
    
    func addRecentFolder(_ url: URL) {
        // Remove if already exists
        recentFolders.removeAll { $0 == url }
        
        // Add to beginning
        recentFolders.insert(url, at: 0)
        
        // Trim to max
        if recentFolders.count > maxRecentItems {
            recentFolders = Array(recentFolders.prefix(maxRecentItems))
        }
        
        saveRecentFolders()
    }
    
    // MARK: - Getting Items
    
    func getAllRecentItems() -> [URL] {
        var items: [URL] = []
        var seen = Set<String>()
        
        // Interleave files and folders
        let maxCount = max(recentFiles.count, recentFolders.count)
        for i in 0..<maxCount {
            if i < recentFolders.count {
                let url = recentFolders[i]
                if seen.insert(url.path).inserted {
                    items.append(url)
                }
            }
            if i < recentFiles.count {
                let url = recentFiles[i]
                if seen.insert(url.path).inserted {
                    items.append(url)
                }
            }
        }
        
        return items
    }
    
    func getRecentFiles(withExtension ext: String? = nil) -> [URL] {
        if let ext = ext {
            return recentFiles.filter { $0.pathExtension.lowercased() == ext.lowercased() }
        }
        return recentFiles
    }
    
    func getRecentFolders() -> [URL] {
        return recentFolders
    }
    
    // MARK: - Clearing
    
    func clearRecentFiles() {
        recentFiles.removeAll()
        saveRecentFiles()
    }
    
    func clearRecentFolders() {
        recentFolders.removeAll()
        saveRecentFolders()
    }
    
    func clearAll() {
        clearRecentFiles()
        clearRecentFolders()
    }
    
    // MARK: - Saving
    
    private func saveRecentFiles() {
        let paths = recentFiles.map { $0.path }
        defaults.set(paths, forKey: recentFilesKey)
    }
    
    private func saveRecentFolders() {
        let paths = recentFolders.map { $0.path }
        defaults.set(paths, forKey: recentFoldersKey)
    }
}