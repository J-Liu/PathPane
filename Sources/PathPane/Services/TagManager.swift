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
    // Finder stores label in byte 9 of com.apple.FinderInfo as: (8 - labelIndex) * 2
    static let labelColors: [(name: String, color: NSColor, labelIndex: Int)] = [
        ("Red", .systemRed, 2),
        ("Orange", .systemOrange, 1),
        ("Yellow", .systemYellow, 3),
        ("Green", .systemGreen, 6),
        ("Blue", .systemBlue, 4),
        ("Purple", .systemPurple, 5),
        ("Gray", .systemGray, 7)
    ]

    // MARK: - Label Encoding

    /// Convert label index to the byte value stored in FinderInfo byte 9
    private func labelIndexToByte(_ labelIndex: Int) -> UInt8 {
        return UInt8((8 - labelIndex) * 2)
    }

    /// Convert FinderInfo byte 9 value to label index
    private func byteToLabelIndex(_ byte: UInt8) -> Int? {
        let index = 8 - Int(byte) / 2
        guard index >= 1 && index <= 7 else { return nil }
        return index
    }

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

    // MARK: - Tag Operations

    /// Apply a tag by name to a file
    func applyTag(_ tagName: String, to url: URL) -> Bool {
        guard let labelInfo = Self.labelColors.first(where: { $0.name == tagName }) else {
            return false
        }
        return applyLabel(labelInfo.labelIndex, to: url)
    }

    /// Apply a Finder label index to a file (0 = no label, 1-7 = colors)
    func applyLabel(_ labelIndex: Int, to url: URL) -> Bool {
        // Read existing FinderInfo or create empty 32-byte buffer
        var finderInfo = readFinderInfo(for: url) ?? Data(count: 32)

        // Set byte 9 to the encoded label value
        let encodedValue = labelIndexToByte(labelIndex)
        finderInfo[9] = encodedValue

        // Write back
        return writeFinderInfo(finderInfo, to: url)
    }

    /// Remove tag from a file
    func removeTags(from url: URL) -> Bool {
        return applyLabel(0, to: url)
    }

    /// Get the tag name for a file
    func getTag(for url: URL) -> String? {
        guard let finderInfo = readFinderInfo(for: url),
              finderInfo.count > 9 else {
            return nil
        }

        let byteValue = finderInfo[9]
        guard byteValue > 0,
              let labelIndex = byteToLabelIndex(byteValue) else {
            return nil
        }

        return Self.labelColors.first(where: { $0.labelIndex == labelIndex })?.name
    }

    // MARK: - xattr Operations

    /// Read com.apple.FinderInfo as Data
    private func readFinderInfo(for url: URL) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-px", "com.apple.FinderInfo", url.path]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else { return nil }

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let hexString = String(data: data, encoding: .utf8) else { return nil }

            // Parse hex string like "00 00 00 00 00 00 00 00 00 0C ..."
            let hexBytes = hexString
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .compactMap { UInt8($0, radix: 16) }

            return Data(hexBytes)
        } catch {
            return nil
        }
    }

    /// Write com.apple.FinderInfo from Data
    private func writeFinderInfo(_ data: Data, to url: URL) -> Bool {
        // Convert to hex string format: "00 00 00 00 ..."
        let hexString = data.map { String(format: "%02X", $0) }.joined(separator: " ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-wx", "com.apple.FinderInfo", hexString, url.path]

        do {
            try process.run()
            process.waitUntilExit()

            // Touch the file to notify Finder
            let touchProcess = Process()
            touchProcess.executableURL = URL(fileURLWithPath: "/usr/bin/touch")
            touchProcess.arguments = [url.path]
            try? touchProcess.run()
            touchProcess.waitUntilExit()

            return process.terminationStatus == 0
        } catch {
            print("Error writing FinderInfo: \(error)")
            return false
        }
    }
}