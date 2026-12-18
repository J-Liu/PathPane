// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Menu Builder

struct MenuBuilder {
    
    // MARK: - Build Main Menu
    
    static func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()
        
        // App menu
        mainMenu.addItem(buildAppMenu())
        
        // File menu
        mainMenu.addItem(buildFileMenu())
        
        // Edit menu
        mainMenu.addItem(buildEditMenu())
        
        // View menu
        mainMenu.addItem(buildViewMenu())
        
        // Go menu
        mainMenu.addItem(buildGoMenu())
        
        // Window menu
        mainMenu.addItem(buildWindowMenu())
        
        // Help menu
        mainMenu.addItem(buildHelpMenu())
        
        return mainMenu
    }
    
    // MARK: - App Menu
    
    private static func buildAppMenu() -> NSMenuItem {
        let appMenu = NSMenu()
        
        appMenu.addItem(
            NSMenuItem(
                title: "About PathPane",
                action: #selector(AppDelegate.showAbout),
                keyEquivalent: ""
            )
        )
        
        appMenu.addItem(NSMenuItem.separator())
        
        appMenu.addItem(
            NSMenuItem(
                title: "Check for Updates...",
                action: #selector(UpdateManager.checkForUpdates),
                keyEquivalent: ""
            )
        )
        
        appMenu.addItem(
            NSMenuItem(
                title: "Settings...",
                action: #selector(AppDelegate.showSettings),
                keyEquivalent: ","
            )
        )
        
        appMenu.addItem(NSMenuItem.separator())
        
        appMenu.addItem(
            NSMenuItem(
                title: "Hide PathPane",
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        
        let hideOthersItem = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.option, .command]
        appMenu.addItem(hideOthersItem)
        
        appMenu.addItem(
            NSMenuItem(
                title: "Show All",
                action: #selector(NSApplication.unhideAllApplications(_:)),
                keyEquivalent: ""
            )
        )
        
        appMenu.addItem(NSMenuItem.separator())
        
        appMenu.addItem(
            NSMenuItem(
                title: "Quit PathPane",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        
        let menuItem = NSMenuItem(title: "PathPane", action: nil, keyEquivalent: "")
        menuItem.submenu = appMenu
        return menuItem
    }
    
    // MARK: - File Menu
    
    private static func buildFileMenu() -> NSMenuItem {
        let fileMenu = NSMenu(title: "File")
        
        fileMenu.addItem(
            NSMenuItem(
                title: "New Window",
                action: #selector(AppDelegate.createMainWindow),
                keyEquivalent: "n"
            )
        )
        
        fileMenu.addItem(
            NSMenuItem(
                title: "New Tab",
                action: #selector(MainWindowController.createNewTab),
                keyEquivalent: "t"
            )
        )
        
        let newFolderItem = NSMenuItem(
            title: "New Folder",
            action: #selector(MainWindowController.createNewFolder),
            keyEquivalent: "n"
        )
        newFolderItem.keyEquivalentModifierMask = [.shift, .command]
        fileMenu.addItem(newFolderItem)
        
        fileMenu.addItem(NSMenuItem.separator())
        
        fileMenu.addItem(
            NSMenuItem(
                title: "Open...",
                action: #selector(MainWindowController.showOpenPanel),
                keyEquivalent: "o"
            )
        )
        fileMenu.item(withTitle: "Open...")?.keyEquivalentModifierMask = [.command, .option]
        
        fileMenu.addItem(
            NSMenuItem(
                title: "Connect to Server...",
                action: #selector(MainWindowController.showConnectServerDialog),
                keyEquivalent: "k"
            )
        )
        
        fileMenu.addItem(NSMenuItem.separator())
        
        fileMenu.addItem(
            NSMenuItem(
                title: "Close Tab",
                action: #selector(MainWindowController.closeCurrentTab),
                keyEquivalent: "w"
            )
        )
        
        fileMenu.addItem(
            NSMenuItem(
                title: "Close Window",
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )
        fileMenu.item(withTitle: "Close Window")?.keyEquivalentModifierMask = [.shift, .command]
        
        let menuItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        menuItem.submenu = fileMenu
        return menuItem
    }
    
    // MARK: - Edit Menu
    
    private static func buildEditMenu() -> NSMenuItem {
        let editMenu = NSMenu(title: "Edit")
        
        // Undo
        editMenu.addItem(
            NSMenuItem(
                title: "Undo",
                action: Selector(("undo:")),
                keyEquivalent: "z"
            )
        )
        
        // Redo
        let redoItem = NSMenuItem(
            title: "Redo",
            action: Selector(("redo:")),
            keyEquivalent: "z"
        )
        redoItem.keyEquivalentModifierMask = [.shift, .command]
        editMenu.addItem(redoItem)
        
        editMenu.addItem(NSMenuItem.separator())
        
        // Cut
        editMenu.addItem(
            NSMenuItem(
                title: "Cut",
                action: #selector(NSText.cut(_:)),
                keyEquivalent: "x"
            )
        )
        
        // Copy
        editMenu.addItem(
            NSMenuItem(
                title: "Copy",
                action: #selector(NSText.copy(_:)),
                keyEquivalent: "c"
            )
        )
        
        // Paste
        editMenu.addItem(
            NSMenuItem(
                title: "Paste",
                action: #selector(NSText.paste(_:)),
                keyEquivalent: "v"
            )
        )
        
        // Select All
        editMenu.addItem(
            NSMenuItem(
                title: "Select All",
                action: #selector(NSResponder.selectAll(_:)),
                keyEquivalent: "a"
            )
        )
        
        editMenu.addItem(NSMenuItem.separator())
        
        // Get Info
        editMenu.addItem(
            NSMenuItem(
                title: "Get Info",
                action: #selector(MainWindowController.getInfoSelected),
                keyEquivalent: "i"
            )
        )
        
        // Duplicate
        editMenu.addItem(
            NSMenuItem(
                title: "Duplicate",
                action: #selector(MainWindowController.duplicateSelected),
                keyEquivalent: "d"
            )
        )
        
        let menuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        menuItem.submenu = editMenu
        return menuItem
    }
    
    // MARK: - View Menu
    
    private static func buildViewMenu() -> NSMenuItem {
        let viewMenu = NSMenu(title: "View")

        // Toggle Sidebar
        let toggleSidebarItem = NSMenuItem(
            title: "Toggle Sidebar",
            action: #selector(MainWindowController.toggleSidebar),
            keyEquivalent: "s"
        )
        toggleSidebarItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(toggleSidebarItem)
        
        // Toggle Preview Panel
        let togglePreviewItem = NSMenuItem(
            title: "Toggle Preview Panel",
            action: #selector(MainWindowController.toggleRightSidebar),
            keyEquivalent: "p"
        )
        togglePreviewItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(togglePreviewItem)

        viewMenu.addItem(NSMenuItem.separator())

        let showHiddenItem = NSMenuItem(
            title: "Show Hidden Files",
            action: #selector(MainWindowController.toggleHiddenFiles),
            keyEquivalent: "."
        )
        showHiddenItem.keyEquivalentModifierMask = [.shift, .command]
        viewMenu.addItem(showHiddenItem)
        
        // Refresh
        let refreshItem = NSMenuItem(
            title: "Refresh",
            action: #selector(MainWindowController.refresh),
            keyEquivalent: "r"
        )
        viewMenu.addItem(refreshItem)

        viewMenu.addItem(NSMenuItem.separator())

        // Tab navigation
        let nextTabItem = NSMenuItem(
            title: "Show Next Tab",
            action: #selector(MainWindowController.selectNextTab),
            keyEquivalent: "\t"
        )
        nextTabItem.keyEquivalentModifierMask = [.control]
        viewMenu.addItem(nextTabItem)

        let prevTabItem = NSMenuItem(
            title: "Show Previous Tab",
            action: #selector(MainWindowController.selectPreviousTab),
            keyEquivalent: "\t"
        )
        prevTabItem.keyEquivalentModifierMask = [.control, .shift]
        viewMenu.addItem(prevTabItem)

        viewMenu.addItem(NSMenuItem.separator())

        // Dual pane mode
        let dualPaneItem = NSMenuItem(
            title: "Dual Pane Mode",
            action: #selector(MainWindowController.toggleDualPaneMode),
            keyEquivalent: "d"
        )
        dualPaneItem.keyEquivalentModifierMask = [.shift, .command]
        viewMenu.addItem(dualPaneItem)

        viewMenu.addItem(NSMenuItem.separator())

        viewMenu.addItem(
            NSMenuItem(
                title: "Go to Folder...",
                action: #selector(MainWindowController.goToFolder),
                keyEquivalent: "l"
            )
        )

        viewMenu.addItem(NSMenuItem.separator())

        viewMenu.addItem(
            NSMenuItem(
                title: "as Icons",
                action: #selector(MainWindowController.switchToIconView),
                keyEquivalent: "1"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: "as List",
                action: #selector(MainWindowController.switchToListView),
                keyEquivalent: "2"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: "as Columns",
                action: #selector(MainWindowController.switchToColumnView),
                keyEquivalent: "3"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: "as Gallery",
                action: #selector(MainWindowController.switchToGalleryView),
                keyEquivalent: "4"
            )
        )

        let menuItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        menuItem.submenu = viewMenu
        return menuItem
    }
    
    // MARK: - Go Menu
    
    private static func buildGoMenu() -> NSMenuItem {
        let goMenu = NSMenu(title: "Go")
        
        // Back
        goMenu.addItem(
            NSMenuItem(
                title: "Back",
                action: #selector(MainWindowController.goBack),
                keyEquivalent: "["
            )
        )
        
        // Forward
        goMenu.addItem(
            NSMenuItem(
                title: "Forward",
                action: #selector(MainWindowController.goForward),
                keyEquivalent: "]"
            )
        )
        
        // Enclosing Folder
        let enclosingItem = NSMenuItem(
            title: "Enclosing Folder",
            action: #selector(MainWindowController.goUp),
            keyEquivalent: ""
        )
        enclosingItem.keyEquivalentModifierMask = [.command]
        // Use up arrow as key equivalent
        goMenu.addItem(enclosingItem)
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Go to Folder
        goMenu.addItem(
            NSMenuItem(
                title: "Go to Folder...",
                action: #selector(MainWindowController.goToFolder),
                keyEquivalent: "g"
            )
        )
        goMenu.item(withTitle: "Go to Folder...")?.keyEquivalentModifierMask = [.shift, .command]
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Quick Links
        let desktopItem = NSMenuItem(
            title: "Desktop",
            action: #selector(MainWindowController.goToDesktop),
            keyEquivalent: "d"
        )
        desktopItem.keyEquivalentModifierMask = [.shift, .command]
        goMenu.addItem(desktopItem)
        
        let homeItem = NSMenuItem(
            title: "Home",
            action: #selector(MainWindowController.goToHome),
            keyEquivalent: "h"
        )
        homeItem.keyEquivalentModifierMask = [.shift, .command]
        goMenu.addItem(homeItem)
        
        let documentsItem = NSMenuItem(
            title: "Documents",
            action: #selector(MainWindowController.goToDocuments),
            keyEquivalent: ""
        )
        goMenu.addItem(documentsItem)
        
        let downloadsItem = NSMenuItem(
            title: "Downloads",
            action: #selector(MainWindowController.goToDownloads),
            keyEquivalent: ""
        )
        goMenu.addItem(downloadsItem)
        
        let applicationsItem = NSMenuItem(
            title: "Applications",
            action: #selector(MainWindowController.goToApplications),
            keyEquivalent: "a"
        )
        applicationsItem.keyEquivalentModifierMask = [.shift, .command]
        goMenu.addItem(applicationsItem)
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Recent Folders
        let recentItem = NSMenuItem(
            title: "Recent Folders",
            action: nil,
            keyEquivalent: ""
        )
        recentItem.submenu = buildRecentFoldersMenu()
        goMenu.addItem(recentItem)
        
        let menuItem = NSMenuItem(title: "Go", action: nil, keyEquivalent: "")
        menuItem.submenu = goMenu
        return menuItem
    }
    
    private static func buildRecentFoldersMenu() -> NSMenu {
        let menu = NSMenu()
        
        // Add placeholder items for recent folders
        // In a real implementation, these would be populated from a recent folders list
        let home = FileManager.default.homeDirectoryForCurrentUser
        let recentPaths = [
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Documents"),
            home.appendingPathComponent("Downloads")
        ]
        
        for url in recentPaths {
            let item = NSMenuItem(
                title: url.lastPathComponent,
                action: #selector(MainWindowController.goToRecentFolder(_:)),
                keyEquivalent: ""
            )
            item.representedObject = url
            menu.addItem(item)
        }
        
        return menu
    }
    
    // MARK: - Window Menu
    
    private static func buildWindowMenu() -> NSMenuItem {
        let windowMenu = NSMenu(title: "Window")
        
        windowMenu.addItem(
            NSMenuItem(
                title: "Minimize",
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        
        windowMenu.addItem(
            NSMenuItem(
                title: "Zoom",
                action: #selector(NSWindow.performZoom(_:)),
                keyEquivalent: ""
            )
        )
        
        let menuItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        menuItem.submenu = windowMenu
        return menuItem
    }
    
    // MARK: - Help Menu
    
    private static func buildHelpMenu() -> NSMenuItem {
        let helpMenu = NSMenu(title: "Help")
        
        helpMenu.addItem(
            NSMenuItem(
                title: "PathPane Help",
                action: nil,
                keyEquivalent: ""
            )
        )
        
        let menuItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        menuItem.submenu = helpMenu
        return menuItem
    }
}