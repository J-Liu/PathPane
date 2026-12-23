// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Keyboard Search Handler

/// Handles keyboard-based file search and navigation.
/// Supports single/multi-character search with Chinese pinyin matching.
@MainActor
class KeyboardSearchHandler {

    // MARK: - Properties

    /// Current search string (max 3 characters)
    private var searchString: String = ""

    /// Time of last keypress
    private var lastKeypressTime: Date?

    /// Timeout for multi-character input (seconds)
    private let inputTimeout: TimeInterval = 0.5

    /// Whether search is active
    private(set) var isActive: Bool = false

    /// Last search string used for matching (to detect search change)
    private var lastSearchString: String = ""

    /// Current index in matching items (for next/prev navigation)
    private var currentMatchPosition: Int = 0

    /// Cached matching indices for the current search
    private var cachedMatchingIndices: [Int] = []

    /// Last single character pressed (for detecting repeated same key)
    private var lastSingleChar: String = ""

    // MARK: - Callbacks

    /// Called to get the current file list
    var itemsProvider: (() -> [FileItem])?

    /// Called to select and scroll to an item at index
    var selectHandler: ((Int) -> Void)?

    // MARK: - Public Methods

    /// Handle a key event
    /// - Parameter characters: The characters from the key event
    /// - Returns: True if the key was handled
    func handleKey(characters: String) -> Bool {
        guard let char = characters.first else { return false }
        let lowerChar = String(char).lowercased()

        // Get current time
        let now = Date()

        // Check if we should reset the multi-character search string
        if let lastTime = lastKeypressTime {
            if now.timeIntervalSince(lastTime) > inputTimeout {
                searchString = ""
            }
        }

        // Detect if this is a repeated press of the same single character
        // This works regardless of timeout - if user presses 'm' again, go to next match
        let isRepeatedSameChar = searchString.count == 1 && searchString == lowerChar

        // If pressing same character (even after timeout), trigger "next match"
        if isRepeatedSameChar || (lastSingleChar == lowerChar && searchString.isEmpty) {
            // Next match navigation
            lastKeypressTime = now
            isActive = true
            navigateToNextMatch()
            return true
        }

        // Update last single character
        lastSingleChar = lowerChar

        // Build multi-character search string
        if searchString.count >= 3 {
            searchString = ""
        }
        searchString.append(char)

        lastKeypressTime = now
        isActive = true

        // Navigate to matching item
        navigateToMatch(searchString: searchString)

        return true
    }

    /// Reset the search state
    func reset() {
        searchString = ""
        lastKeypressTime = nil
        isActive = false
        cachedMatchingIndices = []
        currentMatchPosition = 0
        lastSingleChar = ""
    }

    // MARK: - Navigation

    private func navigateToMatch(searchString: String) {
        guard let items = itemsProvider?(), !items.isEmpty else { return }

        let searchPrefix = Self.effectiveSearchPrefix(searchString, maxLength: searchString.count)

        // Compute matching indices
        cachedMatchingIndices = []
        for (index, item) in items.enumerated() {
            let itemPrefix = Self.effectiveSearchPrefix(item.name, maxLength: searchString.count)
            if itemPrefix.hasPrefix(searchPrefix) {
                cachedMatchingIndices.append(index)
            }
        }

        currentMatchPosition = 0
        lastSearchString = searchString

        guard !cachedMatchingIndices.isEmpty else { return }

        let targetIndex = cachedMatchingIndices[0]
        selectHandler?(targetIndex)
    }

    private func navigateToNextMatch() {
        guard !cachedMatchingIndices.isEmpty else {
            // No cached matches, need to recompute based on last single char
            guard let items = itemsProvider?(), !items.isEmpty else { return }
            let searchPrefix = lastSingleChar

            cachedMatchingIndices = []
            for (index, item) in items.enumerated() {
                let itemPrefix = Self.effectiveSearchPrefix(item.name, maxLength: 1)
                if itemPrefix.hasPrefix(searchPrefix) {
                    cachedMatchingIndices.append(index)
                }
            }

            currentMatchPosition = 0
            lastSearchString = lastSingleChar

            guard !cachedMatchingIndices.isEmpty else { return }

            let targetIndex = cachedMatchingIndices[0]
            selectHandler?(targetIndex)
            return
        }

        // Advance to next match
        if cachedMatchingIndices.count > 1 {
            currentMatchPosition = (currentMatchPosition + 1) % cachedMatchingIndices.count
        }

        let targetIndex = cachedMatchingIndices[currentMatchPosition]
        selectHandler?(targetIndex)
    }

    /// Get the effective search prefix from a string
    /// Skips leading special characters and converts Chinese to pinyin
    static func effectiveSearchPrefix(_ string: String, maxLength: Int = 3) -> String {
        var result = ""
        var foundValid = false

        for char in string {
            if result.count >= maxLength {
                break
            }

            // Check if character is valid for search
            if isValidSearchChar(char) {
                foundValid = true
                let pinyin = pinyinForChar(char)
                result.append(pinyin)
            } else if !foundValid {
                // Skip special characters at the beginning
                continue
            } else {
                // After finding valid chars, include the char as-is
                result.append(char.lowercased())
            }
        }

        return result.lowercased()
    }

    /// Check if a character is valid for search
    static func isValidSearchChar(_ char: Character) -> Bool {
        // Letters and numbers are valid
        if char.isLetter || char.isNumber {
            return true
        }
        // Chinese characters are valid
        if char.isChineseCharacter {
            return true
        }
        // Special characters are not valid
        return false
    }

    /// Get pinyin for a character (returns the character itself if not Chinese)
    static func pinyinForChar(_ char: Character) -> String {
        if char.isChineseCharacter {
            return pinyinInitial(for: char)
        }
        return String(char).lowercased()
    }

    /// Get pinyin initial for a Chinese character using system API
    static func pinyinInitial(for char: Character) -> String {
        let mutableString = NSMutableString(string: String(char))
        // Transform to Latin alphabet with tone marks (e.g., 中 -> zhōng)
        CFStringTransform(mutableString, nil, kCFStringTransformToLatin, false)
        // Remove tone marks (e.g., zhōng -> zhong)
        CFStringTransform(mutableString, nil, kCFStringTransformStripDiacritics, false)

        let pinyin = mutableString as String
        // Return first character as lowercase
        return pinyin.lowercased().first.map(String.init) ?? "z"
    }
}

// MARK: - Character Extension

extension Character {
    /// Check if the character is a Chinese character
    var isChineseCharacter: Bool {
        // CJK Unified Ideographs range: U+4E00 to U+9FFF
        // CJK Unified Ideographs Extension A: U+3400 to U+4DBF
        // CJK Unified Ideographs Extension B-F are in supplementary planes
        let scalarValue = self.unicodeScalars.first?.value ?? 0
        return (scalarValue >= 0x4E00 && scalarValue <= 0x9FFF) ||
               (scalarValue >= 0x3400 && scalarValue <= 0x4DBF)
    }
}