// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Server Menu Handler

@MainActor
final class ServerMenuHandler: NSObject {
    var onConnect: ((ServerProfile?) -> Void)?
    var onOpenConnectionDialog: (() -> Void)?
    
    func createMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        
        let profiles = ServerProfileManager.shared.profiles
        let defaultId = ServerProfileManager.shared.defaultProfileId
        
        if profiles.isEmpty {
            let item = NSMenuItem(title: "No servers configured", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            for profile in profiles {
                let item = NSMenuItem(
                    title: profile.displayName,
                    action: #selector(selectServer(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = profile
                item.state = profile.id == defaultId ? .on : .off
                menu.addItem(item)
            }
            
            menu.addItem(NSMenuItem.separator())
            
            let defaultItem = NSMenuItem(
                title: "Connect to Default",
                action: #selector(connectToDefault),
                keyEquivalent: "k"
            )
            defaultItem.keyEquivalentModifierMask = [.shift, .command]
            defaultItem.target = self
            defaultItem.isEnabled = ServerProfileManager.shared.defaultProfile != nil
            menu.addItem(defaultItem)
        }
        
        // Disconnect
        let disconnectItem = NSMenuItem(
            title: "Disconnect",
            action: #selector(MainWindowController.disconnectRemoteConnection),
            keyEquivalent: "e"
        )
        disconnectItem.target = nil  // First responder
        menu.addItem(disconnectItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let newItem = NSMenuItem(
            title: "New Connection...",
            action: #selector(openNewConnection),
            keyEquivalent: "k"
        )
        newItem.keyEquivalentModifierMask = .command
        newItem.target = self
        menu.addItem(newItem)
        
        return menu
    }
    
    @objc func selectServer(_ sender: NSMenuItem) {
        guard let profile = sender.representedObject as? ServerProfile else { return }
        ServerProfileManager.shared.setDefaultProfile(profile)
    }
    
    @objc func connectToDefault() {
        onConnect?(ServerProfileManager.shared.defaultProfile)
    }
    
    @objc func openNewConnection() {
        onOpenConnectionDialog?()
    }
}

// MARK: - Connection Button View

/// A button with dropdown menu for server connections
/// Displays in the window title bar
final class ConnectionButtonView: NSView {
    
    // MARK: - Properties
    
    var onConnect: ((ServerProfile?) -> Void)?
    var onOpenConnectionDialog: (() -> Void)?
    
    private let mainButton = NSButton()
    private let dropdownButton = NSButton()
    private let stackView = NSStackView()
    
    // MARK: - Initialization
    
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 90, height: 24))
        setupView()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    
    private func setupView() {
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 0
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        
        mainButton.title = "Connect"
        mainButton.bezelStyle = .rounded
        mainButton.target = self
        mainButton.action = #selector(mainButtonClicked)
        mainButton.translatesAutoresizingMaskIntoConstraints = false
        
        dropdownButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Server menu")
        dropdownButton.imagePosition = .imageOnly
        dropdownButton.bezelStyle = .rounded
        dropdownButton.target = self
        dropdownButton.action = #selector(showServerMenu)
        dropdownButton.translatesAutoresizingMaskIntoConstraints = false
        
        stackView.addArrangedSubview(mainButton)
        stackView.addArrangedSubview(dropdownButton)
        
        NSLayoutConstraint.activate([
            mainButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 65),
            dropdownButton.widthAnchor.constraint(equalToConstant: 24),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    
    // MARK: - Actions
    
    @objc private func mainButtonClicked() {
        // Open connection dialog in connect mode
        onOpenConnectionDialog?()
    }
    
    @objc private func showServerMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        
        let profiles = ServerProfileManager.shared.profiles
        let defaultId = ServerProfileManager.shared.defaultProfileId
        
        if profiles.isEmpty {
            let item = NSMenuItem(title: "No servers configured", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            for profile in profiles {
                let item = NSMenuItem(
                    title: profile.displayName,
                    action: #selector(serverMenuItemClicked(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = profile
                item.state = profile.id == defaultId ? .on : .off
                menu.addItem(item)
            }
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // Connect to Default
        let defaultItem = NSMenuItem(
            title: "Connect to Default",
            action: #selector(connectToDefault),
            keyEquivalent: "k"
        )
        defaultItem.keyEquivalentModifierMask = [.shift, .command]
        defaultItem.target = self
        defaultItem.isEnabled = ServerProfileManager.shared.defaultProfile != nil
        menu.addItem(defaultItem)
        
        // Disconnect
        let disconnectItem = NSMenuItem(
            title: "Disconnect",
            action: #selector(MainWindowController.disconnectRemoteConnection),
            keyEquivalent: "e"
        )
        disconnectItem.target = nil  // First responder
        menu.addItem(disconnectItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let newItem = NSMenuItem(
            title: "New Connection...",
            action: #selector(openNewConnection),
            keyEquivalent: "k"
        )
        newItem.keyEquivalentModifierMask = .command
        newItem.target = self
        menu.addItem(newItem)
        
        let location = NSPoint(x: 0, y: dropdownButton.bounds.height + 4)
        menu.popUp(positioning: nil, at: location, in: dropdownButton)
    }
    
    @objc private func serverMenuItemClicked(_ sender: NSMenuItem) {
        guard let profile = sender.representedObject as? ServerProfile else { return }
        ServerProfileManager.shared.setDefaultProfile(profile)
    }
    
    @objc private func openNewConnection() {
        onOpenConnectionDialog?()
    }
    
    @objc private func connectToDefault() {
        onConnect?(ServerProfileManager.shared.defaultProfile)
    }
    
    // MARK: - Layout
    
    override var intrinsicContentSize: NSSize {
        return NSSize(width: 90, height: 24)
    }
}

// MARK: - Connection Button Controller

/// Titlebar accessory controller for the connection button
final class ConnectionButtonController: NSTitlebarAccessoryViewController {
    
    // MARK: - Properties
    
    var onConnect: ((ServerProfile?) -> Void)?
    var onOpenConnectionDialog: (() -> Void)?
    
    private var buttonView: ConnectionButtonView!
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        buttonView = ConnectionButtonView()
        buttonView.onConnect = { [weak self] profile in
            self?.onConnect?(profile)
        }
        buttonView.onOpenConnectionDialog = { [weak self] in
            self?.onOpenConnectionDialog?()
        }
        
        view.addSubview(buttonView)
        
        NSLayoutConstraint.activate([
            buttonView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            buttonView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            buttonView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        
        // Prevent the view from taking up full height
        layoutAttribute = .left
    }
}