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
    // Note: Finder stores labels as (8 - labelIndex) * 2 in byte 9 of FinderInfo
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
        // Use osascript to set the label via Finder for reliability
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")

        let script = "tell application \"Finder\" to set label index of (POSIX file \"\(url.path)\" as alias) to \(labelIndex)"
        process.arguments = ["-e", script]

        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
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
        // Use osascript to get the label from Finder
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")

        let script = "tell application \"Finder\" to get label index of (POSIX file \"\(url.path)\" as alias)"
        process.arguments = ["-e", script]

        let pipe = Pipe()
        process.standardOutput = pipe

        do {
            try process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return nil }
            let labelIndex = Int(output.trimmingCharacters(in: .whitespacesAndNewlines))
            guard let index = labelIndex, index > 0 else { return nil }

            return Self.labelColors.first(where: { $0.labelIndex == index })?.name
        } catch {
            return nil
        }
    }
}