// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// NSTextField subclass for inline file renaming.
/// Handles Enter to commit, Escape to cancel, and proper focus management.
/// Supports multi-line display with auto-sizing height.
@MainActor final class RenameTextField: NSTextField, NSTextFieldDelegate {
    private(set) var editingPath: String?
    private var commit: ((String) -> Bool)?
    private var cancel: (() -> Void)?
    private var finishing = false
    private var originalName = ""
    private var nameRange = NSRange(location: 0, length: 0)
    private var wantsFocus = false

    /// Calculate the range to select (filename without extension)
    static func selectedNameRange(_ name: String, isDirectory: Bool) -> NSRange {
        let nameString = name as NSString
        let suffix = nameString.pathExtension
        let length = isDirectory || suffix.isEmpty
            ? nameString.length
            : max(0, nameString.length - (suffix as NSString).length - 1)
        return NSRange(location: 0, length: length)
    }

    func begin(path: String, name: String, isDirectory: Bool, commit: @escaping (String) -> Bool, cancel: @escaping () -> Void) {
        guard editingPath != path else { return }
        editingPath = path
        self.commit = commit
        self.cancel = cancel
        originalName = name
        nameRange = Self.selectedNameRange(name, isDirectory: isDirectory)
        wantsFocus = true
        stringValue = name
        isEditable = true
        isSelectable = true
        isBordered = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        textColor = .textColor
        delegate = self
        // Enable multi-line wrapping
        cell?.wraps = true
        cell?.isScrollable = false
        maximumNumberOfLines = 0  // No limit
        setAccessibilityLabel("Rename \(name)")
        invalidateIntrinsicContentSize()
        requestFocus()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { requestFocus() }
    }

    private func requestFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.editingPath != nil, self.wantsFocus,
                let window = self.window, window.makeFirstResponder(self)
            else { return }
            self.wantsFocus = false
            (self.currentEditor() as? NSTextView)?.selectedRange = self.nameRange
        }
    }

    func end(resign: Bool = true) {
        finishing = true
        if resign, currentEditor() != nil {
            var parent = superview
            while let view = parent, !(view is NSCollectionView) && !(view is NSTableView) { parent = view.superview }
            window?.makeFirstResponder(parent)
        }
        editingPath = nil
        commit = nil
        cancel = nil
        wantsFocus = false
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        setAccessibilityLabel(nil)
        finishing = false
    }

    func cancelEditing(resign: Bool = true) {
        guard editingPath != nil else { return }
        cancel?()
        end(resign: resign)
        stringValue = originalName
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            // Shift+Enter allows newline, plain Enter commits
            if NSEvent.modifierFlags.contains(.shift) {
                return false  // Allow newline
            }
            if commit?(textView.string) == true { end() }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelEditing()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if !finishing { cancelEditing(resign: false) }
    }
    
    // Maximum height for the text field (about 5 lines at 12pt font)
    private static let maxHeight: CGFloat = 80
    
    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        if editingPath != nil {
            // Calculate height based on content
            let text = stringValue as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 12)]
            let width = bounds.width > 0 ? bounds.width : 100
            // Calculate wrapped height
            let wrappedSize = text.boundingRect(with: NSSize(width: width - 8, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                 attributes: attrs).size
            let calculatedHeight = ceil(wrappedSize.height) + 8
            // Cap at maximum height
            let finalHeight = min(calculatedHeight, Self.maxHeight)
            return NSSize(width: size.width, height: finalHeight)
        }
        return size
    }
}