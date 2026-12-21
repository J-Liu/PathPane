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
        cutAction: @escaping ([FileItem]) -> Void,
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
        let openItem = NSMenuItem(title: L("menu.open"), action: #selector(handler.performAction(_:)), keyEquivalent: "o")
        openItem.target = handler
        openItem.representedObject = { openAction(selectedItems) }
        openItem.isEnabled = hasSelection
        menu.addItem(openItem)
        
        // Open With
        if hasSingleSelection && !hasFolder, let item = selectedItem {
            let openWithItem = NSMenuItem(title: L("menu.openWith"), action: nil, keyEquivalent: "")
            openWithItem.submenu = buildOpenWithMenu(for: item, openWithAction: openWithAction)
            menu.addItem(openWithItem)
        }
        
        // Open in New Tab - only enabled for directories
        let openInNewTabItem = NSMenuItem(title: L("menu.openInNewTab"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        openInNewTabItem.target = handler
        openInNewTabItem.isEnabled = false  // 默认禁用
        // Only set action and enable if it's a single directory
        if hasSingleSelection, let item = selectedItem, item.isDirectory {
            openInNewTabItem.representedObject = { openInNewTabAction(item.url) }
            openInNewTabItem.isEnabled = true
        }
        menu.addItem(openInNewTabItem)
        
        // Quick Look - Space key without modifiers
        let quickLookItem = NSMenuItem(title: L("menu.quickLook"), action: #selector(handler.performAction(_:)), keyEquivalent: " ")
        quickLookItem.keyEquivalentModifierMask = []
        quickLookItem.target = handler
        quickLookItem.representedObject = { quickLookAction(selectedItems.map { $0.url }) }
        quickLookItem.isEnabled = hasSelection
        menu.addItem(quickLookItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Get Info
        let getInfoItem = NSMenuItem(title: L("menu.getInfo"), action: #selector(handler.performAction(_:)), keyEquivalent: "i")
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = handler
        if let item = selectedItem {
            getInfoItem.representedObject = { getInfoAction(item) }
        }
        getInfoItem.isEnabled = hasSelection
        menu.addItem(getInfoItem)
        
        // Rename - Enter key without modifiers
        let renameItem = NSMenuItem(title: L("menu.rename"), action: #selector(handler.performAction(_:)), keyEquivalent: "\r")
        renameItem.keyEquivalentModifierMask = []  // No modifier key, just Enter
        renameItem.target = handler
        renameItem.representedObject = renameAction
        renameItem.isEnabled = hasSelection
        menu.addItem(renameItem)
        
        // Compress
        let compressItem = NSMenuItem(title: L("menu.compress"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        compressItem.target = handler
        compressItem.representedObject = { compressAction(selectedItems) }
        compressItem.isEnabled = hasSelection
        menu.addItem(compressItem)
        
        // Extract ZIP
        let extractItem = NSMenuItem(title: L("menu.extractZip"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        extractItem.target = handler
        if let zipItem = selectedItems.first(where: { $0.fileExtension.lowercased() == "zip" }) {
            extractItem.representedObject = { extractAction(zipItem) }
        }
        extractItem.isEnabled = hasZip
        menu.addItem(extractItem)
        
        // Duplicate
        let duplicateItem = NSMenuItem(title: L("menu.duplicate"), action: #selector(handler.performAction(_:)), keyEquivalent: "d")
        duplicateItem.keyEquivalentModifierMask = .command
        duplicateItem.target = handler
        duplicateItem.representedObject = { duplicateAction(selectedItems) }
        duplicateItem.isEnabled = hasSelection
        menu.addItem(duplicateItem)
        
        // Copy
        let copyItem = NSMenuItem(title: L("menu.copy"), action: #selector(handler.performAction(_:)), keyEquivalent: "c")
        copyItem.keyEquivalentModifierMask = .command
        copyItem.target = handler
        copyItem.representedObject = { copyAction(selectedItems) }
        copyItem.isEnabled = hasSelection
        menu.addItem(copyItem)

        // Cut
        let cutItem = NSMenuItem(title: L("menu.cut"), action: #selector(handler.performAction(_:)), keyEquivalent: "x")
        cutItem.keyEquivalentModifierMask = .command
        cutItem.target = handler
        cutItem.representedObject = { cutAction(selectedItems) }
        cutItem.isEnabled = hasSelection
        menu.addItem(cutItem)

        // Copy Path
        let copyPathItem = NSMenuItem(title: L("menu.copyPath"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        copyPathItem.target = handler
        if let item = selectedItem {
            copyPathItem.representedObject = { copyPathAction(item) }
        }
        copyPathItem.isEnabled = hasSelection
        menu.addItem(copyPathItem)
        
        // Tags
        let tagsItem = NSMenuItem(title: L("menu.tags"), action: nil, keyEquivalent: "")
        tagsItem.submenu = buildTagsMenu(tagAction: tagAction, clearTagsAction: clearTagsAction)
        tagsItem.isEnabled = hasSelection
        menu.addItem(tagsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Move to Trash
        let trashItem = NSMenuItem(title: L("menu.moveToTrash"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        trashItem.target = handler
        trashItem.representedObject = { trashAction(selectedItems) }
        trashItem.isEnabled = hasSelection
        menu.addItem(trashItem)
        
        return menu
    }

    // MARK: - Trash Item Context Menu

    static func buildTrashItemContextMenu(
        selectedItems: [FileItem],
        putBackAction: @escaping ([FileItem]) -> Void,
        deleteImmediatelyAction: @escaping ([FileItem]) -> Void,
        emptyTrashAction: @escaping () -> Void,
        getInfoAction: @escaping (FileItem) -> Void,
        renameAction: @escaping () -> Void,
        quickLookAction: @escaping ([URL]) -> Void,
        tagAction: @escaping (String) -> Void,
        clearTagsAction: @escaping () -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared

        let hasSelection = !selectedItems.isEmpty
        let selectedItem = selectedItems.first

        // Put Back
        let putBackItem = NSMenuItem(title: L("menu.putBack"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        putBackItem.target = handler
        putBackItem.representedObject = { putBackAction(selectedItems) }
        putBackItem.isEnabled = hasSelection
        menu.addItem(putBackItem)

        // Delete Immediately
        let deleteItem = NSMenuItem(title: L("menu.deleteImmediately"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        deleteItem.target = handler
        deleteItem.representedObject = { deleteImmediatelyAction(selectedItems) }
        deleteItem.isEnabled = hasSelection
        menu.addItem(deleteItem)

        // Empty Trash
        let emptyTrashItem = NSMenuItem(title: L("menu.emptyTrash"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        emptyTrashItem.target = handler
        emptyTrashItem.representedObject = emptyTrashAction
        menu.addItem(emptyTrashItem)

        menu.addItem(NSMenuItem.separator())

        // Get Info
        let getInfoItem = NSMenuItem(title: L("menu.getInfo"), action: #selector(handler.performAction(_:)), keyEquivalent: "i")
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = handler
        if let item = selectedItem {
            getInfoItem.representedObject = { getInfoAction(item) }
        }
        getInfoItem.isEnabled = hasSelection
        menu.addItem(getInfoItem)

        // Rename
        let renameItem = NSMenuItem(title: L("menu.rename"), action: #selector(handler.performAction(_:)), keyEquivalent: "\r")
        renameItem.keyEquivalentModifierMask = []
        renameItem.target = handler
        renameItem.representedObject = renameAction
        renameItem.isEnabled = hasSelection
        menu.addItem(renameItem)

        // Quick Look - Space key without modifiers
        let quickLookItem = NSMenuItem(title: L("menu.quickLook"), action: #selector(handler.performAction(_:)), keyEquivalent: " ")
        quickLookItem.keyEquivalentModifierMask = []
        quickLookItem.target = handler
        quickLookItem.representedObject = { quickLookAction(selectedItems.map { $0.url }) }
        quickLookItem.isEnabled = hasSelection
        menu.addItem(quickLookItem)

        // Tags
        let tagsItem = NSMenuItem(title: L("menu.tags"), action: nil, keyEquivalent: "")
        tagsItem.submenu = buildTagsMenu(tagAction: tagAction, clearTagsAction: clearTagsAction)
        tagsItem.isEnabled = hasSelection
        menu.addItem(tagsItem)

        return menu
    }

    // MARK: - Trash Background Context Menu

    static func buildTrashBackgroundContextMenu(
        emptyTrashAction: @escaping () -> Void,
        getInfoAction: @escaping () -> Void,
        viewModeAction: @escaping (ViewMode) -> Void,
        sortByAction: @escaping (SortBy) -> Void,
        currentViewMode: ViewMode,
        currentSortBy: SortBy
    ) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared

        // Empty Trash
        let emptyTrashItem = NSMenuItem(title: L("menu.emptyTrash"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        emptyTrashItem.target = handler
        emptyTrashItem.representedObject = emptyTrashAction
        menu.addItem(emptyTrashItem)

        // Get Info
        let getInfoItem = NSMenuItem(title: L("menu.getInfo"), action: #selector(handler.performAction(_:)), keyEquivalent: "i")
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = handler
        getInfoItem.representedObject = getInfoAction
        menu.addItem(getInfoItem)

        menu.addItem(NSMenuItem.separator())

        // View submenu
        let viewItem = NSMenuItem(title: L("menu.view"), action: nil, keyEquivalent: "")
        viewItem.submenu = buildViewMenu(currentViewMode: currentViewMode, viewModeAction: viewModeAction)
        menu.addItem(viewItem)

        // Sort By submenu
        let sortByItem = NSMenuItem(title: L("menu.sortBy"), action: nil, keyEquivalent: "")
        sortByItem.submenu = buildSortByMenu(currentSortBy: currentSortBy, sortByAction: sortByAction)
        menu.addItem(sortByItem)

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
        let newFolderItem = NSMenuItem(title: L("menu.newFolder"), action: #selector(handler.performAction(_:)), keyEquivalent: "n")
        newFolderItem.keyEquivalentModifierMask = [.shift, .command]
        newFolderItem.target = handler
        newFolderItem.representedObject = newFolderAction
        menu.addItem(newFolderItem)

        // New Text File
        let newTextFileItem = NSMenuItem(title: L("menu.newTextFile"), action: #selector(handler.performAction(_:)), keyEquivalent: "t")
        newTextFileItem.keyEquivalentModifierMask = [.shift, .command]
        newTextFileItem.target = handler
        newTextFileItem.representedObject = newTextFileAction
        menu.addItem(newTextFileItem)
        
        // Paste Items
        let pasteItem = NSMenuItem(title: L("menu.pasteItems"), action: #selector(handler.performAction(_:)), keyEquivalent: "v")
        pasteItem.keyEquivalentModifierMask = .command
        pasteItem.target = handler
        pasteItem.representedObject = pasteAction
        pasteItem.isEnabled = canPaste
        menu.addItem(pasteItem)
        
        // Move Items Here
        let moveHereItem = NSMenuItem(title: L("menu.moveItemsHere"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        moveHereItem.target = handler
        moveHereItem.representedObject = moveHereAction
        moveHereItem.isEnabled = canMoveHere
        menu.addItem(moveHereItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Open in New Tab
        let openInNewTabItem = NSMenuItem(title: L("menu.openInNewTab"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        openInNewTabItem.target = handler
        openInNewTabItem.representedObject = openInNewTabAction
        menu.addItem(openInNewTabItem)
        
        // Add Folder to Sidebar
        let addToSidebarItem = NSMenuItem(title: L("menu.addFolderToSidebar"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        addToSidebarItem.target = handler
        addToSidebarItem.representedObject = addToSidebarAction
        menu.addItem(addToSidebarItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // View submenu
        let viewItem = NSMenuItem(title: L("menu.view"), action: nil, keyEquivalent: "")
        viewItem.submenu = buildViewMenu(currentViewMode: currentViewMode, viewModeAction: viewModeAction)
        menu.addItem(viewItem)
        
        // Show Hidden Files
        let hiddenItem = NSMenuItem(title: L("menu.showHiddenFiles"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
        hiddenItem.target = handler
        hiddenItem.representedObject = toggleHiddenAction
        if showHidden {
            hiddenItem.state = .on
        }
        menu.addItem(hiddenItem)
        
        // Refresh
        let refreshItem = NSMenuItem(title: L("menu.refresh"), action: #selector(handler.performAction(_:)), keyEquivalent: "r")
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
            let menuItem = NSMenuItem(title: L("menu.noApplications"), action: nil, keyEquivalent: "")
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
        let otherItem = NSMenuItem(title: L("menu.other"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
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
                panel.message = String(format: L("menu.selectAppToOpen"), itemName)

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
        let clearItem = NSMenuItem(title: L("menu.clear"), action: #selector(handler.performAction(_:)), keyEquivalent: "")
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

    private static func buildSortByMenu(currentSortBy: SortBy, sortByAction: @escaping (SortBy) -> Void) -> NSMenu {
        let menu = NSMenu()
        let handler = ContextMenuHandler.shared

        for sortOption in SortBy.allCases {
            let menuItem = NSMenuItem(title: sortOption.displayName, action: #selector(handler.performAction(_:)), keyEquivalent: "")
            menuItem.target = handler
            menuItem.representedObject = { sortByAction(sortOption) }
            if sortOption == currentSortBy {
                menuItem.state = .on
            }
            menu.addItem(menuItem)
        }

        return menu
    }
}