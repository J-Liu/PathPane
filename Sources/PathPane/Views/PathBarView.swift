// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Path Bar View

class PathBarView: NSView {

    // MARK: - Properties

    var currentURL: URL? {
        didSet {
            updatePathComponents()
        }
    }
    
    /// For special routes like "recents" or "tag:"
    var specialRoute: String? {
        didSet {
            updateSpecialRoute()
        }
    }
    
    /// Title for special routes
    var specialTitle: String? {
        didSet {
            updateSpecialRoute()
        }
    }
    
    var onPathClick: ((URL) -> Void)?
    
    private var pathComponents: [(name: String, url: URL)] = []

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
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ])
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
            
            // Add separator if not first
            if index > 0 {
                let separator = NSImageView()
                separator.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
                separator.contentTintColor = .tertiaryLabelColor
                separator.translatesAutoresizingMaskIntoConstraints = false
                
                NSLayoutConstraint.activate([
                    separator.widthAnchor.constraint(equalToConstant: 8),
                    separator.heightAnchor.constraint(equalToConstant: 8)
                ])
                
                stackView.addArrangedSubview(separator)
            }
            
            // Create button
            let button = createPathButton(
                name: component.0,
                url: component.1,
                isLast: isLast
            )
            stackView.addArrangedSubview(button)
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
        let title = name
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
    
    @objc private func handlePathClick(_ sender: PathBarButton) {
        guard let url = sender.pathURL else { return }
        onPathClick?(url)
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