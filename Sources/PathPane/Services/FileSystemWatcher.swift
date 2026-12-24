// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - File System Watcher

/// Wrapper to safely pass MainActor-isolated watcher to FSEvents callback
/// without triggering Swift concurrency actor checks
final class FileSystemWatcherCallbackContext: @unchecked Sendable {
    weak var watcher: FileSystemWatcher?
    
    init(watcher: FileSystemWatcher) {
        self.watcher = watcher
    }
}

@MainActor
class FileSystemWatcher {
    
    // MARK: - Types
    
    typealias EventHandler = @Sendable () -> Void
    
    // MARK: - Properties
    
    private(set) var isWatching: Bool = false
    
    // MARK: - Private Properties
    
    private nonisolated(unsafe) var eventStream: FSEventStreamRef?
    private nonisolated(unsafe) var callbackContext: FileSystemWatcherCallbackContext?
    private var eventHandler: EventHandler?
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval
    private let eventQueue = DispatchQueue(label: "com.pathpane.fsevents", qos: .utility)
    
    // MARK: - Initialization
    
    init(debounceInterval: TimeInterval = 0.3) {
        self.debounceInterval = debounceInterval
    }
    
    deinit {
        // Clean up stream in non-isolated context
        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        callbackContext?.watcher = nil
    }
    
    // MARK: - Public Methods
    
    /// Start watching a directory for changes
    /// - Parameters:
    ///   - url: Directory URL to watch
    ///   - handler: Handler called when changes detected
    func startWatching(url: URL, handler: @escaping EventHandler) {
        stop()
        
        self.eventHandler = handler
        
        // Create callback context that can be safely passed to FSEvents
        let context = FileSystemWatcherCallbackContext(watcher: self)
        self.callbackContext = context
        
        // Create FSEventStream
        var streamContext = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(context).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        
        let flags: FSEventStreamEventFlags = FSEventStreamCreateFlags(
            kFSEventStreamEventFlagNone |
            kFSEventStreamEventFlagItemRenamed |
            kFSEventStreamEventFlagItemCreated |
            kFSEventStreamEventFlagItemRemoved |
            kFSEventStreamEventFlagItemModified
        )
        
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { (_, streamCallBackInfo, _, _, eventFlags, _) in
                guard let info = streamCallBackInfo else { return }
                let context = Unmanaged<FileSystemWatcherCallbackContext>.fromOpaque(info).takeUnretainedValue()
                guard let watcher = context.watcher else { return }
                // Schedule on main queue - we'll handle the MainActor isolation there
                DispatchQueue.main.async {
                    watcher.handleEventFromCallback()
                }
            },
            &streamContext,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            debounceInterval,
            flags
        ) else {
            print("Failed to create FSEventStream")
            return
        }
        
        eventStream = stream
        
        // Use modern dispatch queue API
        FSEventStreamSetDispatchQueue(stream, eventQueue)
        
        // Start stream
        if FSEventStreamStart(stream) {
            isWatching = true
        }
    }
    
    /// Stop watching
    func stop() {
        guard let stream = eventStream else { return }
        
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        
        eventStream = nil
        callbackContext?.watcher = nil
        callbackContext = nil
        eventHandler = nil
        isWatching = false
        
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
    }
    
    // MARK: - Private Methods
    
    /// Called from FSEvents callback via DispatchQueue.main.async
    /// Since we're on main queue, we can use MainActor.assumeIsolated
    nonisolated private func handleEventFromCallback() {
        MainActor.assumeIsolated {
            handleEvent()
        }
    }
    
    private func handleEvent() {
        // Debounce: cancel existing work item and create new one
        debounceWorkItem?.cancel()
        
        let workItem = DispatchWorkItem { [weak self] in
            self?.eventHandler?()
        }
        
        debounceWorkItem = workItem
        
        DispatchQueue.main.asyncAfter(
            deadline: .now() + debounceInterval,
            execute: workItem
        )
    }
}