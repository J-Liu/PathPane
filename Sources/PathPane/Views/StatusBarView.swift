// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Status Bar View

class StatusBarView: NSView {

    // MARK: - Properties

    var itemCount: Int = 0 {
        didSet {
            updateLabel()
        }
    }

    var selectedCount: Int = 0 {
        didSet {
            updateLabel()
        }
    }
    
    /// Override status text (used during search)
    var statusText: String? {
        didSet {
            updateLabel()
        }
    }
    
    var showIconSizeSlider: Bool = false {
        didSet {
            updateSliderVisibility()
        }
    }
    
    var iconSize: Double = 64 {
        didSet {
            iconSizeSlider?.doubleValue = iconSize
        }
    }
    
    var onIconSizeChange: ((Double) -> Void)?
    
    var isLoading: Bool = false {
        didSet {
            updateLoadingIndicator()
        }
    }
    
    // Progress tracking
    var progressFraction: Double? {
        didSet {
            updateProgressView()
        }
    }
    
    var progressText: String? {
        didSet {
            updateProgressLabel()
        }
    }
    
    var progressBytes: Int64 = 0 {
        didSet {
            updateProgressBytes()
        }
    }

    // MARK: - UI Elements

    private lazy var statusLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private lazy var loadingIndicator: NSProgressIndicator = {
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .mini
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.isHidden = true
        return indicator
    }()
    
    // Progress bar for operations
    private lazy var progressBar: NSProgressIndicator = {
        let indicator = NSProgressIndicator()
        indicator.style = .bar
        indicator.controlSize = .small
        indicator.isIndeterminate = false
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.isHidden = true
        return indicator
    }()
    
    private lazy var progressLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isHidden = true
        return label
    }()
    
    private lazy var bytesLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isHidden = true
        return label
    }()
    
    private lazy var cancelButton: NSButton = {
        let button = NSButton()
        button.title = "Cancel"
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isHidden = true
        button.target = self
        button.action = #selector(handleCancel)
        return button
    }()
    
    // Icon size slider elements
    private lazy var smallIconView: NSImageView = {
        let imageView = NSImageView()
        imageView.image = NSImage(systemSymbolName: "square", accessibilityDescription: nil)
        imageView.contentTintColor = .secondaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()
    
    private lazy var largeIconView: NSImageView = {
        let imageView = NSImageView()
        imageView.image = NSImage(systemSymbolName: "square", accessibilityDescription: nil)
        imageView.contentTintColor = .secondaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()
    
    private lazy var iconSizeSlider: NSSlider? = {
        let slider = NSSlider()
        slider.minValue = 40
        slider.maxValue = 96
        slider.doubleValue = iconSize
        slider.target = self
        slider.action = #selector(handleSliderChange(_:))
        slider.translatesAutoresizingMaskIntoConstraints = false
        return slider
    }()
    
    private lazy var sliderContainer: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        
        view.addSubview(smallIconView)
        view.addSubview(iconSizeSlider!)
        view.addSubview(largeIconView)
        
        NSLayoutConstraint.activate([
            smallIconView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            smallIconView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            
            iconSizeSlider!.leadingAnchor.constraint(equalTo: smallIconView.trailingAnchor, constant: 4),
            iconSizeSlider!.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            iconSizeSlider!.widthAnchor.constraint(equalToConstant: 100),
            
            largeIconView.leadingAnchor.constraint(equalTo: iconSizeSlider!.trailingAnchor, constant: 4),
            largeIconView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            largeIconView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        
        return view
    }()
    
    // Progress container
    private lazy var progressContainer: NSView = {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        
        view.addSubview(progressBar)
        view.addSubview(progressLabel)
        view.addSubview(bytesLabel)
        view.addSubview(cancelButton)
        
        NSLayoutConstraint.activate([
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            progressBar.widthAnchor.constraint(equalToConstant: 100),
            
            progressLabel.leadingAnchor.constraint(equalTo: progressBar.trailingAnchor, constant: 8),
            progressLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            
            bytesLabel.leadingAnchor.constraint(equalTo: progressLabel.trailingAnchor, constant: 8),
            bytesLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            
            cancelButton.leadingAnchor.constraint(equalTo: bytesLabel.trailingAnchor, constant: 8),
            cancelButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            cancelButton.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor)
        ])
        
        return view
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

        addSubview(loadingIndicator)
        addSubview(statusLabel)
        addSubview(progressContainer)
        addSubview(sliderContainer)
        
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
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            loadingIndicator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            loadingIndicator.centerYAnchor.constraint(equalTo: centerYAnchor),
            loadingIndicator.widthAnchor.constraint(equalToConstant: 16),
            loadingIndicator.heightAnchor.constraint(equalToConstant: 16),
            
            statusLabel.leadingAnchor.constraint(equalTo: loadingIndicator.trailingAnchor, constant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            
            progressContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            progressContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            
            sliderContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            sliderContainer.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    
    private func updateSliderVisibility() {
        sliderContainer.isHidden = !showIconSizeSlider
    }
    
    private func updateLoadingIndicator() {
        if isLoading {
            loadingIndicator.isHidden = false
            loadingIndicator.startAnimation(nil)
        } else {
            loadingIndicator.stopAnimation(nil)
            loadingIndicator.isHidden = true
        }
    }
    
    private func updateProgressView() {
        if let fraction = progressFraction {
            progressBar.isHidden = false
            progressBar.doubleValue = fraction
            progressContainer.isHidden = false
        } else {
            progressBar.isHidden = true
            if progressText == nil {
                progressContainer.isHidden = true
            }
        }
    }
    
    private func updateProgressLabel() {
        if let text = progressText {
            progressLabel.stringValue = text
            progressLabel.isHidden = false
            progressContainer.isHidden = false
        } else {
            progressLabel.isHidden = true
        }
    }
    
    private func updateProgressBytes() {
        if progressBytes > 0 {
            bytesLabel.stringValue = ByteCountFormatter.string(fromByteCount: progressBytes, countStyle: .file)
            bytesLabel.isHidden = false
        } else {
            bytesLabel.isHidden = true
        }
    }

    // MARK: - Update

    private func updateLabel() {
        if let text = statusText {
            statusLabel.stringValue = text
        } else if selectedCount > 0 {
            statusLabel.stringValue = "\(selectedCount) selected"
        } else {
            statusLabel.stringValue = "\(itemCount) items"
        }
    }
    
    // MARK: - Actions
    
    var onCancelAction: (() -> Void)?
    
    @objc private func handleCancel() {
        onCancelAction?()
    }
    
    @objc private func handleSliderChange(_ sender: NSSlider) {
        let newSize = sender.doubleValue
        iconSize = newSize
        onIconSizeChange?(newSize)
    }
}

// MARK: - File Status Bar View

/// A simplified status bar for use in file list view
class FileListStatusBarView: NSView {
    
    // MARK: - Properties
    
    var itemCount: Int = 0 {
        didSet {
            updateLabel()
        }
    }
    
    var selectedCount: Int = 0 {
        didSet {
            updateLabel()
        }
    }
    
    // MARK: - UI Elements
    
    private lazy var statusLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private lazy var loadingIndicator: NSProgressIndicator = {
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .mini
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.isHidden = true
        return indicator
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
        
        addSubview(loadingIndicator)
        addSubview(statusLabel)
        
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
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            loadingIndicator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            loadingIndicator.centerYAnchor.constraint(equalTo: centerYAnchor),
            loadingIndicator.widthAnchor.constraint(equalToConstant: 16),
            loadingIndicator.heightAnchor.constraint(equalToConstant: 16),
            
            statusLabel.leadingAnchor.constraint(equalTo: loadingIndicator.trailingAnchor, constant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    
    // MARK: - Update
    
    private func updateLabel() {
        if selectedCount > 0 {
            statusLabel.stringValue = "\(selectedCount) selected"
        } else {
            statusLabel.stringValue = "\(itemCount) items"
        }
    }
    
    var isLoading: Bool = false {
        didSet {
            if isLoading {
                loadingIndicator.isHidden = false
                loadingIndicator.startAnimation(nil)
            } else {
                loadingIndicator.stopAnimation(nil)
                loadingIndicator.isHidden = true
            }
        }
    }
}