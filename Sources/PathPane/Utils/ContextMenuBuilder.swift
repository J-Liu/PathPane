// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Context Menu Handler

final class ContextMenuHandler: @unchecked Sendable {
    static let shared = ContextMenuHandler()
    
    @objc func performAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? () -> Void else { return }
        action()
    }
}

// MARK: - Context Menu Builder

enum ContextMenuBuilder {
    
    // MARK: - Item Context Menu
    
    static func buildItemContextMenu(
        selectedItems: [FileItem],
        openAction: @escaping ([FileItem]) -> Void,
        openWithAction: @escaping (FileItem, URL) -> Void,
        openInNewTabAction: @escaping (URL) -> Void,
        quickLookAction: @escaping ([URL]) -> Void,
        getInfoAction: @escaping (FileItem) -> Void,
        renameAction: @escaping () -> Void,
        compressAction: @escaping ([FileItem]) -> Void,
        extractAction: @escaping (FileItem) -> Void,
        duplicateAction: @escaping ([FileItem]) -> Void,
        copyAction: @escaping ([FileItem]) -> Void,
        copyPathAction: @escaping (FileItem) -> Void,
        tagAction: @escaping (String) -> Void,
        clearTagsAction: @escaping () -> Void,
        trashAction: @escaping ([FileItem]) -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false  // 禁用自动启用，让我们手动控制
        let handler = ContextMenuHandler.shared
        
        let hasSelection = !selectedItems.isEmpty
        let hasSingleSelection = selectedItems.count == 1
        let selectedItem = selectedItems.first
        let hasFolder = selectedItems.contains { $0.isDirectory }
        let hasZip = selectedItems.contains { $0.fileExtension.lowercased() == "zip" }
        
        // Open
        let openItem = NSMenuItem(title: "Open", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        openItem.target = handler
        openItem.representedObject = { openAction(selectedItems) }
        openItem.isEnabled = hasSelection
        menu.addItem(openItem)
        
        // Open With
        if hasSingleSelection && !hasFolder, let item = selectedItem {
            let openWithItem = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
            openWithItem.submenu = buildOpenWithMenu(for: item, openWithAction: openWithAction)
            menu.addItem(openWithItem)
        }
        
        // Open in New Tab - only enabled for directories
        let openInNewTabItem = NSMenuItem(title: "Open in New Tab", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        openInNewTabItem.target = handler
        openInNewTabItem.isEnabled = false  // 默认禁用
        // Only set action and enable if it's a single directory
        if hasSingleSelection, let item = selectedItem, item.isDirectory {
            openInNewTabItem.representedObject = { openInNewTabAction(item.url) }
            openInNewTabItem.isEnabled = true
        }
        menu.addItem(openInNewTabItem)
        
        // Quick Look
        let quickLookItem = NSMenuItem(title: "Quick Look", action: #selector(handler.performAction(_:)), keyEquivalent: " ")
        quickLookItem.target = handler
        quickLookItem.representedObject = { quickLookAction(selectedItems.map { $0.url }) }
        quickLookItem.isEnabled = hasSelection
        menu.addItem(quickLookItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Get Info
        let getInfoItem = NSMenuItem(title: "Get Info", action: #selector(handler.performAction(_:)), keyEquivalent: "i")
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = handler
        if let item = selectedItem {
            getInfoItem.representedObject = { getInfoAction(item) }
        }
        getInfoItem.isEnabled = hasSelection
        menu.addItem(getInfoItem)
        
        // Rename
        let renameItem = NSMenuItem(title: "Rename…", action: #selector(handler.performAction(_:)), keyEquivalent: "\r")
        renameItem.target = handler
        renameItem.representedObject = renameAction
        renameItem.isEnabled = hasSelection
        menu.addItem(renameItem)
        
        // Compress
        let compressItem = NSMenuItem(title: "Compress", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        compressItem.target = handler
        compressItem.representedObject = { compressAction(selectedItems) }
        compressItem.isEnabled = hasSelection
        menu.addItem(compressItem)
        
        // Extract ZIP
        let extractItem = NSMenuItem(title: "Extract ZIP", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        extractItem.target = handler
        if let zipItem = selectedItems.first(where: { $0.fileExtension.lowercased() == "zip" }) {
            extractItem.representedObject = { extractAction(zipItem) }
        }
        extractItem.isEnabled = hasZip
        menu.addItem(extractItem)
        
        // Duplicate
        let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(handler.performAction(_:)), keyEquivalent: "d")
        duplicateItem.keyEquivalentModifierMask = .command
        duplicateItem.target = handler
        duplicateItem.representedObject = { duplicateAction(selectedItems) }
        duplicateItem.isEnabled = hasSelection
        menu.addItem(duplicateItem)
        
        // Copy
        let copyItem = NSMenuItem(title: "Copy", action: #selector(handler.performAction(_:)), keyEquivalent: "c")
        copyItem.keyEquivalentModifierMask = .command
        copyItem.target = handler
        copyItem.representedObject = { copyAction(selectedItems) }
        copyItem.isEnabled = hasSelection
        menu.addItem(copyItem)
        
        // Copy Path
        let copyPathItem = NSMenuItem(title: "Copy Path", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        copyPathItem.target = handler
        if let item = selectedItem {
            copyPathItem.representedObject = { copyPathAction(item) }
        }
        copyPathItem.isEnabled = hasSelection
        menu.addItem(copyPathItem)
        
        // Tags
        let tagsItem = NSMenuItem(title: "Tags", action: nil, keyEquivalent: "")
        tagsItem.submenu = buildTagsMenu(tagAction: tagAction, clearTagsAction: clearTagsAction)
        tagsItem.isEnabled = hasSelection
        menu.addItem(tagsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Move to Trash
        let trashItem = NSMenuItem(title: "Move to Trash", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        trashItem.target = handler
        trashItem.representedObject = { trashAction(selectedItems) }
        trashItem.isEnabled = hasSelection
        menu.addItem(trashItem)
        
        return menu
    }
    
    // MARK: - Background Context Menu
    
    static func buildBackgroundContextMenu(
        directoryState: DirectoryState,
        newFolderAction: @escaping () -> Void,
        newTextFileAction: @escaping () -> Void,
        pasteAction: @escaping () -> Void,
        moveHereAction: @escaping () -> Void,
        openInNewTabAction: @escaping () -> Void,
        addToSidebarAction: @escaping () -> Void,
        viewModeAction: @escaping (ViewMode) -> Void,
        toggleHiddenAction: @escaping () -> Void,
        refreshAction: @escaping () -> Void,
        currentViewMode: ViewMode,
        showHidden: Bool,
        canPaste: Bool,
        canMoveHere: Bool
    ) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared
        
        // New Folder
        let newFolderItem = NSMenuItem(title: "New Folder", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        newFolderItem.target = handler
        newFolderItem.representedObject = newFolderAction
        menu.addItem(newFolderItem)
        
        // New Text File
        let newTextFileItem = NSMenuItem(title: "New Text File", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        newTextFileItem.target = handler
        newTextFileItem.representedObject = newTextFileAction
        menu.addItem(newTextFileItem)
        
        // Paste Items
        let pasteItem = NSMenuItem(title: "Paste Items", action: #selector(handler.performAction(_:)), keyEquivalent: "v")
        pasteItem.keyEquivalentModifierMask = .command
        pasteItem.target = handler
        pasteItem.representedObject = pasteAction
        pasteItem.isEnabled = canPaste
        menu.addItem(pasteItem)
        
        // Move Items Here
        let moveHereItem = NSMenuItem(title: "Move Items Here", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        moveHereItem.target = handler
        moveHereItem.representedObject = moveHereAction
        moveHereItem.isEnabled = canMoveHere
        menu.addItem(moveHereItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Open in New Tab
        let openInNewTabItem = NSMenuItem(title: "Open in New Tab", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        openInNewTabItem.target = handler
        openInNewTabItem.representedObject = openInNewTabAction
        menu.addItem(openInNewTabItem)
        
        // Add Folder to Sidebar
        let addToSidebarItem = NSMenuItem(title: "Add Folder to Sidebar", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        addToSidebarItem.target = handler
        addToSidebarItem.representedObject = addToSidebarAction
        menu.addItem(addToSidebarItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // View submenu
        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        viewItem.submenu = buildViewMenu(currentViewMode: currentViewMode, viewModeAction: viewModeAction)
        menu.addItem(viewItem)
        
        // Show Hidden Files
        let hiddenItem = NSMenuItem(title: "Show Hidden Files", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        hiddenItem.target = handler
        hiddenItem.representedObject = toggleHiddenAction
        if showHidden {
            hiddenItem.state = .on
        }
        menu.addItem(hiddenItem)
        
        // Refresh
        let refreshItem = NSMenuItem(title: "Refresh", action: #selector(handler.performAction(_:)), keyEquivalent: "r")
        refreshItem.keyEquivalentModifierMask = .command
        refreshItem.target = handler
        refreshItem.representedObject = refreshAction
        menu.addItem(refreshItem)
        
        return menu
    }
    
    // MARK: - Helper Menus
    
    private static func buildOpenWithMenu(for item: FileItem, openWithAction: @escaping (FileItem, URL) -> Void) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared

        // Get all applications that can open this file
        let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: item.url)

        if appURLs.isEmpty {
            let menuItem = NSMenuItem(title: "No Applications Available", action: nil, keyEquivalent: "")
            menuItem.isEnabled = false
            menu.addItem(menuItem)
        } else {
            for appURL in appURLs {
                // Get application name from bundle
                let appName: String
                if let bundle = Bundle(url: appURL) {
                    appName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                        ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                        ?? appURL.deletingPathExtension().lastPathComponent
                } else {
                    appName = appURL.deletingPathExtension().lastPathComponent
                }

                let menuItem = NSMenuItem(title: appName, action: #selector(handler.performAction(_:)), keyEquivalent: "")
                menuItem.target = handler
                menuItem.representedObject = { openWithAction(item, appURL) }

                // Get application icon
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 16, height: 16)
                menuItem.image = icon

                menu.addItem(menuItem)
            }
        }

        // Add "Other..." option
        menu.addItem(NSMenuItem.separator())
        let otherItem = NSMenuItem(title: "Other...", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        otherItem.target = handler
        let itemURL = item.url
        let itemName = item.name
        otherItem.representedObject = {
            Task { @MainActor in
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = false
                panel.canChooseDirectories = false
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                panel.allowedContentTypes = [.application]
                panel.message = "Select an application to open \"\(itemName)\""

                if panel.runModal() == .OK, let selectedURL = panel.url {
                    NSWorkspace.shared.open([itemURL], withApplicationAt: selectedURL, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
        menu.addItem(otherItem)

        return menu
    }
    
    private static func buildTagsMenu(tagAction: @escaping (String) -> Void, clearTagsAction: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared
        
        for (name, _) in SidebarTags.values {
            let menuItem = NSMenuItem(title: name, action: #selector(handler.performAction(_:)), keyEquivalent: "")
            menuItem.target = handler
            menuItem.representedObject = { tagAction(name) }
            menu.addItem(menuItem)
        }
        
        // Add Clear option
        menu.addItem(NSMenuItem.separator())
        let clearItem = NSMenuItem(title: "Clear", action: #selector(handler.performAction(_:)), keyEquivalent: "")
        clearItem.target = handler
        clearItem.representedObject = clearTagsAction
        menu.addItem(clearItem)
        
        return menu
    }
    
    private static func buildViewMenu(currentViewMode: ViewMode, viewModeAction: @escaping (ViewMode) -> Void) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared
        
        for mode in ViewMode.allCases {
            let menuItem = NSMenuItem(title: mode.displayName, action: #selector(handler.performAction(_:)), keyEquivalent: "")
            menuItem.target = handler
            menuItem.representedObject = { viewModeAction(mode) }
            menu.addItem(menuItem)
        }
        
        return menu
    }
}