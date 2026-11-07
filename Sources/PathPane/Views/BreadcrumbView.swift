// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Breadcrumb Button

class BreadcrumbButton: NSButton {

    // MARK: - Properties

    var url: URL?
}

// MARK: - Breadcrumb View

class BreadcrumbView: NSView {

    // MARK: - Properties

    var currentURL: URL? {
        didSet {
            if !isEditing {
                updateBreadcrumbs()
            }
        }
    }

    var onBreadcrumbClick: ((URL) -> Void)?
    var onPathSubmit: ((URL) -> Void)?

    private var isEditing: Bool = false

    // MARK: - UI Elements

    private let stackView: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var pathTextField: NSTextField = {
        let textField = NSTextField()
        textField.isEditable = true
        textField.isBordered = true
        textField.bezelStyle = .roundedBezel
        textField.font = .systemFont(ofSize: NSFont.systemFontSize)
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.isHidden = true
        textField.delegate = self
        textField.target = self
        textField.action = #selector(handlePathSubmit)
        return textField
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

        addSubview(stackView)
        addSubview(pathTextField)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stackView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            pathTextField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            pathTextField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            pathTextField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    // MARK: - Update

    private func updateBreadcrumbs() {
        // Clear existing buttons
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        guard let url = currentURL else { return }

        // Build path components
        var components: [(name: String, url: URL)] = []
        var currentPath = url

        // Add components from current to root
        while currentPath.path != "/" {
            components.insert((currentPath.lastPathComponent, currentPath), at: 0)
            currentPath = currentPath.deletingLastPathComponent()
        }

        // Add root
        components.insert(("/", URL(fileURLWithPath: "/")), at: 0)

        // Limit display if too long
        let maxDisplay = 10
        var startIndex = 0
        if components.count > maxDisplay {
            startIndex = components.count - maxDisplay
            addEllipsisButton()
        }

        // Create buttons for each component
        for (index, component) in components.enumerated() {
            if index < startIndex { continue }

            // Add separator
            if index > 0 {
                addSeparator()
            }

            // Add button
            addButton(name: component.name, url: component.url, isLast: index == components.count - 1)
        }
    }

    private func addEllipsisButton() {
        let ellipsis = NSTextField(labelWithString: "…")
        ellipsis.textColor = .secondaryLabelColor
        ellipsis.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        stackView.addArrangedSubview(ellipsis)

        addSeparator()
    }

    private func addSeparator() {
        let separator = NSTextField(labelWithString: "›")
        separator.textColor = .tertiaryLabelColor
        separator.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        separator.alignment = .center
        stackView.addArrangedSubview(separator)
    }

    private func addButton(name: String, url: URL, isLast: Bool) {
        let button = BreadcrumbButton(title: name, target: nil, action: nil)
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        button.bezelStyle = .inline
        button.target = self
        button.action = #selector(handleBreadcrumbClick(_:))
        button.url = url

        // Set text color through attributed title
        let color: NSColor = isLast ? .labelColor : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)
        ]
        button.attributedTitle = NSAttributedString(string: name, attributes: attrs)

        stackView.addArrangedSubview(button)
    }

    // MARK: - Editing

    func activateForEditing() {
        if isEditing { return }

        isEditing = true
        stackView.isHidden = true
        pathTextField.isHidden = false
        pathTextField.stringValue = currentURL?.path ?? ""
        window?.makeFirstResponder(pathTextField)

        // Select all text
        DispatchQueue.main.async {
            self.pathTextField.currentEditor()?.selectAll(nil)
        }
    }

    func deactivateEditing(shouldSave: Bool) {
        if !isEditing { return }

        if shouldSave {
            handlePathSubmit()
        } else {
            // Cancel editing, restore breadcrumb
            isEditing = false
            stackView.isHidden = false
            pathTextField.isHidden = true
            window?.makeFirstResponder(nil)
        }
    }

    // MARK: - Actions

    @objc private func handleBreadcrumbClick(_ sender: BreadcrumbButton) {
        guard let url = sender.url else { return }
        onBreadcrumbClick?(url)
    }

    @objc private func handlePathSubmit() {
        let inputPath = pathTextField.stringValue.trimmingCharacters(in: .whitespaces)

        // Expand tilde
        let expandedPath = NSString(string: inputPath).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedPath)

        // Validate path
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)

        if exists && isDirectory.boolValue {
            // Valid directory, navigate to it
            isEditing = false
            stackView.isHidden = false
            pathTextField.isHidden = true
            window?.makeFirstResponder(nil)
            onPathSubmit?(url)
        } else {
            // Invalid path, beep and stay in editing mode
            NSSound.beep()
            pathTextField.selectText(nil)
        }
    }

    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        // Check if click is on empty area (not on buttons)
        let point = convert(event.locationInWindow, from: nil)

        // If not editing and click is in empty space, activate editing
        if !isEditing {
            // Check if click is not on any button
            let clickedOnButton = stackView.arrangedSubviews.contains { subview in
                subview.frame.contains(point)
            }

            if !clickedOnButton {
                activateForEditing()
                return
            }
        }

        super.mouseDown(with: event)
    }

    // MARK: - Layout

    override var intrinsicContentSize: NSSize {
        return NSSize(width: NSView.noIntrinsicMetric, height: isEditing ? 36 : 28)
    }
}

// MARK: - NSTextFieldDelegate

extension BreadcrumbView: NSTextFieldDelegate {

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(cancelOperation(_:)) {
            // Escape key - cancel editing
            deactivateEditing(shouldSave: false)
            return true
        }
        return false
    }
}