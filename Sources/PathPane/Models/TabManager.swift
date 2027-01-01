// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Tab Manager

@MainActor
class TabManager {
    
    // MARK: - Properties
    
    private(set) var tabs: [Tab] = []
    private(set) var activeTabIndex: Int = 0
    
    // MARK: - Initialization

    /// Initialize for a new window - uses newWindowURL setting
    init(forNewWindow: Bool = true) {
        // Use default new window location
        let initialURL = SettingsManager.shared.newWindowURL
        let initialTab = Tab(initialURL: initialURL)
        tabs = [initialTab]
    }

    /// Initialize with a specific URL and optional connection config
    init(url: URL, provider: FileSystemProvider? = nil, config: FileSystemConnectionConfig? = nil) {
        let initialTab: Tab
        if let provider = provider {
            initialTab = Tab(initialURL: url, provider: provider, config: config)
        } else if let config = config {
            initialTab = Tab(initialURL: url, config: config)
        } else {
            initialTab = Tab(initialURL: url)
        }
        tabs = [initialTab]
    }

    // MARK: - Tab Management

    var activeTab: Tab? {
        guard activeTabIndex >= 0 && activeTabIndex < tabs.count else { return nil }
        return tabs[activeTabIndex]
    }

    /// Create a new tab with URL and optional provider
    func createNewTab(url: URL, provider: FileSystemProvider? = nil) {
        let newTab = Tab(initialURL: url, provider: provider)
        tabs.append(newTab)
        activeTabIndex = tabs.count - 1
    }
    
    /// Create a new tab with connection config
    func createNewTab(url: URL, config: FileSystemConnectionConfig) {
        let newTab = Tab(initialURL: url, config: config)
        tabs.append(newTab)
        activeTabIndex = tabs.count - 1
    }
    
    /// Create a new tab, inheriting connection from current tab
    func createNewTabInheritingConnection() {
        let currentTab = activeTab
        let currentURL = currentTab?.directoryState.currentURL ?? SettingsManager.shared.newTabURL(currentURL: nil)
        
        let newTab: Tab
        if let config = currentTab?.connectionConfig {
            // Inherit connection config, reuse provider from ConnectionManager
            do {
                let provider = try ConnectionManager.shared.getProvider(for: config)
                newTab = Tab(initialURL: currentURL, provider: provider, config: config)
            } catch {
                newTab = Tab(initialURL: currentURL)
            }
        } else {
            // Local or no connection
            newTab = Tab(initialURL: currentURL)
        }
        
        tabs.append(newTab)
        activeTabIndex = tabs.count - 1
    }
    
    func closeTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        
        // Don't close if only one tab
        if tabs.count <= 1 {
            return
        }
        
        // Note: Don't release connection - it's managed by ConnectionManager
        // Connection persists until explicitly disconnected via sidebar or Cmd+E
        
        tabs.remove(at: index)
        
        // Adjust active tab index
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        } else if activeTabIndex == index {
            // Keep at same index if it was the closed tab
            // This will show the next tab
        }
    }
    
    func switchToTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        activeTabIndex = index
    }
    
    func nextTab() {
        let nextIndex = (activeTabIndex + 1) % tabs.count
        switchToTab(at: nextIndex)
    }
    
    func previousTab() {
        let prevIndex = (activeTabIndex - 1 + tabs.count) % tabs.count
        switchToTab(at: prevIndex)
    }
    
    /// Move a tab from one position to another
    func moveTab(from oldIndex: Int, to newIndex: Int) {
        guard oldIndex >= 0 && oldIndex < tabs.count,
              newIndex >= 0 && newIndex < tabs.count,
              oldIndex != newIndex else { return }
        
        let tab = tabs.remove(at: oldIndex)
        tabs.insert(tab, at: newIndex)
        
        // Update active tab index
        if activeTabIndex == oldIndex {
            activeTabIndex = newIndex
        } else if oldIndex < activeTabIndex && newIndex >= activeTabIndex {
            activeTabIndex -= 1
        } else if oldIndex > activeTabIndex && newIndex <= activeTabIndex {
            activeTabIndex += 1
        }
    }
}