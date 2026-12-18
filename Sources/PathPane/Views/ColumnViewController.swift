// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
@preconcurrency import Quartz

// MARK: - Preview Item (virtual item for file preview column)

class PreviewItem {
    let fileItem: FileItem
    
    init(fileItem: FileItem) {
        self.fileItem = fileItem
    }
}

// MARK: - Custom Browser Cell with centered text

class FileBrowserCell: NSBrowserCell {
    
    override init(textCell string: String) {
        super.init(textCell: string)
    }
    
    override init(imageCell image: NSImage?) {
        super.init(imageCell: image)
    }
    
    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    // Override draw to provide custom selection background
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        // Draw light blue selection background over entire row if highlighted
        if isHighlighted {
            let fullRowRect = NSRect(
                x: 0,
                y: cellFrame.origin.y,
                width: controlView.bounds.width,
                height: cellFrame.height
            )
            let path = NSBezierPath(roundedRect: fullRowRect.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6)
            NSColor(red: 0.85, green: 0.92, blue: 1.0, alpha: 1.0).setFill()
            path.fill()
        }
        
        // Draw icon
        let iconSize: CGFloat = 16
        let leftPadding: CGFloat = 16
        let iconX = leftPadding
        let iconY = cellFrame.origin.y + (cellFrame.size.height - iconSize) / 2
        
        if let img = image {
            let iconRect = NSRect(x: iconX, y: iconY, width: iconSize, height: iconSize)
            img.size = NSSize(width: iconSize, height: iconSize)
            img.draw(in: iconRect)
        }
        
        // Draw text
        let textX = leftPadding + iconSize + 4
        let textWidth = cellFrame.size.width - textX - 24
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let textSize = stringValue.size(withAttributes: [.font: font])
        let textY = cellFrame.origin.y + (cellFrame.size.height - textSize.height) / 2
        
        let textRect = NSRect(x: textX, y: textY, width: textWidth, height: textSize.height)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.labelColor
        ]
        NSAttributedString(string: stringValue, attributes: attrs).draw(in: textRect)
    }
}

// MARK: - Column View Controller

class ColumnViewController: NSViewController {
    
    let directoryState: DirectoryState
    
    private var browser: NSBrowser!
    private var rootItems: [FileItem] = []
    private var selectedItem: FileItem?
    private var previewPanelView: PreviewPanelView?
    
    var selectedItems: [FileItem] {
        guard let item = selectedItem else { return [] }
        return [item]
    }
    
    init(directoryState: DirectoryState) {
        self.directoryState = directoryState
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        browser = NSBrowser()
        browser.delegate = self
        browser.minColumnWidth = 200
        browser.columnResizingType = .userColumnResizing
        browser.reusesColumns = false
        
        // Hide column titles/header
        browser.isTitled = false
        
        // Set custom cell class
        browser.setCellClass(FileBrowserCell.self)
        
        browser.allowsBranchSelection = false
        browser.allowsEmptySelection = true
        browser.allowsMultipleSelection = false

        view = browser
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: directoryState
        )
    }
    
    override func viewDidLayout() {
        super.viewDidLayout()
        
        // Hide the outer scroll view's scroller and background
        if let scrollView = browser.subviews.first as? NSScrollView {
            // Hide vertical scroller
            scrollView.hasVerticalScroller = false
            // Hide horizontal scroller
            scrollView.hasHorizontalScroller = false
            
            scrollView.wantsLayer = true
            
            // Hide background views
            for subview in scrollView.subviews {
                let className = String(describing: type(of: subview))
                if className.contains("Background") {
                    subview.isHidden = true
                }
                // Also hide visual effect view
                for subsubview in subview.subviews {
                    if subsubview is NSVisualEffectView {
                        subsubview.isHidden = true
                    }
                }
            }
            
            // Hide column scrollers and column backgrounds
            let clipView = scrollView.contentView
            if let columnsContainer = clipView.documentView {
                // Make columns container transparent
                columnsContainer.wantsLayer = true
                columnsContainer.layer?.backgroundColor = NSColor.clear.cgColor
                
                for columnView in columnsContainer.subviews {
                    // Hide scroller in each column
                    for subview in columnView.subviews {
                        if subview is NSScroller {
                            subview.isHidden = true
                        }
                        // Hide background in each column
                        let colClassName = String(describing: type(of: subview))
                        if colClassName.contains("Background") {
                            subview.isHidden = true
                            for bgSubview in subview.subviews {
                                if bgSubview is NSVisualEffectView {
                                    bgSubview.isHidden = true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        rootItems = directoryState.filteredItems
        browser.loadColumnZero()
    }
    
    @objc private func directoryItemsDidChange() {
        rootItems = directoryState.filteredItems
        browser.loadColumnZero()
    }
    
    private func loadChildren(for item: FileItem) -> [FileItem] {
        var items: [FileItem] = []
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: item.url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            for fileURL in contents {
                if let child = FileItem(url: fileURL) {
                    items.append(child)
                }
            }
            items.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch { }
        return items
    }
    
    func reloadData() {
        rootItems = directoryState.filteredItems
        browser.loadColumnZero()
    }
    
    func clearSelection() {
        selectedItem = nil
    }
    
    func startRenamingSelected() {
        guard let item = selectedItem else { return }
        let url = item.url
        
        // Use a rename dialog
        let alert = NSAlert()
        alert.messageText = "Rename"
        alert.informativeText = "Enter new name:"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        textField.stringValue = url.lastPathComponent
        alert.accessoryView = textField
        alert.window.initialFirstResponder = textField
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let newName = textField.stringValue.trimmingCharacters(in: .whitespaces)
            guard !newName.isEmpty, !newName.contains("/") else { return }
            
            let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
            guard !FileManager.default.fileExists(atPath: newURL.path) else { return }
            
            do {
                try FileManager.default.moveItem(at: url, to: newURL)
                directoryState.reload()
            } catch {
                print("Error renaming: \(error)")
            }
        }
    }
    
    override func keyDown(with event: NSEvent) {
        let keyCode = event.keyCode
        switch keyCode {
        case 36: // Return key - start renaming
            startRenamingSelected()
        case 49:
            handleSpace()
        default:
            super.keyDown(with: event)
        }
    }
    
    private func handleSpace() {
        guard !selectedItems.isEmpty else { return }
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().refreshCurrentPreviewItem()
        } else {
            QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
        }
    }
    
    private func notifySelectionChange() {
        NotificationCenter.default.post(
            name: .selectionDidChange,
            object: self,
            userInfo: ["count": selectedItems.count]
        )
    }
    
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        Task { @MainActor in
            panel.dataSource = self
            panel.delegate = self
        }
    }
    
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        Task { @MainActor in
            panel.dataSource = nil
            panel.delegate = nil
        }
    }
}

extension ColumnViewController: NSBrowserDelegate {
    
    // MARK: - Item-based data source methods
    
    func browser(_ browser: NSBrowser, numberOfChildrenOfItem item: Any?) -> Int {
        // Handle preview item
        if item is PreviewItem {
            return 0
        }
        
        guard let fileItem = item as? FileItem else { 
            return rootItems.count
        }
        
        // For files, return 1 preview item
        if !fileItem.isDirectory {
            return 1
        }
        
        return loadChildren(for: fileItem).count
    }
    
    func browser(_ browser: NSBrowser, child index: Int, ofItem item: Any?) -> Any {
        // Handle file - return preview item
        if let fileItem = item as? FileItem, !fileItem.isDirectory {
            return PreviewItem(fileItem: fileItem)
        }
        
        if let fileItem = item as? FileItem {
            let children = loadChildren(for: fileItem)
            guard index >= 0 && index < children.count else { return fileItem }
            return children[index]
        }
        guard index >= 0 && index < rootItems.count else { 
            return FileItem(url: directoryState.currentURL)! 
        }
        return rootItems[index]
    }
    
    func browser(_ browser: NSBrowser, isLeafItem item: Any?) -> Bool {
        // Preview item is a leaf
        if item is PreviewItem {
            return true
        }
        
        guard item is FileItem else { return true }
        // Files are not leaf - they show preview column
        // Directories are not leaf - they show contents
        return false
    }
    
    func browser(_ browser: NSBrowser, objectValueForItem item: Any?) -> Any? {
        if item is PreviewItem {
            return "Preview"
        }
        guard let fileItem = item as? FileItem else { return nil }
        return fileItem.name
    }
    
    // MARK: - Row height
    
    func browser(_ browser: NSBrowser, heightOfRow row: Int, inColumn columnIndex: Int) -> CGFloat {
        // Check if this column shows a preview
        if let item = getItemAt(row: row, column: columnIndex), item is PreviewItem {
            // Get the column height
            return browser.frame.height - 20
        }
        return 24
    }
    
    // MARK: - Cell configuration - set icon

    func browser(_ browser: NSBrowser, willDisplayCell cell: Any, atRow row: Int, column: Int) {
        guard let browserCell = cell as? FileBrowserCell else { return }

        // Get the item for this row
        let item = getItemAt(row: row, column: column)

        if let item = item as? FileItem {
            // Set the icon
            let icon = NSWorkspace.shared.icon(forFile: item.url.path)
            icon.size = NSSize(width: 16, height: 16)
            browserCell.image = icon

            // Set leaf status - files show preview column, so they have children
            browserCell.isLeaf = false
        }
    }
    
    // MARK: - Helper to get item at row/column
    
    private func getItemAt(row: Int, column: Int) -> Any? {
        if column == 0 {
            guard row < rootItems.count else { return nil }
            return rootItems[row]
        } else {
            // Traverse to find the item at this row and column
            var currentItems: [Any] = rootItems
            for c in 0..<column {
                let r = browser.selectedRow(inColumn: c)
                if r >= 0 && r < currentItems.count {
                    let parentItem = currentItems[r]
                    if let fileItem = parentItem as? FileItem {
                        if fileItem.isDirectory {
                            currentItems = loadChildren(for: fileItem)
                        } else {
                            // File shows preview item
                            currentItems = [PreviewItem(fileItem: fileItem)]
                        }
                    }
                }
            }
            return row < currentItems.count ? currentItems[row] : nil
        }
    }
    
    // MARK: - Selection handling
    
    func browser(_ browser: NSBrowser, selectionDidChange items: [Any]) {
        selectedItem = items.first as? FileItem
        notifySelectionChange()
        updateWindowTitleFromSelection()
    }
    
    func browser(_ browser: NSBrowser, didChangeLastColumn oldLastColumn: Int, toColumn column: Int) {
        // Remove existing preview
        previewPanelView?.removeFromSuperview()
        previewPanelView = nil
        
        // Get the selected item from the previous column
        if column > 0 {
            let selectedRow = browser.selectedRow(inColumn: column - 1)
            var currentItems: [Any] = rootItems
            for c in 0..<(column - 1) {
                let r = browser.selectedRow(inColumn: c)
                if r >= 0 && r < currentItems.count {
                    let parentItem = currentItems[r]
                    if let fileItem = parentItem as? FileItem {
                        if fileItem.isDirectory {
                            currentItems = loadChildren(for: fileItem)
                        } else {
                            // File - this shouldn't happen in the middle of traversal
                            // but handle it gracefully
                            currentItems = [PreviewItem(fileItem: fileItem)]
                        }
                    }
                }
            }
            
            if selectedRow >= 0 && selectedRow < currentItems.count {
                let selectedItem = currentItems[selectedRow]
                
                // Check if this is a file - show preview
                if let fileItem = selectedItem as? FileItem, !fileItem.isDirectory {
                    showPreviewInColumn(column, for: fileItem)
                } else if let fileItem = selectedItem as? FileItem {
                    // Directory - update window title
                    NotificationCenter.default.post(
                        name: .columnViewSelectionChanged,
                        object: self,
                        userInfo: ["directoryName": fileItem.name]
                    )
                }
            }
        } else {
            // At root column, show current directory
            NotificationCenter.default.post(
                name: .columnViewSelectionChanged,
                object: self,
                userInfo: ["directoryName": directoryState.currentURL.lastPathComponent]
            )
        }
    }
    
    private func showPreviewInColumn(_ column: Int, for fileItem: FileItem) {
        // Find the columns container
        guard let scrollView = browser.subviews.first as? NSScrollView else {
            return
        }
        
        let clipView = scrollView.contentView
        guard let columnsContainer = clipView.documentView else {
            return
        }
        
        // Get the column view for this column index
        let columnViews = columnsContainer.subviews
        guard column < columnViews.count else {
            return
        }
        
        let columnView = columnViews[column]
        let columnFrame = columnView.frame
        
        // Find NSClipView and hide its NSBrowserTableView
        if let clipView = columnView.subviews.first(where: { $0 is NSClipView }) as? NSClipView {
            if let tableView = clipView.documentView {
                tableView.isHidden = true
            }
        }
        
        // Create preview view and add to column view with explicit frame
        let preview = PreviewPanelView()
        preview.frame = NSRect(x: 0, y: 0, width: columnFrame.width, height: columnFrame.height)
        preview.autoresizingMask = [.width, .height]
        preview.update(with: fileItem)
        columnView.addSubview(preview)
        
        previewPanelView = preview
    }
    
    private func updateWindowTitleFromSelection() {
        guard let item = selectedItem else { return }
        NotificationCenter.default.post(
            name: .columnViewSelectionChanged,
            object: self,
            userInfo: ["item": item]
        )
    }
    
    // MARK: - Column width
    
    func browser(_ browser: NSBrowser, sizeToFitWidthOfColumn columnIndex: Int) -> CGFloat {
        return 235
    }
}

extension ColumnViewController: QLPreviewPanelDataSource {
    
    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { selectedItems.count }
    }
    
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            let items = selectedItems
            guard index >= 0 && index < items.count else { return nil }
            return items[index].url as QLPreviewItem
        }
    }
}

extension ColumnViewController: QLPreviewPanelDelegate {
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool { false }
}

// MARK: - Notification

extension Notification.Name {
    static let columnViewSelectionChanged = Notification.Name("columnViewSelectionChanged")
}