// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Result of a file conflict dialog
enum FileConflictResult {
    case replace
    case skip
    case keepBoth
    case cancel
}

/// Dialog for resolving file conflicts during copy/move operations
@MainActor
final class FileConflictDialog: NSWindowController, NSWindowDelegate {
    
    // MARK: - Properties
    
    private let sourceURL: URL
    private let destinationURL: URL
    private var result: FileConflictResult = .cancel
    private let completionHandler: (FileConflictResult) -> Void
    
    // MARK: - UI Elements
    
    private lazy var sourceIconView: NSImageView = {
        let view = NSImageView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.imageScaling = .scaleProportionallyDown
        return view
    }()
    
    private lazy var destIconView: NSImageView = {
        let view = NSImageView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.imageScaling = .scaleProportionallyDown
        return view
    }()
    
    private lazy var sourceInfoLabel: NSTextField = {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.maximumNumberOfLines = 3
        return label
    }()
    
    private lazy var destInfoLabel: NSTextField = {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.maximumNumberOfLines = 3
        return label
    }()
    
    // MARK: - Initialization
    
    init(sourceURL: URL, destinationURL: URL, completion: @escaping (FileConflictResult) -> Void) {
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.completionHandler = completion
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 280),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        
        window.title = L("conflict.title")
        window.isReleasedWhenClosed = false
        
        super.init(window: window)
        
        window.delegate = self
        setupUI()
        loadFileInfo()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - UI Setup
    
    private func setupUI() {
        guard let contentView = window?.contentView else { return }
        
        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.spacing = 16
        mainStack.alignment = .leading
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        
        // Message
        let messageLabel = NSTextField(wrappingLabelWithString: L("conflict.message"))
        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(messageLabel)
        
        // File comparison
        let compareStack = NSStackView()
        compareStack.orientation = .horizontal
        compareStack.spacing = 20
        compareStack.alignment = .top
        compareStack.translatesAutoresizingMaskIntoConstraints = false
        
        // Source column
        let sourceColumn = createFileColumn(
            title: L("conflict.source"),
            iconView: sourceIconView,
            infoLabel: sourceInfoLabel
        )
        compareStack.addArrangedSubview(sourceColumn)
        
        // Arrow
        let arrowLabel = NSTextField(labelWithString: "→")
        arrowLabel.font = .systemFont(ofSize: 24)
        arrowLabel.textColor = .secondaryLabelColor
        arrowLabel.translatesAutoresizingMaskIntoConstraints = false
        compareStack.addArrangedSubview(arrowLabel)
        
        // Destination column
        let destColumn = createFileColumn(
            title: L("conflict.destination"),
            iconView: destIconView,
            infoLabel: destInfoLabel
        )
        compareStack.addArrangedSubview(destColumn)
        
        mainStack.addArrangedSubview(compareStack)
        
        // Buttons
        let buttonStack = NSStackView()
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 12
        buttonStack.alignment = .right
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        
        let replaceButton = NSButton(title: L("conflict.replace"), target: self, action: #selector(replaceClicked))
        replaceButton.bezelStyle = .push
        replaceButton.keyEquivalent = "\r"
        buttonStack.addArrangedSubview(replaceButton)
        
        let keepBothButton = NSButton(title: L("conflict.keepBoth"), target: self, action: #selector(keepBothClicked))
        keepBothButton.bezelStyle = .rounded
        buttonStack.addArrangedSubview(keepBothButton)
        
        let skipButton = NSButton(title: L("conflict.skip"), target: self, action: #selector(skipClicked))
        skipButton.bezelStyle = .rounded
        buttonStack.addArrangedSubview(skipButton)
        
        let cancelButton = NSButton(title: L("conflict.cancel"), target: self, action: #selector(cancelClicked))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}" // Escape
        buttonStack.addArrangedSubview(cancelButton)
        
        mainStack.addArrangedSubview(buttonStack)
        
        contentView.addSubview(mainStack)
        
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            mainStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20)
        ])
    }
    
    private func createFileColumn(title: String, iconView: NSImageView, infoLabel: NSTextField) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        
        iconView.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 48, weight: .regular))
        
        container.addSubview(titleLabel)
        container.addSubview(iconView)
        container.addSubview(infoLabel)
        
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: container.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            
            iconView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 48),
            iconView.heightAnchor.constraint(equalToConstant: 48),
            
            infoLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8),
            infoLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            infoLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
            infoLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            infoLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        return container
    }
    
    // MARK: - File Info
    
    private func loadFileInfo() {
        // Load icons
        sourceIconView.image = NSWorkspace.shared.icon(forFile: sourceURL.path)
        destIconView.image = NSWorkspace.shared.icon(forFile: destinationURL.path)
        
        // Load source info
        if let sourceInfo = try? FileManager.default.attributesOfItem(atPath: sourceURL.path) {
            let size = sourceInfo[.size] as? Int64 ?? 0
            let modDate = sourceInfo[.modificationDate] as? Date
            sourceInfoLabel.stringValue = formatFileInfo(name: sourceURL.lastPathComponent, size: size, modified: modDate)
        }
        
        // Load destination info
        if let destInfo = try? FileManager.default.attributesOfItem(atPath: destinationURL.path) {
            let size = destInfo[.size] as? Int64 ?? 0
            let modDate = destInfo[.modificationDate] as? Date
            destInfoLabel.stringValue = formatFileInfo(name: destinationURL.lastPathComponent, size: size, modified: modDate)
        }
    }
    
    private func formatFileInfo(name: String, size: Int64, modified: Date?) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let sizeStr = formatter.string(fromByteCount: size)
        
        let modStr: String
        if let modified {
            let df = DateFormatter()
            df.dateStyle = .medium
            df.timeStyle = .short
            modStr = df.string(from: modified)
        } else {
            modStr = "-"
        }
        
        return "\(name)\n\(sizeStr)\n\(modStr)"
    }
    
    // MARK: - Actions
    
    @objc private func replaceClicked() {
        result = .replace
        close()
    }
    
    @objc private func keepBothClicked() {
        result = .keepBoth
        close()
    }
    
    @objc private func skipClicked() {
        result = .skip
        close()
    }
    
    @objc private func cancelClicked() {
        result = .cancel
        close()
    }
    
    // MARK: - Window Delegate
    
    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.completionHandler(self?.result ?? .cancel)
        }
    }
    
    // MARK: - Public
    
    /// Show dialog and get result
    static func show(sourceURL: URL, destinationURL: URL) async -> FileConflictResult {
        await withCheckedContinuation { continuation in
            Task { @MainActor in
                let dialog = FileConflictDialog(sourceURL: sourceURL, destinationURL: destinationURL) { result in
                    continuation.resume(returning: result)
                }
                dialog.showWindow(nil)
                dialog.window?.makeKeyAndOrderFront(nil)
            }
        }
    }
}