// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Search Scope

enum SearchScope: Equatable {
    case currentDirectory
    case entireDisk
    
    var displayName: String {
        switch self {
        case .currentDirectory:
            return "Current Directory"
        case .entireDisk:
            return "Entire Disk"
        }
    }
}

// MARK: - Search Result

struct SearchResult: Identifiable, Hashable {
    let id: UUID
    let fileItem: FileItem
    
    init(fileItem: FileItem) {
        self.id = UUID()
        self.fileItem = fileItem
    }
}

// MARK: - File Searcher

@MainActor
class FileSearcher: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published private(set) var results: [FileItem] = []
    @Published private(set) var isSearching: Bool = false
    @Published private(set) var currentScope: SearchScope = .currentDirectory
    @Published private(set) var resultCount: Int = 0
    
    // MARK: - Private Properties
    
    private var searchTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private let batchSize: Int = 50
    private var currentQuery: String = ""
    
    // MARK: - Callbacks
    
    var onResultsUpdated: (() -> Void)?
    
    // MARK: - Search
    
    /// Perform a search with the given query and scope
    func search(query: String, scope: SearchScope, directory: URL) {
        // Cancel previous search
        searchTask?.cancel()
        debounceTask?.cancel()
        
        currentQuery = query
        currentScope = scope
        
        guard !query.isEmpty else {
            results = []
            resultCount = 0
            isSearching = false
            return
        }
        
        // Debounce
        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            startSearch(query: query, scope: scope, directory: directory)
        }
    }
    
    private func startSearch(query: String, scope: SearchScope, directory: URL) {
        searchTask?.cancel()
        
        results = []
        resultCount = 0
        isSearching = true
        
        searchTask = Task {
            do {
                if scope == .currentDirectory {
                    try await searchCurrentDirectory(query: query, directory: directory)
                } else {
                    try await searchEntireDisk(query: query)
                }
                
                if !Task.isCancelled {
                    await MainActor.run {
                        self.isSearching = false
                    }
                }
            } catch is CancellationError {
                // Search was cancelled
            } catch {
                await MainActor.run {
                    self.isSearching = false
                }
            }
        }
    }
    
    // MARK: - Current Directory Search
    
    private func searchCurrentDirectory(query: String, directory: URL) async throws {
        var foundItems: [FileItem] = []
        
        // Use FileManager to enumerate directory
        let fileManager = FileManager.default
        let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.nameKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        
        while let url = enumerator?.nextObject() as? URL {
            try Task.checkCancellation()
            
            let name = url.lastPathComponent
            if name.localizedCaseInsensitiveContains(query) {
                if let item = FileItem(url: url) {
                    foundItems.append(item)
                    
                    // Yield results in batches
                    if foundItems.count >= batchSize {
                        await MainActor.run {
                            self.results.append(contentsOf: foundItems)
                            self.resultCount = self.results.count
                            self.onResultsUpdated?()
                        }
                        foundItems.removeAll(keepingCapacity: true)
                    }
                }
            }
        }
        
        // Add remaining results
        if !foundItems.isEmpty {
            await MainActor.run {
                self.results.append(contentsOf: foundItems)
                self.resultCount = self.results.count
                self.onResultsUpdated?()
            }
        }
    }
    
    // MARK: - Entire Disk Search (using mdfind)
    
    private func searchEntireDisk(query: String) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-name", query]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        // Read output incrementally
        let outputHandle = pipe.fileHandleForReading
        
        try process.run()
        
        var buffer = Data()
        var foundItems: [FileItem] = []
        
        while process.isRunning || outputHandle.availableData.count > 0 {
            try Task.checkCancellation()
            
            let chunk = outputHandle.availableData
            if chunk.isEmpty {
                try await Task.sleep(for: .milliseconds(10))
                continue
            }
            
            buffer.append(chunk)
            
            // Process complete lines
            while let newlineIndex = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let lineData = buffer[buffer.startIndex..<newlineIndex]
                buffer.removeSubrange(buffer.startIndex...newlineIndex)
                
                if let path = String(data: lineData, encoding: .utf8), !path.isEmpty {
                    let url = URL(fileURLWithPath: path)
                    if let item = FileItem(url: url) {
                        foundItems.append(item)
                        
                        // Yield results in batches
                        if foundItems.count >= batchSize {
                            await MainActor.run {
                                self.results.append(contentsOf: foundItems)
                                self.resultCount = self.results.count
                                self.onResultsUpdated?()
                            }
                            foundItems.removeAll(keepingCapacity: true)
                        }
                    }
                }
            }
        }
        
        // Process any remaining buffer
        if !buffer.isEmpty, let path = String(data: buffer, encoding: .utf8), !path.isEmpty {
            let url = URL(fileURLWithPath: path.trimmingCharacters(in: .newlines))
            if let item = FileItem(url: url) {
                foundItems.append(item)
            }
        }
        
        // Add remaining results
        if !foundItems.isEmpty {
            await MainActor.run {
                self.results.append(contentsOf: foundItems)
                self.resultCount = self.results.count
                self.onResultsUpdated?()
            }
        }
        
        process.waitUntilExit()
    }
    
    // MARK: - Cancel
    
    func cancelSearch() {
        searchTask?.cancel()
        debounceTask?.cancel()
        isSearching = false
    }
    
    func clearResults() {
        searchTask?.cancel()
        debounceTask?.cancel()
        results = []
        resultCount = 0
        isSearching = false
        currentQuery = ""
    }
}