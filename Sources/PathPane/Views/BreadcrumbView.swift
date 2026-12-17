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
    private var completionWindow: PathCompletionWindow?

    // MARK: - UI Elements

    private let stackView: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var pathTextField: PathTextField = {
        let textField = PathTextField()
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
        completionWindow = PathCompletionWindow()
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
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stackView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),

            pathTextField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            pathTextField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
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
        ellipsis.font = NSFont.systemFont(ofSize: 12)
        stackView.addArrangedSubview(ellipsis)

        addSeparator()
    }

    private func addSeparator() {
        let separator = NSTextField(labelWithString: "›")
        separator.textColor = .tertiaryLabelColor
        separator.font = NSFont.systemFont(ofSize: 10)
        separator.alignment = .center
        stackView.addArrangedSubview(separator)
    }

    private func addButton(name: String, url: URL, isLast: Bool) {
        let button = BreadcrumbButton(title: name, target: nil, action: nil)
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 12)
        button.bezelStyle = .inline
        button.target = self
        button.action = #selector(handleBreadcrumbClick(_:))
        button.url = url

        // Set text color through attributed title
        let color: NSColor = isLast ? .labelColor : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: 12)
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

        completionWindow?.hide()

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

    // MARK: - Path Completion

    private func updateCompletions(for input: String) {
        // Expand tilde
        let expanded = NSString(string: input).expandingTildeInPath

        // Get parent directory and prefix
        let url = URL(fileURLWithPath: expanded)
        let parentURL = url.deletingLastPathComponent()
        let prefix = url.lastPathComponent

        // Check if parent exists
        guard FileManager.default.fileExists(atPath: parentURL.path) else {
            completionWindow?.hide()
            return
        }

        // List contents of parent directory
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: parentURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )

            // Filter by prefix
            let matching = contents
                .filter { $0.lastPathComponent.lowercased().hasPrefix(prefix.lowercased()) }
                .map { $0.lastPathComponent }

            // Show completions
            if !matching.isEmpty {
                let textFieldRect = pathTextField.bounds
                completionWindow?.showCompletions(matching, relativeTo: textFieldRect, in: pathTextField)

                completionWindow?.onCompletionSelected = { [weak self] completion in
                    self?.insertCompletion(completion, for: input)
                }
            } else {
                completionWindow?.hide()
            }
        } catch {
            completionWindow?.hide()
        }
    }

    private func insertCompletion(_ completion: String, for input: String) {
        let expanded = NSString(string: input).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let parentPath = url.deletingLastPathComponent().path

        // Build new path
        let newPath = parentPath + "/" + completion
        pathTextField.stringValue = newPath

        // Move cursor to end
        if let editor = pathTextField.currentEditor() {
            editor.selectedRange = NSRange(location: newPath.count, length: 0)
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
        switch commandSelector {
        case #selector(insertNewline(_:)):
            // Enter key - confirm path or completion
            if completionWindow?.isVisible == true {
                completionWindow?.confirmSelection()
            } else {
                handlePathSubmit()
            }
            return true
        case #selector(cancelOperation(_:)):
            // Escape key - cancel editing
            completionWindow?.hide()
            deactivateEditing(shouldSave: false)
            return true
        case #selector(moveUp(_:)):
            // Up arrow
            completionWindow?.selectPrevious()
            return true
        case #selector(moveDown(_:)):
            // Down arrow
            completionWindow?.selectNext()
            return true
        case #selector(insertTab(_:)):
            // Tab key - confirm completion
            if completionWindow?.isVisible == true {
                completionWindow?.confirmSelection()
                return true
            }
            return false
        default:
            return false
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        // Update completions as user types
        let currentText = pathTextField.stringValue
        updateCompletions(for: currentText)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // Handle loss of focus
        if !isEditing {
            return
        }

        // Hide completion window
        completionWindow?.hide()
    }
}