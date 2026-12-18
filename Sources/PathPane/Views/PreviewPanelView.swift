// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
@preconcurrency import AVFoundation
import UniformTypeIdentifiers

// MARK: - Preview Panel View

class PreviewPanelView: NSView {
    
    // MARK: - Properties
    
    private var currentFileItem: FileItem?
    private var imagePreviewView: NSImageView!
    private var videoPreviewView: NSImageView!
    private var textPreviewView: NSScrollView!
    private var textView: NSTextView!
    private var iconPreviewView: NSImageView!
    private var detailsStackView: NSStackView!
    private var previewContainerView: NSView!
    
    private let previewHeight: CGFloat = 320
    
    // MARK: - Initialization
    
    init() {
        super.init(frame: .zero)
        setupView()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    
    private func setupView() {
        wantsLayer = true
        // No background color - transparent
        
        // Main vertical stack
        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .centerX
        mainStack.spacing = 0
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mainStack)
        
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: topAnchor),
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        // Preview container (large area at top)
        previewContainerView = NSView()
        previewContainerView.wantsLayer = true
        // No background color for preview container
        previewContainerView.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(previewContainerView)
        
        NSLayoutConstraint.activate([
            previewContainerView.heightAnchor.constraint(equalToConstant: previewHeight),
            previewContainerView.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            previewContainerView.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor)
        ])
        
        // Image preview
        imagePreviewView = NSImageView()
        imagePreviewView.imageScaling = .scaleProportionallyUpOrDown
        imagePreviewView.translatesAutoresizingMaskIntoConstraints = false
        imagePreviewView.isHidden = true
        previewContainerView.addSubview(imagePreviewView)
        
        NSLayoutConstraint.activate([
            imagePreviewView.topAnchor.constraint(equalTo: previewContainerView.topAnchor, constant: 12),
            imagePreviewView.leadingAnchor.constraint(equalTo: previewContainerView.leadingAnchor, constant: 12),
            imagePreviewView.trailingAnchor.constraint(equalTo: previewContainerView.trailingAnchor, constant: -12),
            imagePreviewView.bottomAnchor.constraint(equalTo: previewContainerView.bottomAnchor, constant: -12)
        ])
        
        // Video preview (shows video thumbnail)
        videoPreviewView = NSImageView()
        videoPreviewView.imageScaling = .scaleProportionallyUpOrDown
        videoPreviewView.translatesAutoresizingMaskIntoConstraints = false
        videoPreviewView.isHidden = true
        previewContainerView.addSubview(videoPreviewView)
        
        NSLayoutConstraint.activate([
            videoPreviewView.topAnchor.constraint(equalTo: previewContainerView.topAnchor, constant: 12),
            videoPreviewView.leadingAnchor.constraint(equalTo: previewContainerView.leadingAnchor, constant: 12),
            videoPreviewView.trailingAnchor.constraint(equalTo: previewContainerView.trailingAnchor, constant: -12),
            videoPreviewView.bottomAnchor.constraint(equalTo: previewContainerView.bottomAnchor, constant: -12)
        ])
        
        // Text preview - no scrollbar
        textPreviewView = NSScrollView()
        textPreviewView.hasVerticalScroller = false
        textPreviewView.borderType = .noBorder
        textPreviewView.drawsBackground = false
        textPreviewView.translatesAutoresizingMaskIntoConstraints = false
        textPreviewView.isHidden = true
        previewContainerView.addSubview(textPreviewView)
        
        textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.systemFont(ofSize: 11)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textPreviewView.documentView = textView
        
        NSLayoutConstraint.activate([
            textPreviewView.topAnchor.constraint(equalTo: previewContainerView.topAnchor, constant: 8),
            textPreviewView.leadingAnchor.constraint(equalTo: previewContainerView.leadingAnchor, constant: 8),
            textPreviewView.trailingAnchor.constraint(equalTo: previewContainerView.trailingAnchor, constant: -8),
            textPreviewView.bottomAnchor.constraint(equalTo: previewContainerView.bottomAnchor, constant: -8)
        ])
        
        // Icon preview (for non-previewable files)
        iconPreviewView = NSImageView()
        iconPreviewView.imageScaling = .scaleProportionallyUpOrDown
        iconPreviewView.translatesAutoresizingMaskIntoConstraints = false
        iconPreviewView.isHidden = true
        previewContainerView.addSubview(iconPreviewView)
        
        NSLayoutConstraint.activate([
            iconPreviewView.centerXAnchor.constraint(equalTo: previewContainerView.centerXAnchor),
            iconPreviewView.centerYAnchor.constraint(equalTo: previewContainerView.centerYAnchor),
            iconPreviewView.widthAnchor.constraint(equalToConstant: 128),
            iconPreviewView.heightAnchor.constraint(equalToConstant: 128)
        ])
        
        // Separator
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(separator)
        
        NSLayoutConstraint.activate([
            separator.heightAnchor.constraint(equalToConstant: 1),
            separator.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor)
        ])
        
        // Details section
        let detailsContainer = NSView()
        detailsContainer.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(detailsContainer)
        
        detailsStackView = NSStackView()
        detailsStackView.orientation = .vertical
        detailsStackView.alignment = .leading
        detailsStackView.spacing = 1  // Reduced spacing
        detailsStackView.translatesAutoresizingMaskIntoConstraints = false
        detailsContainer.addSubview(detailsStackView)
        
        NSLayoutConstraint.activate([
            detailsStackView.topAnchor.constraint(equalTo: detailsContainer.topAnchor, constant: 12),
            detailsStackView.leadingAnchor.constraint(equalTo: detailsContainer.leadingAnchor, constant: 12),
            detailsStackView.trailingAnchor.constraint(equalTo: detailsContainer.trailingAnchor, constant: -12),
            detailsStackView.bottomAnchor.constraint(equalTo: detailsContainer.bottomAnchor, constant: -12)
        ])
        
        // Show empty state initially
        showEmptyState()
    }
    
    // MARK: - Public Methods
    
    func update(with item: FileItem?) {
        currentFileItem = item
        
        guard let item = item else {
            showEmptyState()
            return
        }
        
        // Hide all preview views first
        imagePreviewView.isHidden = true
        videoPreviewView.isHidden = true
        textPreviewView.isHidden = true
        iconPreviewView.isHidden = true
        
        // Determine file type and show appropriate preview
        let type = getFileType(for: item)
        
        // Delay to allow layout to complete
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            switch type {
            case .image:
                self.showImagePreview(for: item)
            case .video:
                self.showVideoPreview(for: item)
            case .text:
                self.showTextPreview(for: item)
            default:
                self.showIconPreview(for: item)
            }
        }
        
        // Update details
        updateDetails(for: item)
    }
    
    // MARK: - Preview Methods
    
    private func showEmptyState() {
        imagePreviewView.isHidden = true
        videoPreviewView.isHidden = true
        textPreviewView.isHidden = true
        iconPreviewView.isHidden = true
        iconPreviewView.image = nil
        clearDetails()
    }
    
    private func showImagePreview(for item: FileItem) {
        imagePreviewView.isHidden = false
        
        // Load image
        if let image = NSImage(contentsOf: item.url) {
            imagePreviewView.image = image
        } else {
            imagePreviewView.image = NSImage(systemSymbolName: "photo", accessibilityDescription: "Image")
        }
    }
    
    private func showVideoPreview(for item: FileItem) {
        videoPreviewView.isHidden = false
        
        // Generate video thumbnail
        let asset = AVAsset(url: item.url)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        
        let time = CMTime(seconds: 0, preferredTimescale: 600)
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let cgImage = try imageGenerator.copyCGImage(at: time, actualTime: nil)
                let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                DispatchQueue.main.async {
                    self.videoPreviewView.image = nsImage
                }
            } catch {
                DispatchQueue.main.async {
                    self.videoPreviewView.image = NSImage(systemSymbolName: "video", accessibilityDescription: "Video")
                }
            }
        }
    }
    
    private func showTextPreview(for item: FileItem) {
        textPreviewView.isHidden = false
        
        // Set frame explicitly based on container
        let containerBounds = previewContainerView.bounds
        textPreviewView.frame = NSRect(x: 8, y: 8, width: containerBounds.width - 16, height: containerBounds.height - 16)
        
        PPLog("previewContainerView bounds: \(containerBounds)")
        PPLog("textPreviewView frame after setting: \(textPreviewView.frame)")
        
        // Load text content (limit to first 100KB for performance)
        do {
            let maxSize: Int = 100 * 1024
            let data = try Data(contentsOf: item.url, options: [.mappedIfSafe])
            let limitedData = data.prefix(maxSize)
            
            if let text = String(data: limitedData, encoding: .utf8) {
                textView.string = text
                textView.textColor = NSColor.labelColor
                textView.backgroundColor = .clear
                textView.drawsBackground = false
                
                // Set textView frame to match scroll view
                textView.frame = NSRect(x: 0, y: 0, width: containerBounds.width - 16, height: containerBounds.height - 16)
                
                // Scroll to top
                textView.scrollToBeginningOfDocument(nil)
            } else {
                textView.string = "Unable to decode text file"
                textView.textColor = NSColor.secondaryLabelColor
            }
        } catch {
            textView.string = "Unable to read file: \(error.localizedDescription)"
            textView.textColor = NSColor.secondaryLabelColor
        }
    }
    
    private func showIconPreview(for item: FileItem) {
        iconPreviewView.isHidden = false
        
        // Get large icon
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.size = NSSize(width: 128, height: 128)
        iconPreviewView.image = icon
    }
    
    // MARK: - Details
    
    private func updateDetails(for item: FileItem) {
        clearDetails()
        
        // Get file attributes
        let fileManager = FileManager.default
        var sizeString = "—"
        var createdString = "—"
        var modifiedString = "—"
        var kindString = "—"
        let pathString = item.url.path
        
        do {
            let attributes = try fileManager.attributesOfItem(atPath: item.url.path)
            
            // Size
            if let size = attributes[.size] as? Int64 {
                sizeString = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }
            
            // Creation date
            if let created = attributes[.creationDate] as? Date {
                createdString = formatDate(created)
            }
            
            // Modification date
            if let modified = attributes[.modificationDate] as? Date {
                modifiedString = formatDate(modified)
            }
            
            // Kind
            if let type = attributes[.type] as? FileAttributeType {
                if type == .typeDirectory {
                    kindString = "Folder"
                } else {
                    // Get kind from UTI
                    if let uti = UTType(filenameExtension: item.url.pathExtension) {
                        kindString = uti.localizedDescription ?? "Document"
                    } else {
                        kindString = "Document"
                    }
                }
            }
        } catch {
            // Use defaults
        }
        
        // Add detail rows
        addDetailRow(label: "Name", value: item.name)
        addDetailRow(label: "Kind", value: kindString)
        addDetailRow(label: "Size", value: sizeString)
        addDetailRow(label: "Created", value: createdString)
        addDetailRow(label: "Modified", value: modifiedString)
        addDetailRow(label: "Path", value: pathString, isPath: true)
    }
    
    private func clearDetails() {
        detailsStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }
    
    private func addDetailRow(label: String, value: String, isPath: Bool = false) {
        let rowStack = NSStackView()
        rowStack.orientation = .horizontal
        rowStack.alignment = .firstBaseline
        rowStack.spacing = 8
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        
        // Label
        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        labelField.textColor = NSColor.tertiaryLabelColor
        labelField.setContentCompressionResistancePriority(.required, for: .horizontal)
        rowStack.addArrangedSubview(labelField)
        
        // Value
        let valueField: NSTextField
        if isPath {
            valueField = NSTextField(wrappingLabelWithString: value)
            valueField.font = NSFont.systemFont(ofSize: 10)
            valueField.textColor = NSColor.tertiaryLabelColor
            valueField.maximumNumberOfLines = 3
        } else {
            valueField = NSTextField(labelWithString: value)
            valueField.font = NSFont.systemFont(ofSize: 10)
            valueField.textColor = NSColor.tertiaryLabelColor
        }
        rowStack.addArrangedSubview(valueField)
        
        detailsStackView.addArrangedSubview(rowStack)
    }
    
    // MARK: - Helpers
    
    private enum FileType {
        case image
        case video
        case text
        case other
    }
    
    private func getFileType(for item: FileItem) -> FileType {
        let pathExtension = item.url.pathExtension.lowercased()
        
        // Image types
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "ico"]
        if imageExtensions.contains(pathExtension) {
            return .image
        }
        
        // Video types
        let videoExtensions = ["mp4", "mov", "avi", "mkv", "wmv", "flv", "webm", "m4v", "mpg", "mpeg", "3gp"]
        if videoExtensions.contains(pathExtension) {
            return .video
        }
        
        // Text types
        let textExtensions = ["txt", "md", "markdown", "json", "xml", "html", "css", "js", "ts", "swift", "py", "rb", "java", "c", "cpp", "h", "hpp", "m", "mm", "sh", "bash", "zsh", "yml", "yaml", "toml", "ini", "cfg", "conf", "log", "csv"]
        if textExtensions.contains(pathExtension) {
            return .text
        }
        
        // Check UTI for text content type
        if let uti = UTType(filenameExtension: pathExtension) {
            if uti.conforms(to: .text) {
                return .text
            }
        }
        
        // Check if it's a directory
        if item.isDirectory {
            return .other
        }
        
        return .other
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}