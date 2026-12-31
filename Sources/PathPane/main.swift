// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// Main entry point for PathPane application
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()

// MARK: - Application Delegate

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {

    static var shared: AppDelegate {
        NSApp.delegate as! AppDelegate
    }

    private var windowControllers: [MainWindowController] = []
    private var viewMenuDelegate: ViewMenuDelegate?
    private var settingsWindowController: SettingsWindowController?

    // MARK: - Menu Actions

    @objc func toggleSidebar(_ sender: Any?) {
        windowControllers.first?.toggleSidebar(sender)
    }

    @objc func closeWindow(_ sender: Any?) {
        windowControllers.first?.closeWindow(sender)
    }

    @objc func showAllApplications(_ sender: Any?) {
        NSApp.unhideAllApplications(nil)
    }
    
    @objc func openConnectionDialog(_ sender: Any?) {
        windowControllers.first?.showConnectServerDialog()
    }
    
    @objc func connectToServerProfile(_ sender: Any?) {
        if let menuItem = sender as? NSMenuItem,
           let profile = menuItem.representedObject as? ServerProfile {
            windowControllers.first?.connectToServerProfile(profile)
        }
    }
    
    @objc func quickConnectToDefaultServer(_ sender: Any?) {
        windowControllers.first?.quickConnectToDefaultServer()
    }

    @objc func createNewTab(_ sender: Any?) {
        windowControllers.first?.createNewTab()
    }

    @objc func closeCurrentTab(_ sender: Any?) {
        windowControllers.first?.closeCurrentTab()
    }

    @objc func selectNextTab(_ sender: Any?) {
        windowControllers.first?.selectNextTab()
    }

    @objc func selectPreviousTab(_ sender: Any?) {
        windowControllers.first?.selectPreviousTab()
    }

    // MARK: - Menu Item Validation

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // Always enable createNewTab
        if menuItem.action == #selector(createNewTab(_:)) {
            return true
        }
        // Always enable toggleSidebar
        if menuItem.action == #selector(toggleSidebar(_:)) {
            return true
        }
        // Always enable closeWindow
        if menuItem.action == #selector(closeWindow(_:)) {
            return true
        }
        // Always enable showAllApplications
        if menuItem.action == #selector(showAllApplications(_:)) {
            return true
        }
        return menuItem.isEnabled
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Apply saved theme
        applySavedTheme()
        
        // Start update manager
        UpdateManager.shared.startUpdater()
        
        setupMainMenu()
        
        setupKeyHandlers()
        
        // Start custom drag event monitor
        IconDragManager.shared.startEventMonitor()
        
        createMainWindow()
        
        // Check for updates on launch
        UpdateManager.shared.checkForUpdatesOnLaunch()
    }
    
    private func applySavedTheme() {
        let savedTheme = UserDefaults.standard.integer(forKey: "settings.theme")
        switch savedTheme {
        case 1:
            NSApp.appearance = NSAppearance(named: .aqua)
        case 2:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let settingsWC = SettingsWindowController.shared
        
        // If settings window is visible but no main windows
        if settingsWC.window?.isVisible == true && windowControllers.isEmpty {
            // If settings is key, create main window
            if settingsWC.window?.isKeyWindow == true {
                createMainWindow()
            } else {
                // Settings visible but not key, make it key
                settingsWC.window?.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            return true
        }
        
        // If there are no visible windows, show the main window
        if !flag {
            createMainWindow()
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    private func setupMainMenu() {
        let mainMenu = MenuBuilder.buildMainMenu()
        NSApplication.shared.mainMenu = mainMenu

        // Set up View menu delegate
        viewMenuDelegate = ViewMenuDelegate(mainWindowController: windowControllers.first)
        if let viewMenuItem = mainMenu.items.first(where: { $0.title == "View" }),
           let viewMenu = viewMenuItem.submenu {
            viewMenu.delegate = viewMenuDelegate
        }
        
        // Listen for language changes to rebuild menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildMainMenu),
            name: .languageChanged,
            object: nil
        )
    }
    
    @objc private func rebuildMainMenu() {
        let mainMenu = MenuBuilder.buildMainMenu()
        NSApplication.shared.mainMenu = mainMenu
        
        // Re-set up View menu delegate
        if let viewMenuItem = mainMenu.items.first(where: { $0.title == L("menu.view") }),
           let viewMenu = viewMenuItem.submenu {
            viewMenu.delegate = viewMenuDelegate
        }
    }

    private func setupKeyHandlers() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Only handle Cmd+N (NOT Cmd+Shift+N which is for new folder)
            if event.modifierFlags.contains(.command) &&
               !event.modifierFlags.contains(.shift) &&
               event.keyCode == 45 { // Cmd+N
                self?.createMainWindow()
                return nil
            }
            return event
        }
    }

    @objc func createMainWindow() {
        let windowController = MainWindowController()
        
        windowController.showWindow()
        
        // Offset new window from existing windows (must be after showWindow)
        if let existingWindow = windowControllers.last?.window ?? NSApp.keyWindow {
            let offset: CGFloat = 50
            let existingTopLeft = NSPoint(x: existingWindow.frame.origin.x, 
                                           y: existingWindow.frame.origin.y + existingWindow.frame.height)
            let newTopLeft = NSPoint(x: existingTopLeft.x + offset, 
                                     y: existingTopLeft.y - offset)
            windowController.window?.setFrameTopLeftPoint(newTopLeft)
        }
        
        windowControllers.append(windowController)
        
        // Activate the application
        NSApp.activate(ignoringOtherApps: true)

        // Clean up closed windows
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: windowController.window,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            Task { @MainActor in
                self?.windowControllers.removeAll { $0.window == window }
            }
        }
    }
    
    @objc func createWindow() {
        createMainWindow()
    }

    // MARK: - Settings and About

    @objc func showSettings() {
        let settingsWC = SettingsWindowController.shared

        // If window is visible, bring it to front
        if settingsWC.window?.isVisible == true {
            // Check if window has an attached sheet - don't break modal state
            if settingsWC.window?.attachedSheet != nil {
                settingsWC.window?.orderFront(nil)
            } else {
                settingsWC.window?.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            // If showing About tab, switch to General tab
            if let tabView = (settingsWC.window?.contentView as? NSView)?.subviews.first as? NSTabView,
               let selectedTab = tabView.selectedTabViewItem,
               selectedTab.identifier as? String == "about" {
                settingsWC.selectTab(withIdentifier: "general")
            }
        } else {
            // Open window with General tab
            settingsWC.selectTab(withIdentifier: "general")
            settingsWC.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc func showAbout() {
        let settingsWC = SettingsWindowController.shared

        // If window is visible, bring it to front
        if settingsWC.window?.isVisible == true {
            // Check if window has an attached sheet - don't break modal state
            if settingsWC.window?.attachedSheet != nil {
                settingsWC.window?.orderFront(nil)
            } else {
                settingsWC.window?.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            settingsWC.selectTab(withIdentifier: "about")
        } else {
            // Open window with About tab
            settingsWC.selectTab(withIdentifier: "about")
            settingsWC.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}