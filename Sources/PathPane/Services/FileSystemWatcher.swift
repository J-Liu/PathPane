// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - File System Watcher

/// A non-isolated file system watcher that safely handles FSEvents callbacks
/// without triggering Swift concurrency actor checks
final class FileSystemWatcher: @unchecked Sendable {
    
    // MARK: - Types
    
    typealias EventHandler = @Sendable () -> Void
    
    // MARK: - Properties
    
    private(set) var isWatching: Bool = false
    
    // MARK: - Private Properties
    
    private var eventStream: FSEventStreamRef?
    private var callbackContext: AnyObject?
    private var eventHandler: EventHandler?
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval
    private let eventQueue = DispatchQueue(label: "com.pathpane.fsevents", qos: .utility)
    private let mainQueue = DispatchQueue.main
    
    // MARK: - Initialization
    
    init(debounceInterval: TimeInterval = 0.3) {
        self.debounceInterval = debounceInterval
    }
    
    deinit {
        // Clean up stream
        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        eventHandler = nil
    }
    
    // MARK: - Public Methods
    
    /// Start watching a directory for changes
    /// - Parameters:
    ///   - url: Directory URL to watch
    ///   - handler: Handler called when changes detected
    func startWatching(url: URL, handler: @escaping EventHandler) {
        stop()
        
        self.eventHandler = handler
        
        // Create a retain cycle to keep self alive during callback
        // We use a box to hold a weak reference
        final class CallbackBox: @unchecked Sendable {
            weak var watcher: FileSystemWatcher?
            init(watcher: FileSystemWatcher) {
                self.watcher = watcher
            }
        }
        
        let box = CallbackBox(watcher: self)
        self.callbackContext = box
        
        // Create FSEventStream
        var streamContext = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(box).toOpaque(),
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
                let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
                guard let watcher = box.watcher else { return }
                watcher.handleEventFromCallback()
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
        callbackContext = nil
        eventHandler = nil
        isWatching = false
        
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
    }
    
    // MARK: - Private Methods
    
    /// Called from FSEvents callback - schedule event handler on main queue
    private func handleEventFromCallback() {
        // Debounce: cancel existing work item and create new one
        debounceWorkItem?.cancel()
        
        let handler = eventHandler
        let interval = debounceInterval
        
        let workItem = DispatchWorkItem {
            // Execute handler on main queue
            handler?()
        }
        
        debounceWorkItem = workItem
        
        mainQueue.asyncAfter(
            deadline: .now() + interval,
            execute: workItem
        )
    }
}