// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
@preconcurrency import Quartz
@preconcurrency import AVFoundation
import UniformTypeIdentifiers

// MARK: - Key Handling Browser

class KeyHandlingBrowser: NSBrowser {
    var onKeyDown: ((NSEvent) -> Void)?
    var onMouseDown: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // If Quick Look panel is visible, forward arrow keys to the panel
        if QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible {
            let keyCode = event.keyCode
            // 123=Left, 124=Right, 125=Down, 126=Up
            if keyCode == 123 || keyCode == 124 || keyCode == 125 || keyCode == 126 {
                // Send event to app level so QLPreviewPanel can handle it
                NSApp.sendEvent(event)
                return
            }
        }

        super.keyDown(with: event)
        onKeyDown?(event)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        onMouseDown?()
    }
}

// MARK: - Column Preview View

class ColumnPreviewView: NSView {
    
    private var currentFileItem: FileItem?
    private var imageView: NSImageView!
    private var textView: NSScrollView!
    private var textContent: NSTextView!
    private var iconView: NSImageView!
    private var detailsStack: NSStackView!
    
    init() {
        super.init(frame: .zero)
        setupView()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupView() {
        wantsLayer = true
        
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        // Preview area
        let previewContainer = NSView()
        previewContainer.wantsLayer = true
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(previewContainer)
        
        NSLayoutConstraint.activate([
            previewContainer.heightAnchor.constraint(equalTo: stack.heightAnchor, multiplier: 0.6),
            previewContainer.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ])
        
        // Image preview
        imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true
        previewContainer.addSubview(imageView)
        
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),
            imageView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),
            imageView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -12)
        ])
        
        // Text preview
        textView = NSScrollView()
        textView.hasVerticalScroller = false
        textView.borderType = .noBorder
        textView.drawsBackground = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isHidden = true
        previewContainer.addSubview(textView)
        
        textContent = NSTextView()
        textContent.isEditable = false
        textContent.isSelectable = true
        textContent.font = NSFont.systemFont(ofSize: 11)
        textContent.textContainerInset = NSSize(width: 8, height: 8)
        textContent.drawsBackground = false
        textView.documentView = textContent
        
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 8),
            textView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 8),
            textView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -8),
            textView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -8)
        ])
        
        // Icon preview (fallback)
        iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.isHidden = true
        previewContainer.addSubview(iconView)
        
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 128),
            iconView.heightAnchor.constraint(equalToConstant: 128)
        ])
        
        // Separator
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(separator)
        
        NSLayoutConstraint.activate([
            separator.heightAnchor.constraint(equalToConstant: 1),
            separator.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ])
        
        // Details
        let detailsContainer = NSView()
        detailsContainer.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(detailsContainer)
        
        detailsStack = NSStackView()
        detailsStack.orientation = .vertical
        detailsStack.alignment = .leading
        detailsStack.spacing = 2
        detailsStack.translatesAutoresizingMaskIntoConstraints = false
        detailsContainer.addSubview(detailsStack)
        
        NSLayoutConstraint.activate([
            detailsStack.topAnchor.constraint(equalTo: detailsContainer.topAnchor, constant: 12),
            detailsStack.leadingAnchor.constraint(equalTo: detailsContainer.leadingAnchor, constant: 12),
            detailsStack.trailingAnchor.constraint(equalTo: detailsContainer.trailingAnchor, constant: -12),
            detailsStack.bottomAnchor.constraint(equalTo: detailsContainer.bottomAnchor, constant: -12)
        ])
    }
    
    func update(with item: FileItem?) {
        currentFileItem = item
        
        imageView.isHidden = true
        textView.isHidden = true
        iconView.isHidden = true
        
        guard let item = item else { return }
        
        let ext = item.url.pathExtension.lowercased()
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "ico"]
        
        if imageExtensions.contains(ext) {
            imageView.isHidden = false
            if let image = NSImage(contentsOf: item.url) {
                imageView.image = image
            } else {
                imageView.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
        } else if ["mp4", "mov", "avi", "mkv", "m4v"].contains(ext) {
            imageView.isHidden = false
            let asset = AVAsset(url: item.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            DispatchQueue.global().async {
                do {
                    let cgImage = try generator.copyCGImage(at: .zero, actualTime: nil)
                    DispatchQueue.main.async {
                        self.imageView.image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.imageView.image = NSImage(systemSymbolName: "video", accessibilityDescription: nil)
                    }
                }
            }
        } else if ["txt", "md", "json", "xml", "swift", "py", "js", "ts", "css", "html"].contains(ext) {
            textView.isHidden = false
            if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe),
               let text = String(data: data.prefix(50000), encoding: .utf8) {
                textContent.string = text
            } else {
                textContent.string = "Unable to read file"
            }
        } else {
            iconView.isHidden = false
            let icon = NSWorkspace.shared.icon(forFile: item.url.path)
            iconView.image = IconRenderer.bitmap(icon, pixels: 256) // 2x for retina
        }
        
        updateDetails(for: item)
    }
    
    private func updateDetails(for item: FileItem) {
        detailsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        
        let attrs = try? FileManager.default.attributesOfItem(atPath: item.url.path)
        let size = attrs?[.size] as? Int64 ?? 0
        let created = attrs?[.creationDate] as? Date
        let modified = attrs?[.modificationDate] as? Date
        
        addDetail(label: "Name", value: item.name)
        addDetail(label: "Size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        if let created = created {
            addDetail(label: "Created", value: formatDate(created))
        }
        if let modified = modified {
            addDetail(label: "Modified", value: formatDate(modified))
        }
    }
    
    private func addDetail(label: String, value: String) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        
        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        labelField.textColor = NSColor.tertiaryLabelColor
        row.addArrangedSubview(labelField)
        
        let valueField = NSTextField(labelWithString: value)
        valueField.font = NSFont.systemFont(ofSize: 10)
        valueField.textColor = NSColor.tertiaryLabelColor
        row.addArrangedSubview(valueField)
        
        detailsStack.addArrangedSubview(row)
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Preview Item (virtual item for file preview column)

class PreviewItem {
    let fileItem: FileItem
    
    init(fileItem: FileItem) {
        self.fileItem = fileItem
    }
}

// MARK: - Custom Browser Cell with centered text

class FileBrowserCell: NSBrowserCell {

    // Tag color for indicator
    var tagColor: NSColor?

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
        // Draw selection background over entire row if highlighted
        if isHighlighted {
            let fullRowRect = NSRect(
                x: 0,
                y: cellFrame.origin.y,
                width: controlView.bounds.width,
                height: cellFrame.height
            )
            let path = NSBezierPath(roundedRect: fullRowRect.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6)
            
            // Use system selection color (compatible with macOS 13)
            NSColor.selectedContentBackgroundColor.setFill()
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

        // Draw tag indicator (color dot at bottom-left of icon)
        if let color = tagColor {
            let dotSize: CGFloat = 10
            let dotX = iconX - 2
            let dotY = iconY - 2
            let dotRect = NSRect(x: dotX, y: dotY, width: dotSize, height: dotSize)

            // Draw white border
            let borderPath = NSBezierPath(roundedRect: dotRect, xRadius: dotSize/2, yRadius: dotSize/2)
            NSColor.white.setFill()
            borderPath.fill()

            // Draw colored dot
            let innerRect = dotRect.insetBy(dx: 1.5, dy: 1.5)
            let colorPath = NSBezierPath(roundedRect: innerRect, xRadius: (dotSize-3)/2, yRadius: (dotSize-3)/2)
            color.setFill()
            colorPath.fill()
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
        
        // Use white text when highlighted for better contrast
        let textColor: NSColor = isHighlighted ? .white : .labelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: textColor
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
    private var previewPanelView: ColumnPreviewView?
    
    // Cache for loaded children to avoid repeated filesystem access
    private var childrenCache: [URL: [FileItem]] = [:]
    // Cache for icons
    private var iconCache: [URL: NSImage] = [:]
    // Cache for column items to avoid repeated traversal
    private var columnItemsCache: [Int: [Any]] = [:]
    // Cache for tag colors
    private var tagColorCache: [URL: NSColor?] = [:]
    // Flag to track if UI has been configured
    private var hasConfiguredUI = false

    // Pending selection and edit after reload
    var pendingSelectAndEditURL: URL?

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
        browser = KeyHandlingBrowser()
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
        
        // Set key handler
        (browser as? KeyHandlingBrowser)?.onKeyDown = { [weak self] event in
            self?.handleKeyDown(event)
        }

        // Set mouse down handler for pane activation
        (browser as? KeyHandlingBrowser)?.onMouseDown = { [weak self] in
            // Notify that this pane should become active
            if let dirState = self?.directoryState {
                NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)
            }
        }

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
        
        // Only configure UI once to avoid performance issues
        guard !hasConfiguredUI else { return }
        hasConfiguredUI = true
        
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
        // Clear cache when directory changes
        childrenCache.removeAll()
        iconCache.removeAll()
        columnItemsCache.removeAll()
        tagColorCache.removeAll()
        rootItems = directoryState.filteredItems
        browser.loadColumnZero()
    }
    
    private func loadChildren(for item: FileItem) -> [FileItem] {
        // Check cache first
        if let cached = childrenCache[item.url] {
            return cached
        }

        var items: [FileItem] = []
        do {
            // Prefetch all needed properties to avoid multiple file system calls
            let contents = try FileManager.default.contentsOfDirectory(
                at: item.url,
                includingPropertiesForKeys: [
                    .nameKey, .isDirectoryKey, .isHiddenKey, .fileSizeKey,
                    .contentModificationDateKey, .creationDateKey, .isSymbolicLinkKey,
                    .contentTypeKey, .typeIdentifierKey
                ],
                options: [.skipsHiddenFiles]
            )
            for fileURL in contents {
                if let child = FileItem(url: fileURL) {
                    items.append(child)
                }
            }
            items.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch { }

        // Cache the result
        childrenCache[item.url] = items
        return items
    }
    
    private func getCachedIcon(for url: URL) -> NSImage {
        if let cached = iconCache[url] {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let bitmap = IconRenderer.bitmap(icon, pixels: 32)
        iconCache[url] = bitmap
        return bitmap
    }
    
    func reloadData() {
        // Clear cache on reload
        childrenCache.removeAll()
        iconCache.removeAll()
        columnItemsCache.removeAll()
        tagColorCache.removeAll()
        rootItems = directoryState.filteredItems
        browser.loadColumnZero()

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            if let index = rootItems.firstIndex(where: { $0.url == url }) {
                pendingSelectAndEditURL = nil
                // Don't resume watcher yet - wait for rename to complete
                browser.selectRowIndexes(IndexSet(integer: index), inColumn: 0)
                browser.scrollRowToVisible(index, inColumn: 0)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.startRenamingSelected()
                }
            } else {
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        }
    }

    /// Immediately update tag indicator for items at given URLs
    func updateTagIndicators(for urls: [URL], tagName: String?) {
        // Force reload the browser to update tag indicators
        // This ensures tag colors are updated immediately
        browser.loadColumnZero()
    }
    
    func clearSelection() {
        selectedItem = nil
    }

    func selectAll() {
        // Column view doesn't support multi-selection in the traditional sense
        // NSBrowser single-selects by default, so selectAll doesn't apply the same way
        // We just keep the current selection
    }

    func selectItemAtIndex(_ index: Int) {
        guard index >= 0 && index < rootItems.count else { return }
        // In column view, select the item in the first column
        browser.selectRowIndexes(IndexSet(integer: index), inColumn: 0)
        browser.scrollRowToVisible(index, inColumn: 0)
        if index < rootItems.count {
            selectedItem = rootItems[index]
        }
    }

    func startRenamingSelected() {
        guard let item = selectedItem else {
            directoryState.resumeWatcher()
            return
        }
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
            guard !newName.isEmpty, !newName.contains("/") else {
                directoryState.resumeWatcher()
                return
            }

            let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
            guard !FileManager.default.fileExists(atPath: newURL.path) else {
                directoryState.resumeWatcher()
                return
            }

            do {
                try FileManager.default.moveItem(at: url, to: newURL)
                directoryState.resumeWatcher()
                directoryState.reload()
            } catch {
                print("Error renaming: \(error)")
                directoryState.resumeWatcher()
            }
        } else {
            // Cancel button
            directoryState.resumeWatcher()
        }
    }

    func startRenamingFile(at url: URL) {
        // Find the item in rootItems
        for (index, item) in rootItems.enumerated() {
            if item.url == url {
                // Select the item in the first column
                browser.selectRowIndexes(IndexSet(integer: index), inColumn: 0)
                browser.scrollRowToVisible(index, inColumn: 0)
                selectedItem = item

                // Start renaming after a short delay
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.startRenamingSelected()
                }
                return
            }
        }
    }
    
    private func handleKeyDown(_ event: NSEvent) {
        let keyCode = event.keyCode
        switch keyCode {
        case 36: // Return key - start renaming
            startRenamingSelected()
        case 49:
            handleSpace()
        default:
            break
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
            // Set the icon using cache
            browserCell.image = getCachedIcon(for: item.url)

            // Set tag color indicator using cache
            browserCell.tagColor = getCachedTagColor(for: item.url)

            // Set leaf status - files show preview column, so they have children
            browserCell.isLeaf = false
        }

        // Disable default highlight rendering - we handle it in draw()
        browserCell.backgroundStyle = .normal
    }

    private func getCachedTagColor(for url: URL) -> NSColor? {
        // Check cache first
        if let cached = tagColorCache[url] {
            return cached
        }
        // Look up tag color
        if let tagName = TagManager.shared.getTag(for: url),
           let color = TagManager.labelColors.first(where: { $0.name == tagName })?.color {
            tagColorCache[url] = color
            return color
        }
        tagColorCache[url] = nil
        return nil
    }
    
    // MARK: - Helper to get item at row/column
    
    private func getItemAt(row: Int, column: Int) -> Any? {
        if column == 0 {
            guard row < rootItems.count else { return nil }
            return rootItems[row]
        }
        
        // Check if we have cached items for this column
        if let cachedItems = columnItemsCache[column] {
            guard row < cachedItems.count else { return nil }
            return cachedItems[row]
        }
        
        // Build items for this column by traversing from root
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
        
        // Cache the items for this column
        columnItemsCache[column] = currentItems
        
        return row < currentItems.count ? currentItems[row] : nil
    }
    
    // MARK: - Selection handling
    
    func browser(_ browser: NSBrowser, selectionDidChange items: [Any]) {
        // Clear column cache when selection changes
        columnItemsCache.removeAll()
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
        let preview = ColumnPreviewView()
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