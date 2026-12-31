// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Server Table View

/// Custom table view that handles right-click selection
class ServerTableView: NSTableView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)

        // If right-clicking on a row, select it first
        if row >= 0 && row < numberOfRows {
            if !selectedRowIndexes.contains(row) {
                selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        }

        return super.menu(for: event)
    }
}

// MARK: - Settings Window Controller

@MainActor
class SettingsWindowController: NSWindowController {

    // MARK: - Properties

    private var tabView: NSTabView!
    private var generalTab: NSView!
    private var serversTab: NSView!
    private var aboutTab: NSView!
    private var activeSheetWindow: NSWindow?
    private var keyEventMonitor: Any?

    // Servers tab components
    private var serversTableView: ServerTableView!
    private var serversScrollView: NSScrollView!
    private var editServerButton: NSButton!
    private var deleteServerButton: NSButton!
    private var setDefaultServerButton: NSButton!

    // Layout constants
    private let labelWidth: CGFloat = 120
    private let controlWidth: CGFloat = 200
    private let rowSpacing: CGFloat = 16

    // MARK: - Singleton

    static let shared = SettingsWindowController()

    // MARK: - Initialization

    private init() {
        // Create window
        let screenFrame = NSScreen.main?.visibleFrame ?? .zero
        let width: CGFloat = 550
        let height: CGFloat = 400
        let x = screenFrame.midX - width / 2
        let y = screenFrame.midY - height / 2
        let frame = NSRect(x: x, y: y, width: width, height: height)

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 450, height: 300)

        super.init(window: window)

        setupUI()
        setupKeyHandlers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - UI Setup

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        tabView = NSTabView(frame: contentView.bounds.insetBy(dx: 10, dy: 10))
        tabView.autoresizingMask = [.width, .height]

        recreateTabs()

        contentView.addSubview(tabView)

        // Listen for language changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languageDidChange),
            name: .languageChanged,
            object: nil
        )

        // Listen for server profile changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(serverProfilesDidChange),
            name: .serverProfilesDidChange,
            object: nil
        )
    }

    @objc private func serverProfilesDidChange() {
        serversTableView?.reloadData()
    }

    @objc private func languageDidChange() {
        recreateTabs()
    }

    private func recreateTabs() {
        // Remove existing tabs
        while let tab = tabView.tabViewItems.first {
            tabView.removeTabViewItem(tab)
        }

        generalTab = createGeneralTab()
        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = L("settings.tab.general")
        generalItem.view = generalTab
        tabView.addTabViewItem(generalItem)

        serversTab = createServersTab()
        let serversItem = NSTabViewItem(identifier: "servers")
        serversItem.label = L("settings.tab.servers")
        serversItem.view = serversTab
        tabView.addTabViewItem(serversItem)

        aboutTab = createAboutTab()
        let aboutItem = NSTabViewItem(identifier: "about")
        aboutItem.label = L("settings.tab.about")
        aboutItem.view = aboutTab
        tabView.addTabViewItem(aboutItem)

        // Update window title
        window?.title = L("settings.title")
    }

    // MARK: - Public Methods

    func selectTab(withIdentifier identifier: String) {
        tabView.selectTabViewItem(withIdentifier: identifier)
    }

    // MARK: - Layout Helpers

    private func wrapInTopAlignedContainer(_ stack: NSStackView) -> NSView {
        let container = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
        ])
        return container
    }

    private func makeRow(label: String, control: NSView) -> NSStackView {
        let labelField = NSTextField(labelWithString: label)
        labelField.alignment = .right
        labelField.translatesAutoresizingMaskIntoConstraints = false
        labelField.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true

        control.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [labelField, control])
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .centerY
        return row
    }

    private func makeVerticalStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = rowSpacing
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        return stack
    }

    // MARK: - Tab Creation

    private func createGeneralTab() -> NSView {
        let stack = makeVerticalStack()

        // Row: Theme
        let themePopup = NSPopUpButton()
        let themes: [(key: String, value: Int)] = [
            ("settings.theme.system", 0),
            ("settings.theme.light", 1),
            ("settings.theme.dark", 2),
        ]
        for theme in themes {
            themePopup.addItem(withTitle: L(theme.key))
            themePopup.lastItem?.representedObject = theme.value
        }
        let savedTheme = UserDefaults.standard.integer(forKey: "settings.theme")
        themePopup.selectItem(at: savedTheme)
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))
        themePopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.theme"), control: themePopup))

        // Row: Language
        let languagePopup = NSPopUpButton()
        for language in AppLanguage.allCases {
            languagePopup.addItem(withTitle: language.displayName)
            languagePopup.lastItem?.representedObject = language
        }
        let current = LocalizationManager.currentLanguage
        if let index = AppLanguage.allCases.firstIndex(of: current) {
            languagePopup.selectItem(at: index)
        }
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged(_:))
        languagePopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.language"), control: languagePopup))

        // Row: Default View Mode
        let viewModePopup = NSPopUpButton()
        for mode in ViewMode.allCases {
            viewModePopup.addItem(withTitle: mode.displayName)
            viewModePopup.lastItem?.representedObject = mode
        }
        let currentMode = SettingsManager.shared.viewMode
        if let index = ViewMode.allCases.firstIndex(of: currentMode) {
            viewModePopup.selectItem(at: index)
        }
        viewModePopup.target = self
        viewModePopup.action = #selector(viewModeChanged(_:))
        viewModePopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.viewmode"), control: viewModePopup))

        // Row: Default New Window Location
        let windowLocationPopup = NSPopUpButton()
        // Add standard locations (excluding custom)
        for location in DefaultNewWindowLocation.allCases where location != .custom {
            windowLocationPopup.addItem(withTitle: location.displayName)
            windowLocationPopup.lastItem?.representedObject = location
        }

        // Add custom location item if already configured
        let currentWindowLocation = SettingsManager.shared.defaultNewWindowLocation
        let customWindowPath = SettingsManager.shared.customNewWindowPath
        if let path = customWindowPath {
            let url = URL(fileURLWithPath: path)
            // Insert custom item before "Other..."
            let customIndex = windowLocationPopup.numberOfItems
            windowLocationPopup.insertItem(withTitle: url.lastPathComponent, at: customIndex)
            windowLocationPopup.itemArray[customIndex].representedObject =
                DefaultNewWindowLocation.custom
        }

        // Always add "Other..." at the end
        windowLocationPopup.addItem(withTitle: DefaultNewWindowLocation.custom.displayName)
        windowLocationPopup.lastItem?.representedObject = "Other"

        // Select current location
        for (index, menuItem) in windowLocationPopup.itemArray.enumerated() {
            if let loc = menuItem.representedObject as? DefaultNewWindowLocation,
                loc == currentWindowLocation
            {
                windowLocationPopup.selectItem(at: index)
                break
            }
        }

        windowLocationPopup.target = self
        windowLocationPopup.action = #selector(newWindowLocationChanged(_:))
        windowLocationPopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(
            makeRow(label: L("settings.newwindow.location"), control: windowLocationPopup))

        // Row: Default New Tab Location
        let tabLocationPopup = NSPopUpButton()
        for location in DefaultNewTabLocation.allCases {
            tabLocationPopup.addItem(withTitle: location.displayName)
            tabLocationPopup.lastItem?.representedObject = location
        }

        // Select current location
        let currentTabLocation = SettingsManager.shared.defaultNewTabLocation
        if let index = DefaultNewTabLocation.allCases.firstIndex(of: currentTabLocation) {
            tabLocationPopup.selectItem(at: index)
        }

        tabLocationPopup.target = self
        tabLocationPopup.action = #selector(newTabLocationChanged(_:))
        tabLocationPopup.widthAnchor.constraint(equalToConstant: controlWidth).isActive = true
        stack.addArrangedSubview(
            makeRow(label: L("settings.newtab.location"), control: tabLocationPopup))

        // Row: Update
        let updateFrequencyPopup = NSPopUpButton()
        for frequency in UpdateManager.CheckFrequency.allCases {
            updateFrequencyPopup.addItem(withTitle: frequency.displayName)
            updateFrequencyPopup.lastItem?.representedObject = frequency
        }
        updateFrequencyPopup.selectItem(withTitle: UpdateManager.shared.checkFrequency.displayName)
        updateFrequencyPopup.target = self
        updateFrequencyPopup.action = #selector(updateFrequencyChanged(_:))
        updateFrequencyPopup.widthAnchor.constraint(equalToConstant: 150).isActive = true

        let checkNowButton = NSButton(
            title: L("settings.update.checkNow"), target: self, action: #selector(checkForUpdates))
        checkNowButton.bezelStyle = .rounded

        let updateRow = NSStackView(views: [updateFrequencyPopup, checkNowButton])
        updateRow.orientation = .horizontal
        updateRow.spacing = 12
        updateRow.alignment = .centerY
        stack.addArrangedSubview(makeRow(label: L("settings.update.frequency"), control: updateRow))

        // Section: Log
        let logLabel = NSTextField(labelWithString: L("settings.log"))
        logLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        stack.addArrangedSubview(logLabel)

        // Row: Enable Log
        let logCheckbox = NSButton(
            checkboxWithTitle: L("settings.log.enable"), target: self,
            action: #selector(logEnabledChanged(_:)))
        logCheckbox.state = LogManager.shared.logEnabled ? .on : .off
        stack.addArrangedSubview(makeRow(label: "", control: logCheckbox))

        // Row: Log Path
        let logPathField = NSTextField()
        logPathField.stringValue = "~/Library/Application Support/PathPane/pathpane.log"
        logPathField.isEditable = false
        logPathField.isBezeled = true
        logPathField.bezelStyle = .roundedBezel
        logPathField.widthAnchor.constraint(equalToConstant: 400).isActive = true
        stack.addArrangedSubview(makeRow(label: L("settings.log.path"), control: logPathField))

        return wrapInTopAlignedContainer(stack)
    }

    // MARK: - Actions

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? Int else { return }
        UserDefaults.standard.set(value, forKey: "settings.theme")
        applyTheme(value)
    }

    private func applyTheme(_ value: Int) {
        switch value {
        case 1:
            NSApp.appearance = NSAppearance(named: .aqua)
        case 2:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        guard let selected = sender.selectedItem?.representedObject as? AppLanguage else { return }
        LocalizationManager.setLanguage(selected)
    }

    @objc private func viewModeChanged(_ sender: NSPopUpButton) {
        guard let selected = sender.selectedItem?.representedObject as? ViewMode else { return }
        SettingsManager.shared.viewMode = selected

        // Notify all content views to update if they're using default view mode
        NotificationCenter.default.post(name: .globalViewModeDidChange, object: nil)
    }

    @objc private func newTabLocationChanged(_ sender: NSPopUpButton) {
        guard let selected = sender.selectedItem?.representedObject as? DefaultNewTabLocation else {
            return
        }
        SettingsManager.shared.defaultNewTabLocation = selected
    }

    @objc private func newWindowLocationChanged(_ sender: NSPopUpButton) {
        // Check if "Other..." was selected
        if let selected = sender.selectedItem?.representedObject as? String, selected == "Other" {
            // Show open panel
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.message = L("settings.newwindow.selectfolder")

            if panel.runModal() == .OK, let url = panel.url {
                SettingsManager.shared.defaultNewWindowLocation = .custom
                SettingsManager.shared.customNewWindowPath = url.path

                // Check if custom item already exists (before "Other...")
                if let existingCustomItem = sender.itemArray.first(where: {
                    ($0.representedObject as? DefaultNewWindowLocation) == .custom
                }) {
                    // Update existing custom item
                    existingCustomItem.title = url.lastPathComponent
                    sender.select(existingCustomItem)
                } else {
                    // Add new custom item before "Other..."
                    let customIndex = sender.numberOfItems - 1  // Before "Other..." which is last
                    sender.insertItem(withTitle: url.lastPathComponent, at: customIndex)
                    sender.itemArray[customIndex].representedObject =
                        DefaultNewWindowLocation.custom
                    sender.selectItem(at: customIndex)
                }
            } else {
                // Cancelled, revert to previous selection
                let currentLocation = SettingsManager.shared.defaultNewWindowLocation
                for (index, menuItem) in sender.itemArray.enumerated() {
                    if let loc = menuItem.representedObject as? DefaultNewWindowLocation,
                        loc == currentLocation
                    {
                        sender.selectItem(at: index)
                        break
                    }
                }
            }
        } else if let selected = sender.selectedItem?.representedObject as? DefaultNewWindowLocation
        {
            SettingsManager.shared.defaultNewWindowLocation = selected
        }
    }

    // MARK: - Log Actions

    @objc private func logEnabledChanged(_ sender: NSButton) {
        LogManager.shared.logEnabled = sender.state == .on
    }

    // MARK: - Servers Tab

    private func createServersTab() -> NSView {
        let container = NSView()

        // Create table view with row height for vertical centering
        serversTableView = ServerTableView()
        serversTableView.allowsEmptySelection = true
        serversTableView.allowsMultipleSelection = false
        serversTableView.usesAlternatingRowBackgroundColors = true
        serversTableView.rowHeight = 24
        serversTableView.translatesAutoresizingMaskIntoConstraints = false

        // Add columns
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = L("settings.servers.name")
        nameColumn.width = 120
        serversTableView.addTableColumn(nameColumn)

        let typeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("type"))
        typeColumn.title = L("settings.servers.type")
        typeColumn.width = 60
        serversTableView.addTableColumn(typeColumn)

        let addressColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("address"))
        addressColumn.title = L("settings.servers.address")
        addressColumn.width = 200
        serversTableView.addTableColumn(addressColumn)

        let statusColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        statusColumn.title = L("settings.servers.status")
        statusColumn.width = 80
        serversTableView.addTableColumn(statusColumn)

        // Set data source and delegate
        serversTableView.dataSource = self
        serversTableView.delegate = self
        serversTableView.doubleAction = #selector(editServer)
        serversTableView.target = self
        serversTableView.menu = createServersContextMenu()

        // Create scroll view
        serversScrollView = NSScrollView()
        serversScrollView.documentView = serversTableView
        serversScrollView.hasVerticalScroller = true
        serversScrollView.borderType = .bezelBorder
        serversScrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(serversScrollView)

        // Buttons
        let addButton = NSButton(title: "+", target: self, action: #selector(addServer))
        addButton.bezelStyle = .rounded
        addButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(addButton)

        let deleteButton = NSButton(title: "−", target: self, action: #selector(deleteServer))
        deleteButton.bezelStyle = .rounded
        deleteButton.isEnabled = false
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(deleteButton)
        deleteServerButton = deleteButton

        editServerButton = NSButton(
            title: L("settings.servers.edit"), target: self, action: #selector(editServer))
        editServerButton.bezelStyle = .rounded
        editServerButton.isEnabled = false
        editServerButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(editServerButton)

        setDefaultServerButton = NSButton(
            title: L("settings.servers.setdefault"), target: self,
            action: #selector(setDefaultServer))
        setDefaultServerButton.bezelStyle = .rounded
        setDefaultServerButton.isEnabled = false
        setDefaultServerButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(setDefaultServerButton)

        // Layout
        NSLayoutConstraint.activate([
            serversScrollView.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            serversScrollView.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: 20),
            serversScrollView.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -20),
            serversScrollView.bottomAnchor.constraint(equalTo: addButton.topAnchor, constant: -12),

            addButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            addButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
            addButton.widthAnchor.constraint(equalToConstant: 40),

            deleteButton.leadingAnchor.constraint(
                equalTo: addButton.trailingAnchor, constant: 8),
            deleteButton.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 40),

            editServerButton.leadingAnchor.constraint(
                equalTo: deleteButton.trailingAnchor, constant: 8),
            editServerButton.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            editServerButton.widthAnchor.constraint(equalToConstant: 70),

            setDefaultServerButton.leadingAnchor.constraint(
                equalTo: editServerButton.trailingAnchor, constant: 8),
            setDefaultServerButton.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            setDefaultServerButton.widthAnchor.constraint(equalToConstant: 90),
        ])

        return container
    }

    @objc private func addServer() {
        let dialog = ConnectionDialogController()
        dialog.onConnect = { [weak self] profile, _ in
            ServerProfileManager.shared.addProfile(profile)
            self?.serversTableView.reloadData()
            self?.activeSheetWindow = nil
        }

        if let settingsWindow = window {
            activeSheetWindow = dialog.window
            settingsWindow.beginSheet(dialog.window!) { [weak self] _ in
                self?.activeSheetWindow = nil
            }
        } else {
            dialog.showWindow(nil)
        }
    }

    @objc private func editServer() {
        guard let row = serversTableView.selectedRowIndexes.first,
            row < ServerProfileManager.shared.profiles.count
        else { return }

        let profile = ServerProfileManager.shared.profiles[row]

        let dialog = ConnectionDialogController()
        // Pre-fill with existing data
        dialog.loadProfile(profile)
        dialog.onConnect = { [weak self] updatedProfile, _ in
            ServerProfileManager.shared.updateProfile(updatedProfile)
            self?.serversTableView.reloadData()
            self?.activeSheetWindow = nil
        }

        if let settingsWindow = window {
            activeSheetWindow = dialog.window
            settingsWindow.beginSheet(dialog.window!) { [weak self] _ in
                self?.activeSheetWindow = nil
            }
        } else {
            dialog.showWindow(nil)
        }
    }

    @objc private func deleteServer() {
        guard let row = serversTableView.selectedRowIndexes.first,
            row < ServerProfileManager.shared.profiles.count
        else { return }

        let profile = ServerProfileManager.shared.profiles[row]

        let alert = NSAlert()
        alert.messageText = L("settings.servers.delete.confirm")
        alert.informativeText = profile.displayName
        alert.addButton(withTitle: L("Delete"))
        alert.addButton(withTitle: L("Cancel"))
        alert.alertStyle = .warning

        activeSheetWindow = alert.window
        alert.beginSheetModal(for: window!) { [weak self] response in
            self?.activeSheetWindow = nil
            if response == .alertFirstButtonReturn {
                ServerProfileManager.shared.removeProfile(profile)
                self?.serversTableView.reloadData()
                self?.updateButtonStates()
            }
        }
    }

    @objc private func setDefaultServer() {
        guard let row = serversTableView.selectedRowIndexes.first,
            row < ServerProfileManager.shared.profiles.count
        else { return }

        let profile = ServerProfileManager.shared.profiles[row]
        ServerProfileManager.shared.setDefaultProfile(profile)
        serversTableView.reloadData()
    }

    // MARK: - Context Menu

    private func createServersContextMenu() -> NSMenu {
        let menu = NSMenu()

        // New
        let newItem = NSMenuItem(
            title: L("settings.servers.new"), action: #selector(addServer), keyEquivalent: "")
        newItem.target = self
        menu.addItem(newItem)

        // Edit
        let editItem = NSMenuItem(
            title: L("settings.servers.edit"), action: #selector(editServer), keyEquivalent: "")
        editItem.target = self
        menu.addItem(editItem)

        // Delete
        let deleteItem = NSMenuItem(
            title: L("settings.servers.delete"), action: #selector(deleteServer), keyEquivalent: "\u{8}")
        deleteItem.keyEquivalentModifierMask = .command
        deleteItem.target = self
        menu.addItem(deleteItem)

        // Set as Default
        let setDefaultItem = NSMenuItem(
            title: L("settings.servers.setdefault"), action: #selector(setDefaultServer),
            keyEquivalent: "")
        setDefaultItem.target = self
        menu.addItem(setDefaultItem)

        // Separator
        menu.addItem(NSMenuItem.separator())

        // Clear All
        let clearItem = NSMenuItem(
            title: L("settings.servers.clearAll"), action: #selector(clearAllServers),
            keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.delegate = self
        return menu
    }

    private func buildContextMenu(for row: Int?) -> NSMenu {
        let menu = NSMenu()

        // New
        let newItem = NSMenuItem(
            title: L("settings.servers.new"), action: #selector(addServer), keyEquivalent: "")
        newItem.target = self
        menu.addItem(newItem)

        // Edit (only if a row is selected)
        let editItem = NSMenuItem(
            title: L("settings.servers.edit"), action: #selector(editServer), keyEquivalent: "")
        editItem.target = self
        editItem.isEnabled = row != nil
        menu.addItem(editItem)

        // Delete
        let deleteItem = NSMenuItem(
            title: L("settings.servers.delete"), action: #selector(deleteServer), keyEquivalent: "")
        deleteItem.target = self
        deleteItem.isEnabled = row != nil
        menu.addItem(deleteItem)

        // Set as Default
        let setDefaultItem = NSMenuItem(
            title: L("settings.servers.setdefault"), action: #selector(setDefaultServer),
            keyEquivalent: "")
        setDefaultItem.target = self
        setDefaultItem.isEnabled = row != nil
        menu.addItem(setDefaultItem)

        // Separator
        menu.addItem(NSMenuItem.separator())

        // Clear All
        let clearItem = NSMenuItem(
            title: L("settings.servers.clearAll"), action: #selector(clearAllServers),
            keyEquivalent: "")
        clearItem.target = self
        clearItem.isEnabled = !ServerProfileManager.shared.profiles.isEmpty
        menu.addItem(clearItem)

        return menu
    }

    @objc private func clearAllServers() {
        guard !ServerProfileManager.shared.profiles.isEmpty else { return }

        let alert = NSAlert()
        alert.messageText = L("settings.servers.clearAll.confirm")
        alert.informativeText = L("settings.servers.clearAll.message")
        alert.addButton(withTitle: L("Delete"))
        alert.addButton(withTitle: L("Cancel"))
        alert.alertStyle = .warning

        activeSheetWindow = alert.window
        alert.beginSheetModal(for: window!) { [weak self] response in
            self?.activeSheetWindow = nil
            if response == .alertFirstButtonReturn {
                // Remove all profiles and their Keychain credentials
                for profile in ServerProfileManager.shared.profiles {
                    ServerProfileManager.shared.removeProfile(profile)
                }
                self?.serversTableView.reloadData()
                self?.updateButtonStates()
            }
        }
    }

    private func updateButtonStates() {
        let hasSelection = serversTableView.selectedRowIndexes.count == 1

        editServerButton?.isEnabled = hasSelection
        deleteServerButton?.isEnabled = hasSelection
        setDefaultServerButton?.isEnabled = hasSelection
    }

    private func createAboutTab() -> NSView {
        let container = NSView()

        let appIcon = NSImageView()
        if let image = NSImage(named: "NSApplicationIcon") {
            appIcon.image = image
        } else {
            appIcon.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            appIcon.contentTintColor = .controlAccentColor
        }
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        appIcon.widthAnchor.constraint(equalToConstant: 80).isActive = true
        appIcon.heightAnchor.constraint(equalToConstant: 80).isActive = true
        container.addSubview(appIcon)

        let nameLabel = NSTextField(labelWithString: "PathPane")
        nameLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        nameLabel.alignment = .center
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(nameLabel)

        let version =
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let versionLabel = NSTextField(labelWithString: "Version \(version)")
        versionLabel.alignment = .center
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(versionLabel)

        let copyrightLabel = NSTextField(labelWithString: L("settings.about.copyright"))
        copyrightLabel.alignment = .center
        copyrightLabel.textColor = .secondaryLabelColor
        copyrightLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(copyrightLabel)

        let githubButton = NSButton(
            title: "github.com/J-Liu/PathPane", target: self, action: #selector(openGitHub))
        githubButton.bezelStyle = .rounded
        githubButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(githubButton)

        // Check for Updates button
        let checkUpdateButton = NSButton(
            title: L("settings.update.checkForUpdates"), target: self,
            action: #selector(checkForUpdates))
        checkUpdateButton.bezelStyle = .rounded
        checkUpdateButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(checkUpdateButton)

        let licenseButton = NSButton(
            title: L("settings.about.license"), target: self, action: #selector(showLicense))
        licenseButton.bezelStyle = .rounded
        licenseButton.translatesAutoresizingMaskIntoConstraints = false

        let noticeButton = NSButton(
            title: L("settings.about.notice"), target: self, action: #selector(showNotice))
        noticeButton.bezelStyle = .rounded
        noticeButton.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSStackView(views: [licenseButton, noticeButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 16
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            appIcon.topAnchor.constraint(equalTo: container.topAnchor, constant: 30),
            appIcon.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            nameLabel.topAnchor.constraint(equalTo: appIcon.bottomAnchor, constant: 12),
            nameLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            versionLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            versionLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            copyrightLabel.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 4),
            copyrightLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            githubButton.topAnchor.constraint(equalTo: copyrightLabel.bottomAnchor, constant: 16),
            githubButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            checkUpdateButton.topAnchor.constraint(
                equalTo: githubButton.bottomAnchor, constant: 12),
            checkUpdateButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            buttonRow.topAnchor.constraint(equalTo: checkUpdateButton.bottomAnchor, constant: 12),
            buttonRow.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            buttonRow.bottomAnchor.constraint(
                lessThanOrEqualTo: container.bottomAnchor, constant: -20),
        ])

        return container
    }

    // MARK: - Update Actions

    @objc private func checkForUpdates() {
        UpdateManager.shared.checkForUpdates()
    }

    @objc private func updateFrequencyChanged(_ sender: NSPopUpButton) {
        guard
            let frequency = sender.selectedItem?.representedObject as? UpdateManager.CheckFrequency
        else { return }
        UpdateManager.shared.checkFrequency = frequency
    }

    // MARK: - About Actions

    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/J-Liu/PathPane") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showLicense() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 350))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor

        let licenseText = """
            GNU AFFERO GENERAL PUBLIC LICENSE
            Version 3, 19 November 2007

            Copyright (C) 2007 Free Software Foundation, Inc.
            Copyright (C) 2026 Jia Liu

            This program is free software: you can redistribute it and/or modify
            it under the terms of the GNU Affero General Public License as published
            by the Free Software Foundation, either version 3 of the License, or
            (at your option) any later version.

            This program is distributed in the hope that it will be useful,
            but WITHOUT ANY WARRANTY; without even the implied warranty of
            MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
            GNU Affero General Public License for more details.

            Full license text:
            https://github.com/J-Liu/PathPane/blob/main/LICENSE
            """

        let attributedString = NSMutableAttributedString(
            string: licenseText,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.labelColor,
            ])

        let urlRange = (licenseText as NSString).range(
            of: "https://github.com/J-Liu/PathPane/blob/main/LICENSE")
        attributedString.addAttribute(
            .link, value: "https://github.com/J-Liu/PathPane/blob/main/LICENSE", range: urlRange)
        attributedString.addAttribute(.foregroundColor, value: NSColor.linkColor, range: urlRange)

        textView.textStorage?.setAttributedString(attributedString)
        textView.textContainerInset = NSSize(width: 8, height: 8)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 370))
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let alert = NSAlert()
        alert.messageText = L("settings.about.license")
        alert.accessoryView = scrollView
        alert.addButton(withTitle: L("OK"))
        activeSheetWindow = alert.window
        alert.beginSheetModal(for: window!) { [weak self] _ in
            self?.activeSheetWindow = nil
        }
    }

    @objc private func showNotice() {
        let notice = """
            PathPane - A native macOS file manager
            Copyright 2026 Jia Liu

            This product includes software developed by Jia Liu.

            The original PathPane project and its contributors must be credited
            in any redistribution or derivative work. This attribution notice must
            be retained in all copies or substantial portions of the software.
            """

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 13, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.string = notice
        textView.textContainerInset = NSSize(width: 8, height: 8)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 220))
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let alert = NSAlert()
        alert.messageText = L("settings.about.notice")
        alert.accessoryView = scrollView
        alert.addButton(withTitle: L("OK"))
        activeSheetWindow = alert.window
        alert.beginSheetModal(for: window!) { [weak self] _ in
            self?.activeSheetWindow = nil
        }
    }

    // MARK: - Key Handlers

    private func setupKeyHandlers() {
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            guard let self = self else { return event }

            // Check if settings window or its sheet is involved
            guard let settingsWindow = self.window else { return event }

            // Handle Esc
            if event.keyCode == 53 {
                // If sheet is active, close it
                if let sheet = self.activeSheetWindow {
                    settingsWindow.endSheet(sheet)
                    return nil
                }
                // Otherwise close settings window if it's visible
                if settingsWindow.isVisible {
                    settingsWindow.close()
                    return nil
                }
            }

            // Handle Cmd+Delete (keyCode 51 = backspace/delete)
            if event.modifierFlags.contains(.command) && event.keyCode == 51 {
                // Delete selected server if servers tab is active and table has selection
                if self.tabView.selectedTabViewItem?.identifier as? String == "servers" 
                    && !self.serversTableView.selectedRowIndexes.isEmpty {
                    self.deleteServer()
                    return nil
                }
            }

            // Handle Cmd+W
            if event.modifierFlags.contains(.command) && event.keyCode == 13 {
                // If sheet is active, close it
                if let sheet = self.activeSheetWindow {
                    settingsWindow.endSheet(sheet)
                    return nil
                }
                // Otherwise close settings window if it's visible
                if settingsWindow.isVisible {
                    settingsWindow.close()
                    return nil
                }
            }

            return event
        }
    }
}

// MARK: - NSWindowDelegate

extension SettingsWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Window is not released, just hidden
    }
}

// MARK: - NSTableViewDataSource

extension SettingsWindowController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        return ServerProfileManager.shared.profiles.count
    }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int)
        -> Any?
    {
        guard row < ServerProfileManager.shared.profiles.count else { return nil }
        let profile = ServerProfileManager.shared.profiles[row]

        switch tableColumn?.identifier.rawValue {
        case "name":
            return profile.name
        case "type":
            return profile.serverType.rawValue.uppercased()
        case "address":
            let port = profile.port ?? (profile.serverType == .sftp ? 22 : 445)
            return "\(profile.host):\(port)"
        case "status":
            let isDefault = profile.id == ServerProfileManager.shared.defaultProfileId
            return isDefault ? L("settings.servers.default") : ""
        default:
            return nil
        }
    }
}

// MARK: - NSTableViewDelegate

extension SettingsWindowController: NSTableViewDelegate {
    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtonStates()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        guard row < ServerProfileManager.shared.profiles.count else { return nil }
        let profile = ServerProfileManager.shared.profiles[row]

        let identifier = tableColumn?.identifier.rawValue ?? ""

        // Create a centered text field
        let textField = NSTextField()
        textField.isBezeled = false
        textField.drawsBackground = false
        textField.isEditable = false
        textField.isSelectable = false
        textField.alignment = .left
        textField.lineBreakMode = .byTruncatingTail
        textField.translatesAutoresizingMaskIntoConstraints = false

        switch identifier {
        case "name":
            textField.stringValue = profile.name
        case "type":
            textField.stringValue = profile.serverType.rawValue.uppercased()
        case "address":
            let port = profile.port ?? (profile.serverType == .sftp ? 22 : 445)
            textField.stringValue = "\(profile.host):\(port)"
        case "status":
            let isDefault = profile.id == ServerProfileManager.shared.defaultProfileId
            textField.stringValue = isDefault ? L("settings.servers.default") : ""
        default:
            return nil
        }

        // Create cell view with centered content
        let cellView = NSTableCellView()
        cellView.addSubview(textField)

        // Center vertically
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: 4),
            textField.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
        ])

        return cellView
    }
}

// MARK: - NSMenuDelegate

extension SettingsWindowController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let hasSelection =
            serversTableView.selectedRow >= 0
            && serversTableView.selectedRow < ServerProfileManager.shared.profiles.count
        let hasProfiles = !ServerProfileManager.shared.profiles.isEmpty

        // Update menu item states based on selection
        for item in menu.items {
            switch item.title {
            case L("settings.servers.new"):
                item.isEnabled = true
            case L("settings.servers.edit"), L("settings.servers.delete"),
                L("settings.servers.setdefault"):
                item.isEnabled = hasSelection
            case L("settings.servers.clearAll"):
                item.isEnabled = hasProfiles
            default:
                break
            }
        }
    }
}
