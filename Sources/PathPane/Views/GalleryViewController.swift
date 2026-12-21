// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import Quartz
@preconcurrency import QuickLookThumbnailing
@preconcurrency import AVFoundation
import UniformTypeIdentifiers

// MARK: - Gallery Container View

class GalleryContainerView: NSView {
    var onKeyDown: ((NSEvent) -> Void)?
    var onMouseDown: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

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

// MARK: - Gallery View Controller

class GalleryViewController: NSViewController {

    // MARK: - Properties

    let directoryState: DirectoryState
    private var items: [FileItem] = []
    private var currentIndex: Int = 0
    private var thumbnailRequests: [URL: QLThumbnailGenerator.Request] = [:]

    // Pending selection and edit after reload
    var pendingSelectAndEditURL: URL?

    var selectedItems: [FileItem] {
        guard currentIndex >= 0 && currentIndex < items.count else { return [] }
        return [items[currentIndex]]
    }
    
    // MARK: - UI Elements
    
    private var previewContainer: NSView!
    private var imagePreview: NSImageView!
    private var iconPreview: NSImageView!
    private var textPreview: NSScrollView!
    private var textView: NSTextView!
    private var videoPreview: NSImageView!
    
    private var infoBar: NSView!
    private var nameLabel: NSTextField!
    private var kindLabel: NSTextField!
    
    private var thumbnailScrollView: NSScrollView!
    private var thumbnailCollectionView: NSCollectionView!
    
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
        let containerView = GalleryContainerView()
        containerView.onKeyDown = { [weak self] event in
            self?.handleKeyDown(event)
        }
        containerView.onMouseDown = { [weak self] in
            // Notify that this pane should become active
            if let dirState = self?.directoryState {
                NotificationCenter.default.post(name: .paneDidBecomeActive, object: dirState)
            }
        }
        view = containerView
        
        setupSubviews()
        setupConstraints()
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(directoryItemsDidChange),
            name: .directoryStateItemsDidChange,
            object: directoryState
        )
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        items = directoryState.filteredItems
        thumbnailCollectionView.reloadData()
        
        if !items.isEmpty {
            currentIndex = 0
            updatePreview(for: items[0])
            thumbnailCollectionView.selectItems(at: [IndexPath(item: 0, section: 0)], scrollPosition: .centeredHorizontally)
        }
    }
    
    deinit {
        Task { @MainActor [thumbnailRequests] in
            thumbnailRequests.values.forEach { request in
                QLThumbnailGenerator.shared.cancel(request)
            }
        }
    }
    
    // MARK: - Setup
    
    private func setupSubviews() {
        // Preview container (top area)
        previewContainer = NSView()
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(previewContainer)
        
        // Image preview
        imagePreview = NSImageView()
        imagePreview.imageScaling = .scaleProportionallyUpOrDown
        imagePreview.translatesAutoresizingMaskIntoConstraints = false
        imagePreview.isHidden = true
        imagePreview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imagePreview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        previewContainer.addSubview(imagePreview)
        
        // Icon preview (for non-previewable files)
        iconPreview = NSImageView()
        iconPreview.imageScaling = .scaleProportionallyUpOrDown
        iconPreview.translatesAutoresizingMaskIntoConstraints = false
        iconPreview.isHidden = true
        previewContainer.addSubview(iconPreview)
        
        // Text preview
        textPreview = NSScrollView()
        textPreview.hasVerticalScroller = true
        textPreview.hasHorizontalScroller = false
        textPreview.borderType = .bezelBorder
        textPreview.drawsBackground = true
        textPreview.translatesAutoresizingMaskIntoConstraints = false
        textPreview.isHidden = true
        previewContainer.addSubview(textPreview)
        
        textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.systemFont(ofSize: 12)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.drawsBackground = true
        textView.backgroundColor = NSColor.textBackgroundColor
        textPreview.documentView = textView
        
        // Video preview (thumbnail)
        videoPreview = NSImageView()
        videoPreview.imageScaling = .scaleProportionallyUpOrDown
        videoPreview.translatesAutoresizingMaskIntoConstraints = false
        videoPreview.isHidden = true
        videoPreview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        videoPreview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        previewContainer.addSubview(videoPreview)
        
        // Info bar (name --- kind)
        infoBar = NSView()
        infoBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(infoBar)
        
        nameLabel = NSTextField(labelWithString: "")
        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = NSColor.labelColor
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        infoBar.addSubview(nameLabel)
        
        kindLabel = NSTextField(labelWithString: "")
        kindLabel.font = NSFont.systemFont(ofSize: 12)
        kindLabel.textColor = NSColor.secondaryLabelColor
        kindLabel.translatesAutoresizingMaskIntoConstraints = false
        infoBar.addSubview(kindLabel)
        
        // Thumbnail scroll view (bottom strip)
        thumbnailScrollView = NSScrollView()
        thumbnailScrollView.hasVerticalScroller = false
        thumbnailScrollView.hasHorizontalScroller = true
        thumbnailScrollView.autohidesScrollers = true
        thumbnailScrollView.drawsBackground = false
        thumbnailScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(thumbnailScrollView)
        
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = NSSize(width: 80, height: 80)
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        
        thumbnailCollectionView = NSCollectionView()
        thumbnailCollectionView.collectionViewLayout = layout
        thumbnailCollectionView.isSelectable = true
        thumbnailCollectionView.allowsMultipleSelection = false
        thumbnailCollectionView.backgroundColors = [NSColor.clear]
        thumbnailCollectionView.dataSource = self
        thumbnailCollectionView.delegate = self
        thumbnailCollectionView.register(GalleryThumbnailItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("GalleryThumbnailItem"))
        
        thumbnailScrollView.documentView = thumbnailCollectionView
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            // Preview container - takes most of the space
            previewContainer.topAnchor.constraint(equalTo: view.topAnchor),
            previewContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewContainer.bottomAnchor.constraint(equalTo: infoBar.topAnchor),
            
            // Image preview - centered in container, constrained to container size
            imagePreview.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            imagePreview.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            imagePreview.widthAnchor.constraint(lessThanOrEqualTo: previewContainer.widthAnchor, multiplier: 0.9),
            imagePreview.heightAnchor.constraint(lessThanOrEqualTo: previewContainer.heightAnchor, multiplier: 0.9),
            imagePreview.widthAnchor.constraint(lessThanOrEqualToConstant: 800),
            imagePreview.heightAnchor.constraint(lessThanOrEqualToConstant: 600),
            
            // Icon preview - centered
            iconPreview.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            iconPreview.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            iconPreview.widthAnchor.constraint(equalToConstant: 128),
            iconPreview.heightAnchor.constraint(equalToConstant: 128),
            
            // Text preview - fills most of preview area
            textPreview.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 20),
            textPreview.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 20),
            textPreview.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -20),
            textPreview.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -20),
            
            // Video preview - centered, constrained
            videoPreview.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            videoPreview.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            videoPreview.widthAnchor.constraint(lessThanOrEqualTo: previewContainer.widthAnchor, multiplier: 0.9),
            videoPreview.heightAnchor.constraint(lessThanOrEqualTo: previewContainer.heightAnchor, multiplier: 0.9),
            videoPreview.widthAnchor.constraint(lessThanOrEqualToConstant: 800),
            videoPreview.heightAnchor.constraint(lessThanOrEqualToConstant: 600),
            
            // Info bar
            infoBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            infoBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            infoBar.bottomAnchor.constraint(equalTo: thumbnailScrollView.topAnchor),
            infoBar.heightAnchor.constraint(equalToConstant: 32),
            
            // Name label (left side)
            nameLabel.leadingAnchor.constraint(equalTo: infoBar.leadingAnchor, constant: 16),
            nameLabel.centerYAnchor.constraint(equalTo: infoBar.centerYAnchor),
            
            // Kind label (right side)
            kindLabel.trailingAnchor.constraint(equalTo: infoBar.trailingAnchor, constant: -16),
            kindLabel.centerYAnchor.constraint(equalTo: infoBar.centerYAnchor),
            
            // Thumbnail strip
            thumbnailScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            thumbnailScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            thumbnailScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            thumbnailScrollView.heightAnchor.constraint(equalToConstant: 100)
        ])
    }
    
    // MARK: - Public Methods

    func reloadData() {
        items = directoryState.filteredItems
        thumbnailCollectionView.reloadData()

        if !items.isEmpty {
            if currentIndex >= items.count {
                currentIndex = 0
            }
            updatePreview(for: items[currentIndex])
            thumbnailCollectionView.selectItems(at: [IndexPath(item: currentIndex, section: 0)], scrollPosition: .centeredHorizontally)
        } else {
            clearPreview()
        }

        // Handle pending select and edit
        if let url = pendingSelectAndEditURL {
            if let index = items.firstIndex(where: { $0.url == url }) {
                pendingSelectAndEditURL = nil
                // Don't resume watcher yet - wait for rename to complete
                currentIndex = index
                thumbnailCollectionView.selectItems(at: [IndexPath(item: index, section: 0)], scrollPosition: .centeredHorizontally)
                updatePreview(for: items[index])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    if let item = self?.thumbnailCollectionView.item(at: IndexPath(item: index, section: 0)) as? GalleryThumbnailItem {
                        item.startEditing()
                    }
                }
            } else {
                pendingSelectAndEditURL = nil
                directoryState.resumeWatcher()
            }
        }
    }

    /// Immediately update tag indicator for items at given URLs
    func updateTagIndicators(for urls: [URL], tagName: String?) {
        let color = tagName.flatMap { name in
            TagManager.labelColors.first(where: { $0.name == name })?.color
        }

        for item in thumbnailCollectionView.visibleItems() {
            guard let thumbnailItem = item as? GalleryThumbnailItem,
                  let itemURL = thumbnailItem.currentURL,
                  urls.contains(itemURL) else { continue }

            if let color = color {
                thumbnailItem.tagIndicator.isHidden = false
                thumbnailItem.tagIndicator.layer?.backgroundColor = color.cgColor
            } else {
                thumbnailItem.tagIndicator.isHidden = true
            }
        }
    }
    
    func clearSelection() {
        thumbnailCollectionView.deselectAll(nil)
    }

    func selectAll() {
        let itemCount = directoryState.filteredItems.count
        var indexPaths = Set<IndexPath>()
        for i in 0..<itemCount {
            indexPaths.insert(IndexPath(item: i, section: 0))
        }
        thumbnailCollectionView.selectItems(at: indexPaths, scrollPosition: [])
    }

    func trashSelected() {
        guard !selectedItems.isEmpty else { return }
        FileDeletionUtils.trashItems(selectedItems)
        directoryState.reload()
    }

    func selectItemAtIndex(_ index: Int) {
        guard index >= 0 && index < directoryState.filteredItems.count else { return }
        thumbnailCollectionView.deselectAll(nil)
        let indexPath = Set([IndexPath(item: index, section: 0)])
        thumbnailCollectionView.selectItems(at: indexPath, scrollPosition: .centeredHorizontally)
        // Also update the main preview
        currentIndex = index
        let item = directoryState.filteredItems[index]
        updatePreview(for: item)
    }
    
    /// Get target index for arrow key navigation (horizontal layout)
    func navigationIndex(forKeyCode keyCode: UInt16, currentIndex: Int, totalItems: Int) -> Int? {
        switch keyCode {
        case 123: // Left
            return max(0, currentIndex - 1)
        case 124: // Right
            return min(totalItems - 1, currentIndex + 1)
        case 126, 125: // Up/Down - not used in horizontal gallery
            return nil
        default:
            return nil
        }
    }

    func startRenamingSelected() {
        // Start renaming the current selected item in thumbnail strip
        let indexPath = IndexPath(item: currentIndex, section: 0)
        if let item = thumbnailCollectionView.item(at: indexPath) as? GalleryThumbnailItem {
            item.startEditing()
        }
    }

    func startRenamingFile(at url: URL) {
        // Find the index for this URL
        for (index, item) in items.enumerated() {
            if item.url == url {
                currentIndex = index
                thumbnailCollectionView.selectItems(at: [IndexPath(item: index, section: 0)], scrollPosition: .centeredHorizontally)
                updatePreview(for: item)

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    if let thumbnailItem = self?.thumbnailCollectionView.item(at: IndexPath(item: index, section: 0)) as? GalleryThumbnailItem {
                        thumbnailItem.startEditing()
                    }
                }
                return
            }
        }
    }
    
    // MARK: - Preview
    
    private func updatePreview(for item: FileItem) {
        // Hide all previews
        imagePreview.isHidden = true
        iconPreview.isHidden = true
        textPreview.isHidden = true
        videoPreview.isHidden = true
        
        // Update info bar
        nameLabel.stringValue = item.name
        kindLabel.stringValue = getKindString(for: item)
        
        // Determine file type and show appropriate preview
        let type = getFileType(for: item)

        switch type {
        case .image:
            showImagePreview(for: item)
        case .video:
            showVideoPreview(for: item)
        case .text:
            // Check if file is empty
            if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe),
               !data.isEmpty,
               let text = String(data: data.prefix(100 * 1024), encoding: .utf8),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showTextPreview(for: item)
            } else {
                // Empty text file - show document icon
                showEmptyTextIcon()
            }
        case .other:
            showIconPreview(for: item)
        }
        
        // Notify selection change
        NotificationCenter.default.post(
            name: .selectionDidChange,
            object: self,
            userInfo: ["count": 1]
        )
    }
    
    private func clearPreview() {
        imagePreview.isHidden = true
        iconPreview.isHidden = true
        textPreview.isHidden = true
        videoPreview.isHidden = true
        nameLabel.stringValue = ""
        kindLabel.stringValue = ""
    }
    
    private func showImagePreview(for item: FileItem) {
        imagePreview.isHidden = false
        
        if let image = NSImage(contentsOf: item.url) {
            // Get container size - use a reasonable max size to prevent expansion
            let containerSize = previewContainer.bounds.size
            let maxWidth: CGFloat = containerSize.width > 0 ? min(containerSize.width - 40, 800) : 600
            let maxHeight: CGFloat = containerSize.height > 0 ? min(containerSize.height - 40, 600) : 400
            let maxSize = NSSize(width: maxWidth, height: maxHeight)
            
            let imageSize = image.size
            let widthRatio = maxSize.width / imageSize.width
            let heightRatio = maxSize.height / imageSize.height
            let ratio = min(widthRatio, heightRatio, 1.0)
            
            let scaledSize = NSSize(width: floor(imageSize.width * ratio), height: floor(imageSize.height * ratio))
            
            // Create a new image with exact size
            let scaledImage = NSImage(size: scaledSize)
            scaledImage.lockFocus()
            image.draw(in: NSRect(origin: .zero, size: scaledSize), from: NSRect(origin: .zero, size: imageSize), operation: .copy, fraction: 1.0)
            scaledImage.unlockFocus()
            imagePreview.image = scaledImage
        } else {
            imagePreview.image = NSImage(systemSymbolName: "photo", accessibilityDescription: "Image")
        }
    }
    
    private func showVideoPreview(for item: FileItem) {
        videoPreview.isHidden = false
        
        let asset = AVAsset(url: item.url)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        
        let time = CMTime(seconds: 0, preferredTimescale: 600)
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let cgImage = try imageGenerator.copyCGImage(at: time, actualTime: nil)
                let originalSize = NSSize(width: cgImage.width, height: cgImage.height)
                
                // Constrain to max size
                let maxSize = NSSize(width: 800, height: 600)
                let widthRatio = maxSize.width / originalSize.width
                let heightRatio = maxSize.height / originalSize.height
                let ratio = min(widthRatio, heightRatio, 1.0)
                
                let scaledSize = NSSize(width: floor(originalSize.width * ratio), height: floor(originalSize.height * ratio))
                
                let nsImage = NSImage(cgImage: cgImage, size: scaledSize)
                
                DispatchQueue.main.async {
                    self.videoPreview.image = nsImage
                }
            } catch {
                DispatchQueue.main.async {
                    self.videoPreview.image = NSImage(systemSymbolName: "video", accessibilityDescription: "Video")
                }
            }
        }
    }
    
    private func showTextPreview(for item: FileItem) {
        textPreview.isHidden = false
        
        // Set textView frame based on scroll view bounds
        DispatchQueue.main.async {
            let containerBounds = self.textPreview.bounds
            self.textView.frame = NSRect(x: 0, y: 0, width: containerBounds.width, height: max(containerBounds.height, 1000))
        }
        
        do {
            let maxSize: Int = 100 * 1024
            let data = try Data(contentsOf: item.url, options: [.mappedIfSafe])
            let limitedData = data.prefix(maxSize)
            
            if let text = String(data: limitedData, encoding: .utf8) {
                textView.string = text
                textView.textColor = NSColor.labelColor
                textView.backgroundColor = NSColor.textBackgroundColor
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.textView.scrollToBeginningOfDocument(nil)
                }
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
        iconPreview.isHidden = false

        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        iconPreview.image = IconRenderer.bitmap(icon, pixels: 256) // 2x for retina
    }

    private func showEmptyTextIcon() {
        iconPreview.isHidden = false
        let config = NSImage.SymbolConfiguration(pointSize: 128, weight: .regular)
        let docImage = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconPreview.image = docImage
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
        
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "ico"]
        if imageExtensions.contains(pathExtension) {
            return .image
        }
        
        let videoExtensions = ["mp4", "mov", "avi", "mkv", "wmv", "flv", "webm", "m4v", "mpg", "mpeg", "3gp"]
        if videoExtensions.contains(pathExtension) {
            return .video
        }
        
        let textExtensions = ["txt", "md", "markdown", "json", "xml", "html", "css", "js", "ts", "swift", "py", "rb", "java", "c", "cpp", "h", "hpp", "m", "mm", "sh", "bash", "zsh", "yml", "yaml", "toml", "ini", "cfg", "conf", "log", "csv"]
        if textExtensions.contains(pathExtension) {
            return .text
        }
        
        if let uti = UTType(filenameExtension: pathExtension) {
            if uti.conforms(to: .text) {
                return .text
            }
        }
        
        return .other
    }
    
    private func getKindString(for item: FileItem) -> String {
        if item.isDirectory {
            return "Folder"
        }
        
        if let uti = UTType(filenameExtension: item.url.pathExtension) {
            return uti.localizedDescription ?? "Document"
        }
        
        return "Document"
    }
    
    // MARK: - Notifications
    
    @objc private func directoryItemsDidChange() {
        reloadData()
    }
}

// MARK: - NSCollectionViewDataSource

extension GalleryViewController: NSCollectionViewDataSource {
    
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }
    
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        guard let item = collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("GalleryThumbnailItem"), for: indexPath) as? GalleryThumbnailItem else {
            return NSCollectionViewItem()
        }
        
        if indexPath.item < items.count {
            let fileItem = items[indexPath.item]
            item.configure(with: fileItem, thumbnailProvider: self, isSelected: indexPath.item == currentIndex)
        }
        
        return item
    }
}

// MARK: - NSCollectionViewDelegate

extension GalleryViewController: NSCollectionViewDelegate {
    
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let indexPath = indexPaths.first else { return }
        
        currentIndex = indexPath.item
        
        if currentIndex >= 0 && currentIndex < items.count {
            updatePreview(for: items[currentIndex])
        }
    }
    
    private func handleKeyDown(_ event: NSEvent) {
        let keyCode = event.keyCode
        
        switch keyCode {
        case 36: // Return key - start renaming
            startRenamingSelected()
        case 123: // Left arrow
            navigateToPrevious()
        case 124: // Right arrow
            navigateToNext()
        default:
            break
        }
    }
    
    private func navigateToPrevious() {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        thumbnailCollectionView.selectItems(at: [IndexPath(item: currentIndex, section: 0)], scrollPosition: .centeredHorizontally)
        updatePreview(for: items[currentIndex])
    }
    
    private func navigateToNext() {
        guard currentIndex < items.count - 1 else { return }
        currentIndex += 1
        thumbnailCollectionView.selectItems(at: [IndexPath(item: currentIndex, section: 0)], scrollPosition: .centeredHorizontally)
        updatePreview(for: items[currentIndex])
    }
}

// MARK: - Thumbnail Provider

extension GalleryViewController {
    
    func generateThumbnail(for item: FileItem, size: CGFloat, completion: @escaping (NSImage?) -> Void) {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: NSSize(width: size, height: size),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        
        thumbnailRequests[item.url] = request
        
        QLThumbnailGenerator.shared.generateRepresentations(for: request) { [weak self] thumbnail, type, error in
            DispatchQueue.main.async {
                self?.thumbnailRequests.removeValue(forKey: item.url)
                
                if let thumbnail = thumbnail {
                    completion(thumbnail.nsImage)
                } else {
                    completion(nil)
                }
            }
        }
    }
}

// MARK: - Gallery Thumbnail Item

class GalleryThumbnailItem: NSCollectionViewItem {

    private lazy var thumbnailView: NSImageView = {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 6
        imageView.layer?.borderWidth = 1
        imageView.layer?.borderColor = NSColor.separatorColor.cgColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()

    // Tag indicator (color dot)
    private(set) lazy var tagIndicator: NSView = {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 5
        view.layer?.borderWidth = 1.5
        view.layer?.borderColor = NSColor.white.cgColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isHidden = true
        return view
    }()

    private var selectionView: NSView?
    private(set) var currentURL: URL?
    private weak var directoryState: DirectoryState?
    
    override func loadView() {
        let containerView = NSView()
        containerView.wantsLayer = true

        containerView.addSubview(thumbnailView)
        containerView.addSubview(tagIndicator)

        NSLayoutConstraint.activate([
            thumbnailView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 4),
            thumbnailView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 4),
            thumbnailView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -4),
            thumbnailView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -4),

            // Tag indicator at bottom-left corner
            tagIndicator.leadingAnchor.constraint(equalTo: thumbnailView.leadingAnchor, constant: -2),
            tagIndicator.bottomAnchor.constraint(equalTo: thumbnailView.bottomAnchor, constant: -2),
            tagIndicator.widthAnchor.constraint(equalToConstant: 10),
            tagIndicator.heightAnchor.constraint(equalToConstant: 10)
        ])
        
        view = containerView
    }
    
    override var isSelected: Bool {
        didSet {
            updateSelectionAppearance()
        }
    }
    
    private func updateSelectionAppearance() {
        selectionView?.removeFromSuperview()
        selectionView = nil
        
        if isSelected {
            let selection = NSView()
            selection.wantsLayer = true
            selection.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor
            selection.layer?.cornerRadius = 8
            selection.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(selection, positioned: .below, relativeTo: nil)
            
            NSLayoutConstraint.activate([
                selection.topAnchor.constraint(equalTo: view.topAnchor),
                selection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                selection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                selection.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            
            selectionView = selection
            
            // Highlight border
            thumbnailView.layer?.borderColor = NSColor.controlAccentColor.cgColor
            thumbnailView.layer?.borderWidth = 2
        } else {
            thumbnailView.layer?.borderColor = NSColor.separatorColor.cgColor
            thumbnailView.layer?.borderWidth = 1
        }
    }
    
    func configure(with item: FileItem, thumbnailProvider: GalleryViewController, isSelected: Bool) {
        currentURL = item.url
        self.isSelected = isSelected
        directoryState = thumbnailProvider.directoryState

        // Update tag indicator asynchronously
        let itemURL = item.url
        Task.detached(priority: .userInitiated) {
            let tagName = TagManager.shared.getTag(for: itemURL)
            await MainActor.run {
                // Only update if URL hasn't changed
                if self.currentURL == itemURL {
                    if let tagName = tagName,
                       let color = TagManager.labelColors.first(where: { $0.name == tagName })?.color {
                        self.tagIndicator.isHidden = false
                        self.tagIndicator.layer?.backgroundColor = color.cgColor
                    } else {
                        self.tagIndicator.isHidden = true
                    }
                }
            }
        }

        // Start with placeholder (rendered as bitmap for composite icons)
        let placeholderIcon = NSWorkspace.shared.icon(forFile: item.url.path)
        thumbnailView.image = IconRenderer.bitmap(placeholderIcon, pixels: 128) // 2x for retina

        // Generate thumbnail for thumbnailable items
        let thumbnailableExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "heic", "pdf", "mp4", "mov", "avi", "mkv"]
        if thumbnailableExtensions.contains(item.fileExtension.lowercased()) {
            thumbnailProvider.generateThumbnail(for: item, size: 64) { [weak self] image in
                if let image = image {
                    self?.thumbnailView.image = image
                }
            }
        }
    }
    
    func startEditing() {
        guard let url = currentURL else {
            directoryState?.resumeWatcher()
            return
        }

        // Use a rename dialog since thumbnails are too small for inline editing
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
                directoryState?.resumeWatcher()
                return
            }

            let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
            guard !FileManager.default.fileExists(atPath: newURL.path) else {
                directoryState?.resumeWatcher()
                return
            }

            do {
                try FileManager.default.moveItem(at: url, to: newURL)
                directoryState?.resumeWatcher()
                directoryState?.reload()
            } catch {
                NSSound.beep()
                directoryState?.resumeWatcher()
            }
        } else {
            // Cancel button
            directoryState?.resumeWatcher()
        }
    }
}