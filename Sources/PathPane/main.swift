// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// Main entry point for PathPane application
@main
struct PathPaneApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

// MARK: - Application Delegate

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    
    static var shared: AppDelegate {
        NSApp.delegate as! AppDelegate
    }
    
    private var windowControllers: [MainWindowController] = []
    private var viewMenuDelegate: ViewMenuDelegate?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Start update manager
        UpdateManager.shared.startUpdater()
        
        setupMainMenu()
        
        setupKeyHandlers()
        
        createMainWindow()
        
        // Check for updates on launch
        UpdateManager.shared.checkForUpdatesOnLaunch()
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
    }

    private func setupKeyHandlers() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.modifierFlags.contains(.command) && event.keyCode == 45 { // Cmd+N
                self?.createMainWindow()
                return nil
            }
            return event
        }
    }

    @objc func createMainWindow() {
        let windowController = MainWindowController()
        
        // Offset new window from existing key window
        if let existingWindow = NSApp.keyWindow {
            let offset: CGFloat = 40
            let existingFrame = existingWindow.frame
            var newFrame = windowController.window?.frame ?? .zero
            newFrame.origin.x = existingFrame.origin.x + offset
            newFrame.origin.y = existingFrame.origin.y - offset
            // Make sure window stays on screen
            if let screen = existingWindow.screen {
                let screenFrame = screen.visibleFrame
                if newFrame.origin.x + newFrame.width > screenFrame.maxX {
                    newFrame.origin.x = screenFrame.minX
                }
                if newFrame.origin.y < screenFrame.minY {
                    newFrame.origin.y = screenFrame.maxY - newFrame.height
                }
            }
            windowController.window?.setFrame(newFrame, display: false)
        }
        
        windowController.showWindow()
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
            settingsWC.window?.makeKeyAndOrderFront(nil)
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
            settingsWC.window?.makeKeyAndOrderFront(nil)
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