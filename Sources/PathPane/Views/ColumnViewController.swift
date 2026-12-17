// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Column Data

struct ColumnData {
    let id = UUID()
    let url: URL
    var items: [FileItem] = []
    var selectedPath: String?
}

// MARK: - Column View Controller

class ColumnViewController: NSViewController {
    
    // MARK: - Properties
    
    let directoryState: DirectoryState
    private var columns: [ColumnData] = []
    private var lastNavigation: URL?
    
    var selectedItems: [FileItem] {
        var items: [FileItem] = []
        for column in columns {
            if let path = column.selectedPath,
               let item = column.items.first(where: { $0.url.path == path }) {
                items.append(item)
            }
        }
        return items
    }
    
    // MARK: - UI Elements
    
    private lazy var scrollView: NSScrollView = {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        return scrollView
    }()
    
    private lazy var columnsContainer: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let columnWidth: CGFloat = 235
    
    // MARK: - Initialization
    
    init(directoryState: DirectoryState) {
        self.directoryState = directoryState
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Lifecycle
    
    override func loadView() {
        let containerView = NSView()
        containerView.wantsLayer = true
        view = containerView
        
        scrollView.documentView = columnsContainer
        containerView.addSubview(scrollView)
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            
            columnsContainer.heightAnchor.constraint(equalTo: containerView.heightAnchor)
        ])
        
        // Observe directory changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryDidChange),
            name: .directoryDidChange,
            object: nil
        )
        
        // Initialize first column
        loadColumn(for: directoryState.currentURL)
    }
    
    // MARK: - Column Management
    
    private func loadColumn(for url: URL) {
        let column = ColumnData(url: url)
        columns = [column]
        rebuildColumnsUI()
        
        directoryState.load(url: url) { [weak self] result in
            DispatchQueue.main.async {
                self?.updateColumnData(for: url, items: self?.directoryState.filteredItems ?? [])
            }
        }
    }
    
    private func updateColumnData(for url: URL, items: [FileItem]) {
        guard let index = columns.firstIndex(where: { $0.url == url }) else { return }
        columns[index].items = items
        rebuildColumnsUI()
    }
    
    private func rebuildColumnsUI() {
        // Remove all existing column views
        columnsContainer.subviews.forEach { $0.removeFromSuperview() }
        
        var leadingAnchor = columnsContainer.leadingAnchor
        var columnViews: [NSView] = []
        
        for (index, column) in columns.enumerated() {
            let columnView = createColumnView(for: column, index: index)
            columnsContainer.addSubview(columnView)
            
            NSLayoutConstraint.activate([
                columnView.leadingAnchor.constraint(equalTo: leadingAnchor),
                columnView.topAnchor.constraint(equalTo: columnsContainer.topAnchor),
                columnView.bottomAnchor.constraint(equalTo: columnsContainer.bottomAnchor),
                columnView.widthAnchor.constraint(equalToConstant: columnWidth)
            ])
            
            leadingAnchor = columnView.trailingAnchor
            columnViews.append(columnView)
            
            // Add divider
            if index < columns.count - 1 {
                let divider = NSView()
                divider.wantsLayer = true
                divider.layer?.backgroundColor = NSColor.separatorColor.cgColor
                columnsContainer.addSubview(divider)
                
                NSLayoutConstraint.activate([
                    divider.leadingAnchor.constraint(equalTo: columnView.trailingAnchor),
                    divider.topAnchor.constraint(equalTo: columnsContainer.topAnchor),
                    divider.bottomAnchor.constraint(equalTo: columnsContainer.bottomAnchor),
                    divider.widthAnchor.constraint(equalToConstant: 1)
                ])
                
                leadingAnchor = divider.trailingAnchor
            }
        }
        
        // Update container width constraint
        let totalWidth = CGFloat(columns.count) * columnWidth + CGFloat(max(0, columns.count - 1))
        columnsContainer.removeConstraints(columnsContainer.constraints.filter { $0.firstAttribute == .width })
        NSLayoutConstraint.activate([
            columnsContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: totalWidth)
        ])
        
        // Scroll to show last column
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.scrollToLastColumn()
        }
    }
    
    private func createColumnView(for column: ColumnData, index: Int) -> NSView {
        let containerView = NSView()
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        containerView.translatesAutoresizingMaskIntoConstraints = false
        
        // Create scroll view for column content
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(scrollView)
        
        // Create table view
        let tableView = NSTableView()
        tableView.style = .plain
        tableView.rowSizeStyle = .default
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.translatesAutoresizingMaskIntoConstraints = false
        
        // Add single column
        let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        tableColumn.title = ""
        tableView.addTableColumn(tableColumn)
        
        tableView.dataSource = ColumnDataSource(items: column.items)
        tableView.delegate = ColumnDelegate(
            column: column,
            onSelect: { [weak self] item in
                self?.handleItemSelection(item, in: index)
            }
        )
        
        scrollView.documentView = tableView
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])
        
        return containerView
    }
    
    // MARK: - Selection Handling
    
    private func handleItemSelection(_ item: FileItem, in columnIndex: Int) {
        // Update selection in current column
        columns[columnIndex].selectedPath = item.url.path
        
        // Truncate columns after current
        columns = Array(columns.prefix(columnIndex + 1))
        
        if item.isDirectory {
            // Open new column for directory
            let newColumn = ColumnData(url: item.url)
            columns.append(newColumn)
            rebuildColumnsUI()
            
            // Load directory contents
            let subState = DirectoryState()
            subState.load(url: item.url) { [weak self] result in
                DispatchQueue.main.async {
                    if let index = self?.columns.firstIndex(where: { $0.url == item.url }) {
                        self?.columns[index].items = subState.filteredItems
                        self?.rebuildColumnsUI()
                    }
                }
            }
            
            // Navigate directory state
            directoryState.load(url: item.url) { _ in }
        }
        
        // Notify selection change
        NotificationCenter.default.post(
            name: .selectionDidChange,
            object: self,
            userInfo: ["count": 1]
        )
    }
    
    private func scrollToLastColumn() {
        guard let lastColumn = columns.last else { return }
        // Scroll to reveal the last column
        let totalWidth = CGFloat(columns.count) * columnWidth
        let scrollViewWidth = scrollView.bounds.width
        
        if totalWidth > scrollViewWidth {
            let newOrigin = NSPoint(x: totalWidth - scrollViewWidth + 20, y: 0)
            scrollView.contentView.scroll(to: newOrigin)
        }
    }
    
    // MARK: - Notifications
    
    @objc private func directoryDidChange(_ notification: Notification) {
        guard let url = notification.userInfo?["url"] as? URL else { return }
        
        if lastNavigation?.path != url.path {
            lastNavigation = url
            loadColumn(for: url)
        }
    }
    
    // MARK: - Public Methods
    
    func reloadData() {
        rebuildColumnsUI()
    }
    
    func startRenamingSelected() {
        // TODO: Implement inline renaming
    }
    
    func clearSelection() {
        for i in columns.indices {
            columns[i].selectedPath = nil
        }
        rebuildColumnsUI()
    }
}

// MARK: - Column Data Source

private class ColumnDataSource: NSObject, NSTableViewDataSource {
    private var items: [FileItem]
    
    init(items: [FileItem]) {
        self.items = items
    }
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        return items.count
    }
    
    func item(at row: Int) -> FileItem? {
        guard row >= 0 && row < items.count else { return nil }
        return items[row]
    }
    
    func updateItems(_ items: [FileItem]) {
        self.items = items
    }
}

// MARK: - Column Delegate

private class ColumnDelegate: NSObject, NSTableViewDelegate {
    private let column: ColumnData
    private let onSelect: (FileItem) -> Void
    
    init(column: ColumnData, onSelect: @escaping (FileItem) -> Void) {
        self.column = column
        self.onSelect = onSelect
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let dataSource = tableView.dataSource as? ColumnDataSource,
              let item = dataSource.item(at: row) else { return nil }
        
        let cellIdentifier = NSUserInterfaceItemIdentifier("ColumnCell")
        var cell = tableView.makeView(withIdentifier: cellIdentifier, owner: nil) as? NSTableCellView
        
        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = cellIdentifier
            
            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(imageView)
            cell?.imageView = imageView
            
            let textField = NSTextField()
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.lineBreakMode = .byTruncatingTail
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell?.addSubview(textField)
            cell?.textField = textField
            
            let chevron = NSImageView()
            chevron.translatesAutoresizingMaskIntoConstraints = false
            chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
            chevron.contentTintColor = .secondaryLabelColor
            cell?.addSubview(chevron)
            
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell!.leadingAnchor, constant: 8),
                imageView.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),
                
                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                
                chevron.trailingAnchor.constraint(equalTo: cell!.trailingAnchor, constant: -8),
                chevron.centerYAnchor.constraint(equalTo: cell!.centerYAnchor),
                chevron.widthAnchor.constraint(equalToConstant: 12),
                chevron.heightAnchor.constraint(equalToConstant: 12)
            ])
        }
        
        // Configure cell
        cell?.textField?.stringValue = item.name
        cell?.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
        cell?.imageView?.image?.size = NSSize(width: 16, height: 16)
        
        // Show/hide chevron for folders
        if let chevron = cell?.viewWithTag(100) as? NSImageView {
            chevron.isHidden = !item.isDirectory
        }
        
        // Apply cut appearance
        let opacity = FileClipboard.shared.opacity(for: item.url.path)
        cell?.layer?.opacity = Float(opacity)
        
        return cell
    }
    
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tableView = notification.object as? NSTableView,
              let dataSource = tableView.dataSource as? ColumnDataSource else { return }
        
        let selectedRow = tableView.selectedRow
        guard let item = dataSource.item(at: selectedRow) else { return }
        
        onSelect(item)
    }
}

// MARK: - Notification Extension

extension Notification.Name {
    static let directoryDidChange = Notification.Name("PathPane.directoryDidChange")
}