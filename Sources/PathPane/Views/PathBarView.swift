// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Path Bar View

class PathBarView: NSView {

    // MARK: - Properties

    var currentURL: URL? {
        didSet {
            if !isEditing {
                updatePathComponents()
            }
        }
    }
    
    /// DirectoryState to observe for changes
    var directoryState: DirectoryState? {
        didSet {
            // Remove old observer
            if let oldState = oldValue {
                NotificationCenter.default.removeObserver(self, name: .directoryStateURLDidChange, object: oldState)
            }
            // Add new observer
            if let newState = directoryState {
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(handleURLDidChange),
                    name: .directoryStateURLDidChange,
                    object: newState
                )
                // Update immediately with current URL
                currentURL = newState.currentURL
            }
        }
    }
    
    /// For special routes like "recents" or "tag:"
    var specialRoute: String? {
        didSet {
            if !isEditing {
                updateSpecialRoute()
            }
        }
    }
    
    /// Title for special routes
    var specialTitle: String? {
        didSet {
            if !isEditing {
                updateSpecialRoute()
            }
        }
    }
    
    var onPathClick: ((URL) -> Void)?
    
    private var pathComponents: [(name: String, url: URL)] = []
    private var isEditing = false

    // MARK: - UI Elements

    private let stackView: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.distribution = .fill
        return stack
    }()
    
    private let scrollView: NSScrollView = {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        return scrollView
    }()
    
    // Editing mode UI
    private lazy var pathTextField: PathTextField = {
        let textField = PathTextField()
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.isBordered = true
        textField.bezelStyle = .roundedBezel
        textField.font = .systemFont(ofSize: 11)
        textField.placeholderString = "Enter path..."
        textField.delegate = self
        textField.isHidden = true
        return textField
    }()
    
    private lazy var completionWindow: PathCompletionWindow = {
        let window = PathCompletionWindow()
        window.onCompletionSelected = { [weak self] completion in
            self?.applyCompletion(completion)
        }
        return window
    }()

    // MARK: - Initialization

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubviews()
        setupConstraints()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    private func setupSubviews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        
        // Add top border
        let topBorder = NSView()
        topBorder.translatesAutoresizingMaskIntoConstraints = false
        topBorder.wantsLayer = true
        topBorder.layer?.backgroundColor = NSColor.separatorColor.cgColor
        addSubview(topBorder)
        
        NSLayoutConstraint.activate([
            topBorder.topAnchor.constraint(equalTo: topAnchor),
            topBorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBorder.heightAnchor.constraint(equalToConstant: 0.5)
        ])
        
        scrollView.documentView = stackView
        addSubview(scrollView)
        addSubview(pathTextField)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            
            pathTextField.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            pathTextField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            pathTextField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            pathTextField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
    }
    
    // MARK: - Mouse Events
    
    override func mouseDown(with event: NSEvent) {
        // Double click anywhere to enter edit mode
        if event.clickCount == 2 && !isEditing {
            enterEditMode()
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: - Edit Mode
    
    func enterEditMode() {
        guard !isEditing else { return }
        isEditing = true
        
        // Set current path in text field, with trailing /
        if let url = currentURL {
            var path = url.path
            if !path.hasSuffix("/") {
                path += "/"
            }
            pathTextField.stringValue = path
        } else {
            pathTextField.stringValue = "/"
        }
        
        // Show text field, hide breadcrumbs
        scrollView.isHidden = true
        pathTextField.isHidden = false
        
        // Make text field first responder and move cursor to end (don't select all)
        window?.makeFirstResponder(pathTextField)
        if let editor = pathTextField.currentEditor() {
            let length = pathTextField.stringValue.count
            editor.selectedRange = NSRange(location: length, length: 0)
        }
    }
    
    func exitEditMode(accept: Bool) {
        guard isEditing else { return }
        isEditing = false
        
        // Hide completion window
        completionWindow.hide()
        
        if accept {
            // Validate and navigate to the path
            var path = pathTextField.stringValue.trimmingCharacters(in: .whitespaces)
            
            // Remove trailing / for validation (directories can have it)
            if path.hasSuffix("/") && path != "/" {
                path = String(path.dropLast())
            }
            
            let url = URL(fileURLWithPath: path)
            
            // Check if path exists and is a directory
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            
            if exists && isDirectory.boolValue {
                // Navigate to the new directory
                onPathClick?(url)
            } else {
                // Path doesn't exist or is not a directory, beep and stay in edit mode
                NSSound.beep()
                isEditing = true  // Stay in edit mode
                return
            }
        }
        
        // Show breadcrumbs, hide text field
        pathTextField.isHidden = true
        scrollView.isHidden = false
        
        // Update display
        updatePathComponents()
    }
    
    // MARK: - Path Completion
    
    private func updateCompletions() {
        let currentPath = pathTextField.stringValue
        
        // Get the directory to search in
        let directory: URL
        let partialName: String
        
        if currentPath.hasSuffix("/") {
            directory = URL(fileURLWithPath: currentPath)
            partialName = ""
        } else {
            let lastSlash = currentPath.lastIndex(of: "/") ?? currentPath.startIndex
            let dirPath = String(currentPath[..<lastSlash])
            directory = URL(fileURLWithPath: dirPath.isEmpty ? "/" : dirPath)
            partialName = String(currentPath[currentPath.index(after: lastSlash)...])
        }
        
        // Get matching subdirectories
        var completions: [String] = []
        do {
            let items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            for item in items {
                let isDirectory = try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false
                if isDirectory && item.lastPathComponent.localizedCaseInsensitiveContains(partialName) {
                    completions.append(item.path + "/")
                }
            }
        } catch {
            // Directory doesn't exist, no completions
        }
        
        // Show completions
        if !completions.isEmpty {
            let textFieldRect = pathTextField.bounds
            completionWindow.showCompletions(completions, relativeTo: textFieldRect, in: pathTextField)
        } else {
            completionWindow.hide()
        }
    }
    
    private func applyCompletion(_ completion: String) {
        pathTextField.stringValue = completion
        window?.makeFirstResponder(pathTextField)
        // Move cursor to end
        if let editor = pathTextField.currentEditor() {
            editor.selectedRange = NSRange(location: completion.count, length: 0)
        }
        updateCompletions()
    }

    // MARK: - Update
    
    private func updateSpecialRoute() {
        // Clear existing views
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pathComponents.removeAll()
        
        guard let route = specialRoute, let title = specialTitle else { return }
        
        // Create a label for the special route
        let icon: String
        if route == "recents" {
            icon = "clock"
        } else if route.hasPrefix("tag:") {
            icon = "tag"
        } else {
            icon = "folder"
        }
        
        let labelView = createSpecialRouteLabel(title: title, iconName: icon)
        stackView.addArrangedSubview(labelView)
    }
    
    private func createSpecialRouteLabel(title: String, iconName: String) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        
        let imageView = NSImageView()
        imageView.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        imageView.contentTintColor = .secondaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        
        container.addSubview(imageView)
        container.addSubview(label)
        
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            
            label.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            
            container.heightAnchor.constraint(equalToConstant: 20)
        ])
        
        return container
    }

    private func updatePathComponents() {
        // Clear existing views
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pathComponents.removeAll()
        
        // Clear special route if we have a URL
        specialRoute = nil
        specialTitle = nil
        
        guard let url = currentURL else { return }
        
        // Build path components from root to current
        var current = url
        var components: [(String, URL)] = []
        
        // Add all ancestors
        while current.path != "/" {
            components.insert((current.lastPathComponent, current), at: 0)
            current = current.deletingLastPathComponent()
        }
        
        // Add root
        components.insert(("/", URL(fileURLWithPath: "/")), at: 0)
        
        // Create buttons for each component
        for (index, component) in components.enumerated() {
            let isLast = index == components.count - 1
            
            // Add separator arrow if not first
            if index > 0 {
                // Arrow shows subdirectories of the parent component
                let parentURL = components[index - 1].1
                let arrowButton = createArrowButton(parentURL: parentURL)
                stackView.addArrangedSubview(arrowButton)
            }
            
            // Create button
            let button = createPathButton(
                name: component.0,
                url: component.1,
                isLast: isLast
            )
            stackView.addArrangedSubview(button)
        }
        
        // Add arrow after the last component to show its subdirectories
        if let lastComponent = components.last {
            let arrowButton = createArrowButton(parentURL: lastComponent.1)
            stackView.addArrangedSubview(arrowButton)
        }
    }
    
    private func createPathButton(name: String, url: URL, isLast: Bool) -> NSButton {
        let button = PathBarButton()
        button.target = self
        button.action = #selector(handlePathClick(_:))
        button.pathURL = url
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = .systemFont(ofSize: 11)
        
        // Create attributed title with icon
        let title = MainWindowController.displayName(for: name)
        let color: NSColor = isLast ? .labelColor : .secondaryLabelColor
        
        // Add icon for root
        if url.path == "/" {
            let image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            button.image = image
            button.imagePosition = .imageLeading
            button.title = "Macintosh HD"
        } else {
            // Add folder icon for non-last items
            if !isLast {
                let image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
                button.image = image
                button.imagePosition = .imageLeading
                button.image?.size = NSSize(width: 11, height: 11)
            } else {
                // Last item shows folder icon
                let image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
                button.image = image
                button.imagePosition = .imageLeading
                button.image?.size = NSSize(width: 11, height: 11)
            }
            button.title = title
        }
        
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: 11)
        ]
        button.attributedTitle = NSAttributedString(string: button.title, attributes: attrs)
        
        // Add hover effect
        button.wantsLayer = true
        button.layer?.cornerRadius = 4
        
        return button
    }
    
    // MARK: - Actions
    
    @objc private func handleURLDidChange() {
        // Exit edit mode if active
        if isEditing {
            exitEditMode(accept: false)
        }
        // Update current URL from directory state
        currentURL = directoryState?.currentURL
    }
    
    @objc private func handlePathClick(_ sender: PathBarButton) {
        guard let url = sender.pathURL else { return }
        onPathClick?(url)
    }
    
    // MARK: - Arrow Button
    
    private func createArrowButton(parentURL: URL) -> ArrowButton {
        let button = ArrowButton()
        button.parentURL = parentURL
        let chevronImage = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        button.image = chevronImage
        button.contentTintColor = .tertiaryLabelColor
        button.bezelStyle = .inline
        button.isBordered = false
        button.target = self
        button.action = #selector(handleArrowClick(_:))
        button.toolTip = "Show subdirectories"
        button.imagePosition = .imageOnly
        
        return button
    }
    
    @objc private func handleArrowClick(_ sender: ArrowButton) {
        guard let parentURL = sender.parentURL else { return }
        showSubdirectoryMenu(for: parentURL, from: sender)
    }
    
    private func showSubdirectoryMenu(for parentURL: URL, from view: NSView) {
        let menu = NSMenu()
        
        // Get subdirectories
        do {
            let items = try FileManager.default.contentsOfDirectory(
                at: parentURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            
            // Sort by name
            let sortedItems = items.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            
            for item in sortedItems {
                let isDirectory = try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false
                if isDirectory {
                    let menuItem = NSMenuItem(title: item.lastPathComponent, action: #selector(handleSubdirMenuClick(_:)), keyEquivalent: "")
                    menuItem.target = self
                    menuItem.representedObject = item
                    menuItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
                    menu.addItem(menuItem)
                }
            }
        } catch {
            // Cannot read directory, add empty item
            let emptyItem = NSMenuItem(title: "Cannot access", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        }
        
        if menu.items.isEmpty {
            let emptyItem = NSMenuItem(title: "No subdirectories", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        }
        
        // Show menu
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }
    
    @objc private func handleSubdirMenuClick(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onPathClick?(url)
    }
}

// MARK: - NSTextFieldDelegate

extension PathBarView: NSTextFieldDelegate {
    
    func controlTextDidChange(_ obj: Notification) {
        // Update completions as user types
        updateCompletions()
    }
    
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)):
            // Enter key - if completion window is visible, select completion; otherwise confirm path
            if completionWindow.isVisible {
                completionWindow.confirmSelection()
                return true
            }
            exitEditMode(accept: true)
            return true
        case #selector(cancelOperation(_:)):
            // Escape key - cancel editing
            exitEditMode(accept: false)
            return true
        case #selector(moveUp(_:)):
            // Up arrow
            completionWindow.selectPrevious()
            return true
        case #selector(moveDown(_:)):
            // Down arrow
            completionWindow.selectNext()
            return true
        case #selector(insertTab(_:)):
            // Tab key - confirm completion
            if completionWindow.isVisible {
                completionWindow.confirmSelection()
                return true
            }
            return false
        default:
            return false
        }
    }
}

// MARK: - Path Bar Button

class PathBarButton: NSButton {
    var pathURL: URL?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupTrackingArea()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTrackingArea()
    }
    
    private func setupTrackingArea() {
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        let trackingArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
    }
    
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
    }
    
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        layer?.backgroundColor = nil
    }
}

// MARK: - Arrow Button

class ArrowButton: NSButton {
    
    var parentURL: URL?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupTrackingArea()
        wantsLayer = true
        layer?.cornerRadius = 4
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTrackingArea()
        wantsLayer = true
        layer?.cornerRadius = 4
    }
    
    private func setupTrackingArea() {
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        let trackingArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
    }
    
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        contentTintColor = .secondaryLabelColor
    }
    
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        layer?.backgroundColor = nil
        contentTintColor = .tertiaryLabelColor
    }
}

// MARK: - Path Bar Helper

extension PathBarView {
    
    /// Get ancestor URLs for the current URL
    static func ancestors(of url: URL) -> [URL] {
        var ancestors: [URL] = []
        var current = url
        
        while current.path != "/" {
            ancestors.insert(current, at: 0)
            current = current.deletingLastPathComponent()
        }
        
        // Add root
        ancestors.insert(URL(fileURLWithPath: "/"), at: 0)
        
        return ancestors
    }
}