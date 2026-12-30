// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Manages undo/redo for file operations
@MainActor
final class FileUndoManager {
    static let shared = FileUndoManager()
    
    private var undoStack: [FileOperation] = []
    private var redoStack: [FileOperation] = []
    private let maxStackSize = 50
    
    private init() {}
    
    // MARK: - Registration
    
    /// Register a move operation for undo
    func registerMove(source: URL, destination: URL) {
        let operation = FileOperation(
            type: .move,
            sourceURL: source,
            destinationURL: destination,
            timestamp: Date()
        )
        pushUndo(operation)
        redoStack.removeAll()
    }
    
    /// Register a copy operation for undo
    func registerCopy(source: URL, destination: URL) {
        let operation = FileOperation(
            type: .copy,
            sourceURL: source,
            destinationURL: destination,
            timestamp: Date()
        )
        pushUndo(operation)
        redoStack.removeAll()
    }
    
    /// Register a delete (trash) operation for undo
    func registerDelete(source: URL, trashURL: URL) {
        let operation = FileOperation(
            type: .delete,
            sourceURL: source,
            destinationURL: trashURL,
            timestamp: Date()
        )
        pushUndo(operation)
        redoStack.removeAll()
    }
    
    /// Register an empty trash operation (cannot be undone)
    func registerEmptyTrash() {
        let operation = FileOperation(
            type: .emptyTrash,
            sourceURL: nil,
            destinationURL: nil,
            timestamp: Date()
        )
        pushUndo(operation)
        redoStack.removeAll()
    }
    
    // MARK: - Undo/Redo
    
    var canUndo: Bool {
        !undoStack.isEmpty && undoStack.last?.type != .emptyTrash
    }
    
    var canRedo: Bool {
        !redoStack.isEmpty
    }
    
    var undoDescription: String? {
        guard let op = undoStack.last else { return nil }
        switch op.type {
        case .move:
            return "Undo Move"
        case .copy:
            return "Undo Copy"
        case .delete:
            return "Undo Delete"
        case .emptyTrash:
            return nil
        }
    }
    
    var redoDescription: String? {
        guard let op = redoStack.last else { return nil }
        switch op.type {
        case .move:
            return "Redo Move"
        case .copy:
            return "Redo Copy"
        case .delete:
            return "Redo Delete"
        case .emptyTrash:
            return nil
        }
    }
    
    /// Perform undo, returns the operation that was undone (for UI refresh)
    @discardableResult
    func undo() -> FileOperation? {
        guard canUndo, var operation = undoStack.popLast() else { return nil }
        
        do {
            switch operation.type {
            case .move:
                // Move back from destination to source
                try FileManager.default.moveItem(at: operation.destinationURL!, to: operation.sourceURL!)
                operation.wasUndone = true
                
            case .copy:
                // Delete the copy
                try FileManager.default.removeItem(at: operation.destinationURL!)
                operation.wasUndone = true
                
            case .delete:
                // Move back from trash to original location
                try FileManager.default.moveItem(at: operation.destinationURL!, to: operation.sourceURL!)
                operation.wasUndone = true
                
            case .emptyTrash:
                // Cannot undo
                return nil
            }
            
            redoStack.append(operation)
            return operation
            
        } catch {
            PPLog("FileUndoManager: undo failed: \(error)")
            // Put back on stack
            undoStack.append(operation)
            return nil
        }
    }
    
    /// Perform redo, returns the operation that was redone (for UI refresh)
    @discardableResult
    func redo() -> FileOperation? {
        guard canRedo, var operation = redoStack.popLast() else { return nil }
        
        do {
            switch operation.type {
            case .move:
                // Move again from source to destination
                try FileManager.default.moveItem(at: operation.sourceURL!, to: operation.destinationURL!)
                operation.wasUndone = false
                
            case .copy:
                // Copy again from source to destination
                try FileManager.default.copyItem(at: operation.sourceURL!, to: operation.destinationURL!)
                operation.wasUndone = false
                
            case .delete:
                // Move to trash again
                var trashResult: NSURL?
                try FileManager.default.trashItem(at: operation.sourceURL!, resultingItemURL: &trashResult)
                operation.wasUndone = false
                
            case .emptyTrash:
                return nil
            }
            
            undoStack.append(operation)
            return operation
            
        } catch {
            PPLog("FileUndoManager: redo failed: \(error)")
            redoStack.append(operation)
            return nil
        }
    }
    
    // MARK: - Stack Management
    
    private func pushUndo(_ operation: FileOperation) {
        undoStack.append(operation)
        if undoStack.count > maxStackSize {
            undoStack.removeFirst()
        }
    }
    
    func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

// MARK: - File Operation

struct FileOperation {
    enum OperationType {
        case move
        case copy
        case delete
        case emptyTrash
    }
    
    let type: OperationType
    let sourceURL: URL?
    let destinationURL: URL?
    let timestamp: Date
    var wasUndone: Bool = false
}