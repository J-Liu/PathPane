// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import UniformTypeIdentifiers

// MARK: - Context Menu Builder

enum ContextMenuBuilder {
    
    // MARK: - Item Context Menu
    
    static func buildItemContextMenu(
        selectedItems: [FileItem],
        directoryState: DirectoryState,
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
        trashAction: @escaping ([FileItem]) -> Void,
        revealAction: @escaping (URL) -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        
        let hasSelection = !selectedItems.isEmpty
        let hasSingleSelection = selectedItems.count == 1
        let selectedItem = selectedItems.first
        let hasFolder = selectedItems.contains { $0.isDirectory }
        let hasZip = selectedItems.contains { $0.fileExtension.lowercased() == "zip" }
        
        // Open
        let openItem = NSMenuItem(title: "Open", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        openItem.isEnabled = hasSelection
        openItem.target = nil
        openItem.representedObject = { openAction(selectedItems) }
        menu.addItem(openItem)
        
        // Open With
        if hasSingleSelection && !hasFolder, let item = selectedItem {
            let openWithItem = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
            openWithItem.submenu = buildOpenWithMenu(for: item, openWithAction: openWithAction)
            menu.addItem(openWithItem)
        }
        
        // Open in New Tab
        let openInNewTabItem = NSMenuItem(title: "Open in New Tab", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        openInNewTabItem.isEnabled = hasSingleSelection && hasFolder
        openInNewTabItem.target = nil
        if let item = selectedItem, item.isDirectory {
            openInNewTabItem.representedObject = { openInNewTabAction(item.url) }
        }
        menu.addItem(openInNewTabItem)
        
        // Quick Look
        let quickLookItem = NSMenuItem(title: "Quick Look", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        quickLookItem.isEnabled = hasSelection
        quickLookItem.keyEquivalent = " "
        quickLookItem.target = nil
        quickLookItem.representedObject = { quickLookAction(selectedItems.map { $0.url }) }
        menu.addItem(quickLookItem)
        
        // Open Enclosing Folder
        if hasSingleSelection, let item = selectedItem {
            let openEnclosingItem = NSMenuItem(title: "Open Enclosing Folder", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
            openEnclosingItem.target = nil
            openEnclosingItem.representedObject = {
                let parentURL = item.url.deletingLastPathComponent()
                Task { @MainActor in
                    directoryState.load(url: parentURL)
                }
            }
            menu.addItem(openEnclosingItem)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // Get Info
        let getInfoItem = NSMenuItem(title: "Get Info", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        getInfoItem.isEnabled = hasSelection
        getInfoItem.keyEquivalent = "i"
        getInfoItem.keyEquivalentModifierMask = .command
        getInfoItem.target = nil
        if let item = selectedItem {
            getInfoItem.representedObject = { getInfoAction(item) }
        }
        menu.addItem(getInfoItem)
        
        // Rename
        let renameItem = NSMenuItem(title: "Rename…", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        renameItem.isEnabled = hasSelection
        renameItem.keyEquivalent = "\r"
        renameItem.target = nil
        renameItem.representedObject = renameAction
        menu.addItem(renameItem)
        
        // Compress
        let compressItem = NSMenuItem(title: "Compress", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        compressItem.isEnabled = hasSelection
        compressItem.target = nil
        compressItem.representedObject = { compressAction(selectedItems) }
        menu.addItem(compressItem)
        
        // Extract ZIP
        let extractItem = NSMenuItem(title: "Extract ZIP", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        extractItem.isEnabled = hasZip
        extractItem.target = nil
        if let zipItem = selectedItems.first(where: { $0.fileExtension.lowercased() == "zip" }) {
            extractItem.representedObject = { extractAction(zipItem) }
        }
        menu.addItem(extractItem)
        
        // Duplicate
        let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        duplicateItem.isEnabled = hasSelection
        duplicateItem.keyEquivalent = "d"
        duplicateItem.keyEquivalentModifierMask = .command
        duplicateItem.target = nil
        duplicateItem.representedObject = { duplicateAction(selectedItems) }
        menu.addItem(duplicateItem)
        
        // Copy
        let copyItem = NSMenuItem(title: "Copy", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        copyItem.isEnabled = hasSelection
        copyItem.keyEquivalent = "c"
        copyItem.keyEquivalentModifierMask = .command
        copyItem.target = nil
        copyItem.representedObject = { copyAction(selectedItems) }
        menu.addItem(copyItem)
        
        // Copy Path
        let copyPathItem = NSMenuItem(title: "Copy Path", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        copyPathItem.isEnabled = hasSelection
        copyPathItem.target = nil
        if let item = selectedItem {
            copyPathItem.representedObject = { copyPathAction(item) }
        }
        menu.addItem(copyPathItem)
        
        // Tags
        let tagsItem = NSMenuItem(title: "Tags", action: nil, keyEquivalent: "")
        tagsItem.submenu = buildTagsMenu(tagAction: tagAction)
        tagsItem.isEnabled = hasSelection
        menu.addItem(tagsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Show in Finder
        let revealItem = NSMenuItem(title: "Show in Finder", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        revealItem.isEnabled = hasSelection
        revealItem.target = nil
        if let item = selectedItem {
            revealItem.representedObject = { revealAction(item.url) }
        }
        menu.addItem(revealItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Move to Trash
        let trashItem = NSMenuItem(title: "Move to Trash", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        trashItem.isEnabled = hasSelection
        trashItem.target = nil
        trashItem.representedObject = { trashAction(selectedItems) }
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
        menu.autoenablesItems = false
        
        // New Folder
        let newFolderItem = NSMenuItem(title: "New Folder", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        newFolderItem.target = nil
        newFolderItem.representedObject = newFolderAction
        menu.addItem(newFolderItem)
        
        // New Text File
        let newTextFileItem = NSMenuItem(title: "New Text File", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        newTextFileItem.target = nil
        newTextFileItem.representedObject = newTextFileAction
        menu.addItem(newTextFileItem)
        
        // Paste Items
        let pasteItem = NSMenuItem(title: "Paste Items", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        pasteItem.isEnabled = canPaste
        pasteItem.target = nil
        pasteItem.representedObject = pasteAction
        menu.addItem(pasteItem)
        
        // Move Items Here
        let moveHereItem = NSMenuItem(title: "Move Items Here", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        moveHereItem.isEnabled = canMoveHere
        moveHereItem.target = nil
        moveHereItem.representedObject = moveHereAction
        menu.addItem(moveHereItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Open in New Tab
        let openInNewTabItem = NSMenuItem(title: "Open in New Tab", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        openInNewTabItem.target = nil
        openInNewTabItem.representedObject = openInNewTabAction
        menu.addItem(openInNewTabItem)
        
        // Add Folder to Sidebar
        let addToSidebarItem = NSMenuItem(title: "Add Folder to Sidebar", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        addToSidebarItem.target = nil
        addToSidebarItem.representedObject = addToSidebarAction
        menu.addItem(addToSidebarItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // View submenu
        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        viewItem.submenu = buildViewMenu(currentViewMode: currentViewMode, viewModeAction: viewModeAction)
        menu.addItem(viewItem)
        
        // Show Hidden Files
        let hiddenItem = NSMenuItem(title: "Show Hidden Files", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        hiddenItem.target = nil
        hiddenItem.representedObject = toggleHiddenAction
        if showHidden {
            hiddenItem.state = .on
        }
        menu.addItem(hiddenItem)
        
        // Refresh
        let refreshItem = NSMenuItem(title: "Refresh", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        refreshItem.target = nil
        refreshItem.representedObject = refreshAction
        menu.addItem(refreshItem)
        
        return menu
    }
    
    // MARK: - Helper Menus
    
    private static func buildOpenWithMenu(for item: FileItem, openWithAction: @escaping (FileItem, URL) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Get all applications that can open this file
        let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: item.url)

        if appURLs.isEmpty {
            let menuItem = NSMenuItem(title: "No Applications Available", action: nil, keyEquivalent: "")
            menuItem.isEnabled = false
            menu.addItem(menuItem)
        } else {
            // Get the default application for this file type
            let defaultAppURL = NSWorkspace.shared.urlForApplication(toOpen: item.url)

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

                let menuItem = NSMenuItem(title: appName, action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
                menuItem.target = nil
                menuItem.representedObject = { openWithAction(item, appURL) }

                // Get application icon
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 16, height: 16)
                menuItem.image = icon

                // Mark default application
                if let defaultURL = defaultAppURL, appURL == defaultURL {
                    menuItem.state = .on
                }

                menu.addItem(menuItem)
            }
        }

        // Add "Other..." option
        menu.addItem(NSMenuItem.separator())
        let otherItem = NSMenuItem(title: "Other...", action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
        otherItem.target = nil
        let itemURL = item.url
        let itemName = item.name
        otherItem.representedObject = {
            // Show open panel to select an application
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
    
    private static func buildTagsMenu(tagAction: @escaping (String) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        
        for (name, _) in SidebarTags.values {
            let menuItem = NSMenuItem(title: name, action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
            menuItem.target = nil
            menuItem.representedObject = { tagAction(name) }
            menu.addItem(menuItem)
        }
        
        return menu
    }
    
    private static func buildViewMenu(currentViewMode: ViewMode, viewModeAction: @escaping (ViewMode) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        
        for mode in ViewMode.allCases {
            let menuItem = NSMenuItem(title: mode.displayName, action: #selector(NSApplication.sendAction(_:to:from:)), keyEquivalent: "")
            menuItem.target = nil
            menuItem.representedObject = { viewModeAction(mode) }
            if mode == currentViewMode {
                menuItem.state = .on
            }
            menu.addItem(menuItem)
        }
        
        return menu
    }
}