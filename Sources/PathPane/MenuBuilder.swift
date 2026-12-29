// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Server Menu Delegate

@MainActor
final class FileMenuDelegate: NSObject, NSMenuDelegate {
    static let shared = FileMenuDelegate()
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        print("=== FileMenuDelegate.menuNeedsUpdate called ===")
        for item in menu.items {
            print("Item: \(item.title), target=\(item.target != nil ? "\(item.target!)" : "nil"), action=\(item.action?.description ?? "nil")")
        }
        print("=== FileMenuDelegate END ===")
    }
}

@MainActor
final class ServerMenuDelegate: NSObject, NSMenuDelegate {
    static let shared = ServerMenuDelegate()
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        print("=== ServerMenuDelegate.menuNeedsUpdate called ===")
        menu.removeAllItems()
        
        let profiles = ServerProfileManager.shared.profiles
        let defaultId = ServerProfileManager.shared.defaultProfileId
        print("Profiles count: \(profiles.count), defaultId: \(String(describing: defaultId))")
        
        if profiles.isEmpty {
            let item = NSMenuItem(title: L("menu.noServersConfigured"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            for profile in profiles {
                var title = profile.displayName
                if profile.id == defaultId {
                    title += " (" + L("menu.default") + ")"
                }
                let item = NSMenuItem(
                    title: title,
                    action: #selector(AppDelegate.connectToServerProfile(_:)),
                    keyEquivalent: ""
                )
                item.target = AppDelegate.shared
                item.representedObject = profile
                print("Server item: \(profile.name), target=\(item.target != nil ? "set" : "nil"), action=\(item.action?.description ?? "nil")")
                menu.addItem(item)
            }
        }
        
        menu.addItem(NSMenuItem.separator())
        
        let newConnectionItem = NSMenuItem(
            title: L("menu.newConnection") + "...",
            action: #selector(AppDelegate.openConnectionDialog(_:)),
            keyEquivalent: ""
        )
        newConnectionItem.target = AppDelegate.shared
        print("New Connection item: target=\(newConnectionItem.target != nil ? "set" : "nil"), action=\(newConnectionItem.action?.description ?? "nil")")
        menu.addItem(newConnectionItem)
        print("=== ServerMenuDelegate.menuNeedsUpdate END ===")
    }
}

// MARK: - Menu Builder

struct MenuBuilder {

    // MARK: - Build Main Menu

    @MainActor
    static func buildMainMenu() -> NSMenu {
        print("=== MenuBuilder.buildMainMenu START ===")
        let mainMenu = NSMenu()
        
        // App menu
        mainMenu.addItem(buildAppMenu())
        
        // File menu
        print("=== Building File Menu ===")
        mainMenu.addItem(buildFileMenu())
        print("=== File Menu Built ===")
        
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

    @MainActor
    private static func buildAppMenu() -> NSMenuItem {
        let appMenu = NSMenu()
        
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.about"),
                action: #selector(AppDelegate.showAbout),
                keyEquivalent: ""
            )
        )
        
        appMenu.addItem(NSMenuItem.separator())

        let checkUpdateItem = NSMenuItem(
            title: L("menu.checkForUpdates"),
            action: nil,
            keyEquivalent: ""
        )
        checkUpdateItem.target = UpdateManager.shared
        checkUpdateItem.action = #selector(UpdateManager.checkForUpdates)
        checkUpdateItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        appMenu.addItem(checkUpdateItem)

        let settingsItem = NSMenuItem(
            title: L("menu.settings"),
            action: #selector(AppDelegate.showSettings),
            keyEquivalent: ","
        )
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        appMenu.addItem(settingsItem)
        
        appMenu.addItem(NSMenuItem.separator())
        
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.hide"),
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        
        let hideOthersItem = NSMenuItem(
            title: L("menu.hideOthers"),
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.option, .command]
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(
            title: L("menu.showAll"),
            action: #selector(AppDelegate.showAllApplications),
            keyEquivalent: ""
        )
        showAllItem.target = NSApp.delegate
        appMenu.addItem(showAllItem)

        appMenu.addItem(NSMenuItem.separator())
        
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.quit"),
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        
        let menuItem = NSMenuItem(title: "PathPane", action: nil, keyEquivalent: "")
        menuItem.submenu = appMenu
        return menuItem
    }
    
    // MARK: - File Menu

    @MainActor
    private static func buildFileMenu() -> NSMenuItem {
        let fileMenu = NSMenu(title: L("menu.file"))
        fileMenu.delegate = FileMenuDelegate.shared
        print("=== File menu created, delegate set ===")
        
        fileMenu.addItem(
            NSMenuItem(
                title: L("menu.newWindow"),
                action: #selector(AppDelegate.createMainWindow),
                keyEquivalent: "n"
            )
        )
        
        fileMenu.addItem(
            NSMenuItem(
                title: L("menu.newTab"),
                action: #selector(MainWindowController.createNewTab),
                keyEquivalent: "t"
            )
        )
        
        let newFolderItem = NSMenuItem(
            title: L("menu.newFolder"),
            action: #selector(MainWindowController.createNewFolder),
            keyEquivalent: "n"
        )
        newFolderItem.keyEquivalentModifierMask = [.shift, .command]
        fileMenu.addItem(newFolderItem)

        let newTextFileItem = NSMenuItem(
            title: L("menu.newTextFile"),
            action: #selector(MainWindowController.createNewTextFile),
            keyEquivalent: "t"
        )
        newTextFileItem.keyEquivalentModifierMask = [.shift, .command]
        fileMenu.addItem(newTextFileItem)

        fileMenu.addItem(NSMenuItem.separator())

        // Open selected file
        fileMenu.addItem(
            NSMenuItem(
                title: L("menu.open"),
                action: #selector(MainWindowController.openSelected(_:)),
                keyEquivalent: "o"
            )
        )

        fileMenu.addItem(
            NSMenuItem(
                title: L("menu.openFile"),
                action: #selector(MainWindowController.showOpenPanel),
                keyEquivalent: "o"
            )
        )
        fileMenu.item(withTitle: L("menu.openFile"))?.keyEquivalentModifierMask = [.command, .option]

        fileMenu.addItem(NSMenuItem.separator())
        
        print("=== Building File Menu Connect Items ===")
        
        // Connect to Server... - opens connection dialog
        let connectItem = NSMenuItem(
            title: L("menu.connectToServer") + "...",
            action: #selector(AppDelegate.openConnectionDialog(_:)),
            keyEquivalent: "k"
        )
        connectItem.target = AppDelegate.shared
        print("Connect to Server: target=\(connectItem.target != nil ? "AppDelegate.shared" : "nil"), action=\(connectItem.action?.description ?? "nil")")
        fileMenu.addItem(connectItem)
        
        // Server list submenu
        let serversMenuItem = NSMenuItem(title: L("menu.servers"), action: nil, keyEquivalent: "")
        serversMenuItem.submenu = buildServersMenu()
        fileMenu.addItem(serversMenuItem)
        
        // Quick connect to default server
        let quickConnectItem = NSMenuItem(
            title: L("menu.quickConnect"),
            action: #selector(AppDelegate.quickConnectToDefaultServer(_:)),
            keyEquivalent: "k"
        )
        quickConnectItem.keyEquivalentModifierMask = [.shift, .command]
        quickConnectItem.target = AppDelegate.shared
        print("Quick Connect: target=\(quickConnectItem.target != nil ? "AppDelegate.shared" : "nil"), action=\(quickConnectItem.action?.description ?? "nil")")
        fileMenu.addItem(quickConnectItem)
        
        print("=== File Menu Connect Items END ===")
        
        fileMenu.addItem(NSMenuItem.separator())
        
        fileMenu.addItem(
            NSMenuItem(
                title: L("menu.closeTab"),
                action: #selector(MainWindowController.closeCurrentTab),
                keyEquivalent: "w"
            )
        )

        let closeWindowItem = NSMenuItem(
            title: L("menu.closeWindow"),
            action: #selector(AppDelegate.closeWindow),
            keyEquivalent: "w"
        )
        closeWindowItem.keyEquivalentModifierMask = [.option, .command]
        closeWindowItem.target = NSApp.delegate
        fileMenu.addItem(closeWindowItem)

        let menuItem = NSMenuItem(title: L("menu.file"), action: nil, keyEquivalent: "")
        menuItem.submenu = fileMenu
        return menuItem
    }
    
    // MARK: - Edit Menu

    private static func buildEditMenu() -> NSMenuItem {
        let editMenu = NSMenu(title: L("menu.edit"))

        // Undo
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.undo"),
                action: #selector(MainWindowController.undo),
                keyEquivalent: "z"
            )
        )

        // Redo
        let redoItem = NSMenuItem(
            title: L("menu.redo"),
            action: #selector(MainWindowController.redo),
            keyEquivalent: "z"
        )
        redoItem.keyEquivalentModifierMask = [.shift, .command]
        editMenu.addItem(redoItem)

        editMenu.addItem(NSMenuItem.separator())

        // Cut
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.cut"),
                action: #selector(MainWindowController.cutSelectedItems(_:)),
                keyEquivalent: "x"
            )
        )

        // Copy
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.copy"),
                action: #selector(MainWindowController.copySelectedItems(_:)),
                keyEquivalent: "c"
            )
        )

        // Paste
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.paste"),
                action: #selector(MainWindowController.pasteItems(_:)),
                keyEquivalent: "v"
            )
        )

        // Select All
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.selectAll"),
                action: #selector(MainWindowController.selectAllItems),
                keyEquivalent: "a"
            )
        )

        editMenu.addItem(NSMenuItem.separator())

        // Get Info
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.getInfo"),
                action: #selector(MainWindowController.getInfoSelected),
                keyEquivalent: "i"
            )
        )

        // Duplicate
        editMenu.addItem(
            NSMenuItem(
                title: L("menu.duplicate"),
                action: #selector(MainWindowController.duplicateSelected),
                keyEquivalent: ""
            )
        )

        let menuItem = NSMenuItem(title: L("menu.edit"), action: nil, keyEquivalent: "")
        menuItem.submenu = editMenu
        return menuItem
    }
    
    // MARK: - View Menu

    @MainActor
    private static func buildViewMenu() -> NSMenuItem {
        let viewMenu = NSMenu(title: L("menu.view"))

        // Toggle Sidebar
        let toggleSidebarItem = NSMenuItem(
            title: L("menu.toggleSidebar"),
            action: #selector(AppDelegate.toggleSidebar),
            keyEquivalent: "s"
        )
        toggleSidebarItem.keyEquivalentModifierMask = [.command, .control]
        toggleSidebarItem.target = NSApp.delegate
        viewMenu.addItem(toggleSidebarItem)

        viewMenu.addItem(NSMenuItem.separator())

        let showHiddenItem = NSMenuItem(
            title: L("menu.showHiddenFiles"),
            action: #selector(MainWindowController.toggleHiddenFiles),
            keyEquivalent: "."
        )
        showHiddenItem.keyEquivalentModifierMask = [.shift, .command]
        viewMenu.addItem(showHiddenItem)
        
        // Refresh
        let refreshItem = NSMenuItem(
            title: L("menu.refresh"),
            action: #selector(MainWindowController.refresh),
            keyEquivalent: "r"
        )
        viewMenu.addItem(refreshItem)

        viewMenu.addItem(NSMenuItem.separator())

        // Tab navigation
        let nextTabItem = NSMenuItem(
            title: L("menu.nextTab"),
            action: #selector(MainWindowController.selectNextTab),
            keyEquivalent: "\t"
        )
        nextTabItem.keyEquivalentModifierMask = [.control]
        viewMenu.addItem(nextTabItem)

        let prevTabItem = NSMenuItem(
            title: L("menu.previousTab"),
            action: #selector(MainWindowController.selectPreviousTab),
            keyEquivalent: "\t"
        )
        prevTabItem.keyEquivalentModifierMask = [.control, .shift]
        viewMenu.addItem(prevTabItem)

        viewMenu.addItem(NSMenuItem.separator())

        // Dual pane mode
        let dualPaneItem = NSMenuItem(
            title: L("menu.dualPaneMode"),
            action: #selector(MainWindowController.toggleDualPaneMode),
            keyEquivalent: "d"
        )
        viewMenu.addItem(dualPaneItem)

        viewMenu.addItem(NSMenuItem.separator())

        viewMenu.addItem(
            NSMenuItem(
                title: L("menu.goToFolder"),
                action: #selector(MainWindowController.goToFolder),
                keyEquivalent: "l"
            )
        )

        viewMenu.addItem(NSMenuItem.separator())

        viewMenu.addItem(
            NSMenuItem(
                title: L("menu.viewAsIcons"),
                action: #selector(MainWindowController.switchToIconView),
                keyEquivalent: "1"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: L("menu.viewAsList"),
                action: #selector(MainWindowController.switchToListView),
                keyEquivalent: "2"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: L("menu.viewAsColumns"),
                action: #selector(MainWindowController.switchToColumnView),
                keyEquivalent: "3"
            )
        )

        viewMenu.addItem(
            NSMenuItem(
                title: L("menu.viewAsGallery"),
                action: #selector(MainWindowController.switchToGalleryView),
                keyEquivalent: "4"
            )
        )

        let menuItem = NSMenuItem(title: L("menu.view"), action: nil, keyEquivalent: "")
        menuItem.submenu = viewMenu
        return menuItem
    }
    
    // MARK: - Go Menu
    
    private static func buildGoMenu() -> NSMenuItem {
        let goMenu = NSMenu(title: L("menu.go"))
        
        // Back
        goMenu.addItem(
            NSMenuItem(
                title: L("menu.back"),
                action: #selector(MainWindowController.goBack),
                keyEquivalent: "["
            )
        )
        
        // Forward
        goMenu.addItem(
            NSMenuItem(
                title: L("menu.forward"),
                action: #selector(MainWindowController.goForward),
                keyEquivalent: "]"
            )
        )
        
        // Enclosing Folder
        let enclosingItem = NSMenuItem(
            title: L("menu.enclosingFolder"),
            action: #selector(MainWindowController.goUp),
            keyEquivalent: ""
        )
        enclosingItem.keyEquivalentModifierMask = [.command]
        goMenu.addItem(enclosingItem)
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Go to Folder
        goMenu.addItem(
            NSMenuItem(
                title: L("menu.goToFolder"),
                action: #selector(MainWindowController.goToFolder),
                keyEquivalent: "g"
            )
        )
        goMenu.item(withTitle: L("menu.goToFolder"))?.keyEquivalentModifierMask = [.shift, .command]
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Quick Links
        let desktopItem = NSMenuItem(
            title: L("menu.desktop"),
            action: #selector(MainWindowController.goToDesktop),
            keyEquivalent: ""
        )
        goMenu.addItem(desktopItem)
        
        let homeItem = NSMenuItem(
            title: L("menu.home"),
            action: #selector(MainWindowController.goToHome),
            keyEquivalent: "h"
        )
        homeItem.keyEquivalentModifierMask = [.shift, .command]
        goMenu.addItem(homeItem)
        
        let documentsItem = NSMenuItem(
            title: L("menu.documents"),
            action: #selector(MainWindowController.goToDocuments),
            keyEquivalent: ""
        )
        goMenu.addItem(documentsItem)
        
        let downloadsItem = NSMenuItem(
            title: L("menu.downloads"),
            action: #selector(MainWindowController.goToDownloads),
            keyEquivalent: ""
        )
        goMenu.addItem(downloadsItem)
        
        let applicationsItem = NSMenuItem(
            title: L("menu.applications"),
            action: #selector(MainWindowController.goToApplications),
            keyEquivalent: "a"
        )
        applicationsItem.keyEquivalentModifierMask = [.shift, .command]
        goMenu.addItem(applicationsItem)
        
        goMenu.addItem(NSMenuItem.separator())
        
        // Recent Folders
        let recentItem = NSMenuItem(
            title: L("menu.recentFolders"),
            action: nil,
            keyEquivalent: ""
        )
        recentItem.submenu = buildRecentFoldersMenu()
        goMenu.addItem(recentItem)
        
        let menuItem = NSMenuItem(title: L("menu.go"), action: nil, keyEquivalent: "")
        menuItem.submenu = goMenu
        return menuItem
    }
    
    private static func buildRecentFoldersMenu() -> NSMenu {
        let menu = NSMenu()
        
        // Add placeholder items for recent folders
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
    
    @MainActor
    private static func buildServersMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = ServerMenuDelegate.shared
        return menu
    }
    
    // MARK: - Window Menu
    
    private static func buildWindowMenu() -> NSMenuItem {
        let windowMenu = NSMenu(title: L("menu.window"))
        
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.minimize"),
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.zoom"),
                action: #selector(NSWindow.performZoom(_:)),
                keyEquivalent: ""
            )
        )
        
        let menuItem = NSMenuItem(title: L("menu.window"), action: nil, keyEquivalent: "")
        menuItem.submenu = windowMenu
        return menuItem
    }
    
    // MARK: - Help Menu
    
    private static func buildHelpMenu() -> NSMenuItem {
        let helpMenu = NSMenu(title: L("menu.help"))
        
        helpMenu.addItem(
            NSMenuItem(
                title: L("menu.pathpaneHelp"),
                action: nil,
                keyEquivalent: ""
            )
        )
        
        let menuItem = NSMenuItem(title: L("menu.help"), action: nil, keyEquivalent: "")
        menuItem.submenu = helpMenu
        return menuItem
    }
}