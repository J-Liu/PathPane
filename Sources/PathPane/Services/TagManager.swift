// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import AppKit

// MARK: - Tag Manager

@MainActor
class TagManager {
    
    // MARK: - Singleton
    
    static let shared = TagManager()
    
    // MARK: - Properties
    
    // Finder label colors and their corresponding tag names
    static let labelColors: [(name: String, color: NSColor, labelIndex: Int)] = [
        ("Red", .systemRed, 2),
        ("Orange", .systemOrange, 1),
        ("Yellow", .systemYellow, 3),
        ("Green", .systemGreen, 6),
        ("Blue", .systemBlue, 4),
        ("Purple", .systemPurple, 5),
        ("Gray", .systemGray, 7)
    ]
    
    // MARK: - Finding Tagged Files
    
    /// Synchronous method to get files with a specific tag
    func filesWithTag(_ tagName: String) -> [URL] {
        guard let labelInfo = Self.labelColors.first(where: { $0.name == tagName }) else {
            return []
        }
        
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        var results: [URL] = []
        
        let labelQuery = "kMDItemFSLabel == \(labelInfo.labelIndex)"
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-onlyin", homeURL.path, labelQuery]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                let paths = output.components(separatedBy: "\n").filter { !$0.isEmpty }
                results = paths.map { URL(fileURLWithPath: $0) }
            }
        } catch {
            print("Error finding tagged files: \(error)")
        }
        
        return results
    }
    
    /// Find all files with a specific tag in the home directory
    func findFilesWithTag(_ tagName: String) async -> [URL] {
        guard let labelInfo = Self.labelColors.first(where: { $0.name == tagName }) else {
            return []
        }
        
        return await findFilesWithLabel(labelInfo.labelIndex)
    }
    
    /// Find all files with a specific Finder label index
    func findFilesWithLabel(_ labelIndex: Int) async -> [URL] {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        var results: [URL] = []
        
        // Use mdfind to search for files with the label
        let labelQuery = "kMDItemFSLabel == \(labelIndex)"
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-onlyin", homeURL.path, labelQuery]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                let paths = output.components(separatedBy: "\n").filter { !$0.isEmpty }
                results = paths.map { URL(fileURLWithPath: $0) }
            }
        } catch {
            print("Error finding tagged files: \(error)")
        }
        
        return results
    }
    
    /// Apply a Finder label to a file
    func applyTag(_ tagName: String, to url: URL) -> Bool {
        guard let labelInfo = Self.labelColors.first(where: { $0.name == tagName }) else {
            return false
        }
        
        return applyLabel(labelInfo.labelIndex, to: url)
    }
    
    /// Apply a Finder label index to a file
    func applyLabel(_ labelIndex: Int, to url: URL) -> Bool {
        // Use xattr to set the Finder info
        // The com.apple.FinderInfo extended attribute contains the label
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        
        // Read current FinderInfo first
        let readPipe = Pipe()
        process.standardOutput = readPipe
        process.arguments = ["-p", "com.apple.FinderInfo", url.path]
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = readPipe.fileHandleForReading.readDataToEndOfFile()
            var finderInfo = data.count == 32 ? data : Data(count: 32)
            
            // Set the label byte (byte 9, 0-indexed)
            finderInfo[9] = UInt8(labelIndex)
            
            // Write back
            let writeProcess = Process()
            writeProcess.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            
            // Convert to hex string
            let hexString = finderInfo.map { String(format: "%02x", $0) }.joined()
            writeProcess.arguments = ["-w", "com.apple.FinderInfo", hexString, url.path]
            
            try writeProcess.run()
            writeProcess.waitUntilExit()
            
            // Notify Finder to refresh
            let notifyProcess = Process()
            notifyProcess.executableURL = URL(fileURLWithPath: "/usr/bin/touch")
            notifyProcess.arguments = [url.path]
            try? notifyProcess.run()
            
            return true
        } catch {
            print("Error applying tag: \(error)")
            return false
        }
    }
    
    /// Remove all tags from a file
    func removeTags(from url: URL) -> Bool {
        return applyLabel(0, to: url)
    }
    
    /// Get the tag/label for a file
    func getTag(for url: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.arguments = ["-p", "com.apple.FinderInfo", url.path]
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard data.count >= 10 else { return nil }
            
            let labelIndex = Int(data[9])
            guard labelIndex > 0 else { return nil }
            
            return Self.labelColors.first(where: { $0.labelIndex == labelIndex })?.name
        } catch {
            return nil
        }
    }
}