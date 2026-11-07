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
    
    init() {
        // Use default new tab location
        let initialURL = SettingsManager.shared.newTabURL
        let initialTab = Tab(initialURL: initialURL)
        tabs = [initialTab]
    }
    
    init(url: URL, provider: FileSystemProvider? = nil) {
        // Initialize with specific URL
        let initialTab = Tab(initialURL: url, provider: provider)
        tabs = [initialTab]
    }
    
    // MARK: - Tab Management
    
    var activeTab: Tab? {
        guard activeTabIndex >= 0 && activeTabIndex < tabs.count else { return nil }
        return tabs[activeTabIndex]
    }
    
    func createNewTab(url: URL? = nil, provider: FileSystemProvider? = nil) {
        let tabURL = url ?? SettingsManager.shared.newTabURL
        let newTab = Tab(initialURL: tabURL, provider: provider)
        tabs.append(newTab)
        activeTabIndex = tabs.count - 1
    }
    
    func closeTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        
        // Don't close if only one tab
        if tabs.count <= 1 {
            return
        }
        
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
}