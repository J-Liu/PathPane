// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Directory State Notifications

extension Notification.Name {
    static let directoryStateItemsDidChange = Notification.Name("DirectoryStateItemsDidChange")
    static let directoryStateURLDidChange = Notification.Name("DirectoryStateURLDidChange")
    static let globalViewModeDidChange = Notification.Name("GlobalViewModeDidChange")
    static let openInNewTab = Notification.Name("PathPaneOpenInNewTab")
    static let selectionDidChange = Notification.Name("SelectionDidChange")
    static let searchScopeDidChange = Notification.Name("SearchScopeDidChange")
    static let fileSystemDidChange = Notification.Name("FileSystemDidChange")
}

// MARK: - Virtual Mode

enum VirtualMode: Equatable {
    case none
    case recents
    case tag(String)
}

// MARK: - Sort Options

enum SortBy: String, CaseIterable {
    case relevance = "relevance"
    case name = "name"
    case size = "size"
    case dateModified = "dateModified"
    case dateCreated = "dateCreated"
    case kind = "kind"
    
    var displayName: String {
        switch self {
        case .relevance: return "Relevance"
        case .name: return "Name"
        case .size: return "Size"
        case .dateModified: return "Date Modified"
        case .dateCreated: return "Date Created"
        case .kind: return "Kind"
        }
    }
}

// MARK: - Sort Settings Keys

private enum SortSettingsKey {
    static let sortBy = "directorySortBy"
    static let sortAscending = "directorySortAscending"
    static let perDirectorySort = "perDirectorySort"
}

// MARK: - Directory State

@MainActor
class DirectoryState {

    // MARK: - Types

    typealias LoadCompletion = (Result<[FileItem], Error>) -> Void

    // MARK: - Properties

    private(set) var currentURL: URL
    private(set) var items: [FileItem] = []
    private(set) var filteredItems: [FileItem] = []
    private(set) var virtualMode: VirtualMode = .none

    // Navigation history
    private(set) var history: [URL] = []
    private(set) var historyIndex: Int = -1

    // Saved scroll positions for navigation (URL path -> item name to select)
    private var savedSelections: [String: String] = [:]

    // Watcher pause for file creation
    private var watcherPaused: Bool = false

    var showHiddenFiles: Bool = SettingsManager.shared.showHiddenFiles {
        didSet {
            if oldValue != showHiddenFiles {
                SettingsManager.shared.showHiddenFiles = showHiddenFiles
                reload()
            }
        }
    }
    
    // Sorting with persistence
    var sortBy: SortBy {
        didSet {
            saveSortSettings()
            sortItems()
        }
    }
    
    var sortAscending: Bool {
        didSet {
            saveSortSettings()
            sortItems()
        }
    }
    
    // Search
    var searchQuery: String = "" {
        didSet {
            filterItems()
        }
    }
    
    // Search mode
    var isSearchMode: Bool = false
    var searchResults: [FileItem] = [] {
        didSet {
            if isSearchMode {
                filteredItems = searchResults
                NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
            }
        }
    }
    
    // Search scope
    var searchScope: SearchScope = .currentDirectory
    
    // Search results count for display
    var searchResultCount: Int = 0

    // Navigation state
    var canGoBack: Bool {
        historyIndex > 0
    }

    var canGoForward: Bool {
        historyIndex < history.count - 1
    }

    var canGoUp: Bool {
        currentURL.path != "/"
    }

    /// Check if current directory is the Trash
    var isTrashDirectory: Bool {
        guard let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else {
            return false
        }
        return currentURL == trashURL
    }

    // MARK: - Private Properties

    private(set) var fileSystemProvider: FileSystemProvider
    private var loadCompletion: LoadCompletion?
    private let watcher = FileSystemWatcher()
    private(set) var isNetworkProvider: Bool = false
    
    /// Whether the current file system provider supports write operations
    var isWritable: Bool {
        return fileSystemProvider.isWritable && fileSystemProvider.isConnected
    }

    // MARK: - Initialization

    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser, provider: FileSystemProvider? = nil) {
        self.currentURL = initialURL
        self.fileSystemProvider = provider ?? LocalFileSystemProvider()
        self.isNetworkProvider = !(self.fileSystemProvider is LocalFileSystemProvider)
        
        PPLog("DirectoryState: init - provider type: \(type(of: self.fileSystemProvider))")
        PPLog("DirectoryState: init - isNetworkProvider: \(self.isNetworkProvider)")
        
        // Load sort settings
        self.sortBy = Self.loadSortBy(for: initialURL)
        self.sortAscending = Self.loadSortAscending(for: initialURL)

        // Load initial directory contents asynchronously
        load(url: initialURL, addToHistory: true)
    }

    // MARK: - Public Methods

    /// Load contents of a directory
    /// - Parameters:
    ///   - url: Directory URL to load
    ///   - completion: Completion handler called after loading
    ///   - addToHistory: Whether to add to navigation history (default: true)
    func load(url: URL, completion: LoadCompletion? = nil, addToHistory: Bool = true) {
        PPLog("DirectoryState: load called for \(url.path)")
        self.loadCompletion = completion

        // Exit virtual mode when loading a directory
        virtualMode = .none
        
        // Exit search mode when loading a directory
        isSearchMode = false
        searchQuery = ""
        searchResults = []

        let previousURL = self.currentURL
        self.currentURL = url

        // Load sort settings for new URL
        if previousURL != url {
            sortBy = Self.loadSortBy(for: url)
            sortAscending = Self.loadSortAscending(for: url)
        }

        // Add to history if requested
        if addToHistory {
            // Remove forward history if navigating to new location
            if historyIndex < history.count - 1 {
                history.removeLast(history.count - historyIndex - 1)
            }
            history.append(url)
            historyIndex = history.count - 1
        }

        Task {
            PPLog("DirectoryState: Starting listContents task")
            do {
                let loadedItems = try await fileSystemProvider.listContents(of: url, showHidden: showHiddenFiles)
                PPLog("DirectoryState: listContents returned \(loadedItems.count) items")
                await MainActor.run {
                    self.items = loadedItems
                    self.sortItems()
                    self.filterItems()
                    self.loadCompletion?(.success(self.filteredItems))
                    // Send URL change notification after load completes
                    if previousURL != url {
                        NotificationCenter.default.post(name: .directoryStateURLDidChange, object: self)
                    }
                    NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
                }
            } catch {
                await MainActor.run {
                    self.items = []
                    self.filteredItems = []
                    self.loadCompletion?(.failure(error))
                }
            }
        }

        // Start watching for file system changes (only for local)
        if !isNetworkProvider {
            startWatching()
        }
    }

    /// Start watching current directory for changes
    private func startWatching() {
        watcher.startWatching(url: currentURL) { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                if self.watcherPaused {
                    return
                }
                self.reload()
            }
        }
    }

    /// Pause file system watcher temporarily (for file creation with rename)
    func pauseWatcher() {
        watcherPaused = true
    }

    /// Resume file system watcher
    func resumeWatcher() {
        watcherPaused = false
    }

    /// Reload current directory
    func reload() {
        
        // If in virtual mode, reload virtual content
        switch virtualMode {
        case .recents:
            loadRecents()
            return
        case .tag(let tag):
            loadTag(tag)
            return
        case .none:
            break
        }

        Task {
            do {
                let loadedItems = try await fileSystemProvider.listContents(of: currentURL, showHidden: showHiddenFiles)
                await MainActor.run {
                    self.items = loadedItems
                    self.sortItems()
                    self.filterItems()
                    self.loadCompletion?(.success(self.filteredItems))
                    NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
                }
            } catch {
                await MainActor.run {
                    self.items = []
                    self.filteredItems = []
                    self.loadCompletion?(.failure(error))
                }
            }
        }
    }

    /// Load recent files
    func loadRecents() {
        virtualMode = .recents
        let urls = RecentFilesManager.shared.getAllRecentItems()
        items = urls.compactMap { FileItem(url: $0) }
        sortItems()
        filterItems()
        NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
    }

    /// Load files with a specific tag
    func loadTag(_ tag: String) {
        virtualMode = .tag(tag)
        let urls = TagManager.shared.filesWithTag(tag)
        items = urls.compactMap { FileItem(url: $0) }
        sortItems()
        filterItems()
        NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
    }

    /// Exit virtual mode and load a directory
    func loadDirectory(url: URL, completion: LoadCompletion? = nil, addToHistory: Bool = true) {
        virtualMode = .none
        load(url: url, completion: completion, addToHistory: addToHistory)
    }
    
    // MARK: - Sort Persistence
    
    private func saveSortSettings() {
        let defaults = UserDefaults.standard
        
        // Save global settings
        defaults.set(sortBy.rawValue, forKey: SortSettingsKey.sortBy)
        defaults.set(sortAscending, forKey: SortSettingsKey.sortAscending)
        
        // Save per-directory settings
        var perDirectorySort = defaults.dictionary(forKey: SortSettingsKey.perDirectorySort) as? [String: [String: Any]] ?? [:]
        perDirectorySort[currentURL.path] = [
            "sortBy": sortBy.rawValue,
            "ascending": sortAscending
        ]
        defaults.set(perDirectorySort, forKey: SortSettingsKey.perDirectorySort)
    }
    
    private static func loadSortBy(for url: URL) -> SortBy {
        let defaults = UserDefaults.standard
        
        // Check per-directory settings first
        if let perDirectorySort = defaults.dictionary(forKey: SortSettingsKey.perDirectorySort) as? [String: [String: Any]],
           let dirSettings = perDirectorySort[url.path],
           let sortByString = dirSettings["sortBy"] as? String,
           let sortBy = SortBy(rawValue: sortByString) {
            return sortBy
        }
        
        // Fall back to global settings
        if let sortByString = defaults.string(forKey: SortSettingsKey.sortBy),
           let sortBy = SortBy(rawValue: sortByString) {
            return sortBy
        }

        // Default to name (relevance only makes sense in search mode)
        return .name
    }
    
    private static func loadSortAscending(for url: URL) -> Bool {
        let defaults = UserDefaults.standard
        
        // Check per-directory settings first
        if let perDirectorySort = defaults.dictionary(forKey: SortSettingsKey.perDirectorySort) as? [String: [String: Any]],
           let dirSettings = perDirectorySort[url.path],
           let ascending = dirSettings["ascending"] as? Bool {
            return ascending
        }
        
        // Fall back to global settings
        if defaults.object(forKey: SortSettingsKey.sortAscending) != nil {
            return defaults.bool(forKey: SortSettingsKey.sortAscending)
        }
        
        return true
    }
    
    // MARK: - Sorting
    
    private func sortItems() {
        items = items.sorted { item1, item2 in
            // Folders always first (like Finder)
            if item1.isDirectory != item2.isDirectory {
                return item1.isDirectory
            }
            
            let result: Bool
            switch sortBy {
            case .relevance:
                // Default: folders first, then by name (localized, like Finder)
                result = item1.name.localizedStandardCompare(item2.name) == .orderedAscending
            case .name:
                // Use localizedStandardCompare to match Finder's sorting
                // This handles numbers correctly (file2 < file10) and is case-insensitive
                result = item1.name.localizedStandardCompare(item2.name) == .orderedAscending
            case .size:
                result = item1.size < item2.size
            case .dateModified:
                result = item1.modifiedDate < item2.modifiedDate
            case .dateCreated:
                result = item1.createdDate < item2.createdDate
            case .kind:
                result = item1.kind.localizedStandardCompare(item2.kind) == .orderedAscending
            }
            
            return sortAscending ? result : !result
        }
        
        filterItems()
    }
    
    // MARK: - Optimistic UI
    
    /// Add a new item optimistically (before file system sees it)
    func addItemOptimistically(_ item: FileItem) {
        // Check if already exists
        if items.contains(where: { $0.url == item.url }) { return }
        
        items.append(item)
        sortItems()
        filterItems()
        NotificationCenter.default.post(name: .directoryStateItemsDidChange, object: self)
    }

    // MARK: - Filtering
    
    private func filterItems() {
        if searchQuery.isEmpty {
            filteredItems = items
        } else {
            filteredItems = items.filter { item in
                item.name.localizedCaseInsensitiveContains(searchQuery)
            }
        }
    }

    // MARK: - Navigation

    /// Save the item to select when returning to a URL
    func saveSelection(for url: URL, itemName: String?) {
        let key = url.path
        if let name = itemName {
            savedSelections[key] = name
        } else {
            savedSelections.removeValue(forKey: key)
        }
    }

    /// Get the saved item name to select for a URL
    func getSavedSelection(for url: URL) -> String? {
        let result = savedSelections[url.path]
        return result
    }

    /// Go back in history
    /// - Parameter currentSelection: The currently selected item name (to save for when we return)
    func goBack(currentSelection: String? = nil) {
        guard canGoBack else {
            return
        }

        // Save current selection for when we come back forward
        if let selection = currentSelection {
            saveSelection(for: currentURL, itemName: selection)
        }

        historyIndex -= 1
        let url = history[historyIndex]
        load(url: url, addToHistory: false)
    }

    /// Go forward in history
    /// - Parameter currentSelection: The currently selected item name (to save for when we return)
    func goForward(currentSelection: String? = nil) {
        guard canGoForward else {
            return
        }

        // Save current selection for when we come back
        if let selection = currentSelection {
            saveSelection(for: currentURL, itemName: selection)
        }

        historyIndex += 1
        let url = history[historyIndex]
        load(url: url, addToHistory: false)
    }

    /// Go to parent directory
    func goUp() {
        guard canGoUp else { return }
        let parentURL = currentURL.deletingLastPathComponent()

        // Save current directory name so we can select it in parent
        saveSelection(for: parentURL, itemName: currentURL.lastPathComponent)

        // Check if parent URL is already in history (going back to a previous location)
        if let existingIndex = history.firstIndex(of: parentURL), existingIndex < historyIndex {
            // Navigate back to existing entry instead of adding new history
            historyIndex = existingIndex
            load(url: parentURL, addToHistory: false)
        } else {
            // New navigation, add to history
            load(url: parentURL)
        }
    }
}