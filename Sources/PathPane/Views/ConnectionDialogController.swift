// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

// MARK: - Connection Dialog Controller

/// Dialog for creating/editing server connections
final class ConnectionDialogController: NSWindowController {
    
    // MARK: - Callbacks
    
    var onConnect: ((ServerProfile, String?) -> Void)?  // profile, password (if not saved)
    var onCancel: (() -> Void)?
    
    // MARK: - Properties
    
    private var profile: ServerProfile?
    private var isNewConnection: Bool = true
    
    // UI Elements
    private let nameField = NSTextField()
    private let typePopup = NSPopUpButton()
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let usernameField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let pathField = NSTextField()
    private let authTypePopup = NSPopUpButton()
    private let keyPopup = NSPopUpButton()
    private let savePasswordCheckbox = NSButton()
    private let connectButton = NSButton()
    private let cancelButton = NSButton()
    private let passwordContainer = NSStackView()
    
    // Available SSH keys
    private var sshKeys: [(name: String, path: String)] = []
    
    // MARK: - Initialization
    
    init(profile: ServerProfile? = nil) {
        self.profile = profile
        self.isNewConnection = profile == nil
        
        // Create window
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = isNewConnection ? "New Connection" : "Edit Connection"
        window.level = .floating
        
        super.init(window: window)
        
        setupView()
        loadSSHKeys()
        
        if let profile = profile {
            populateFields(from: profile)
        }
        
        updateKeyPopupVisibility()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    
    private func setupView() {
        guard let contentView = window?.contentView else { return }
        
        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.spacing = 12
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        
        // Configure controls
        configureControls()
        
        // Add form rows
        mainStack.addArrangedSubview(createFormRow(label: "Name:", view: nameField))
        mainStack.addArrangedSubview(createFormRow(label: "Type:", view: typePopup))
        mainStack.addArrangedSubview(createFormRow(label: "Host:", view: hostField))
        mainStack.addArrangedSubview(createFormRow(label: "Port:", view: portField))
        mainStack.addArrangedSubview(createFormRow(label: "Username:", view: usernameField))
        mainStack.addArrangedSubview(createFormRow(label: "Auth:", view: authTypePopup))
        
        // Password/Key container
        passwordContainer.orientation = .horizontal
        passwordContainer.spacing = 8
        passwordContainer.translatesAutoresizingMaskIntoConstraints = false
        passwordContainer.addArrangedSubview(passwordField)
        passwordContainer.addArrangedSubview(keyPopup)
        
        let passwordRow = createFormRow(label: "Password:", view: passwordContainer)
        mainStack.addArrangedSubview(passwordRow)
        
        mainStack.addArrangedSubview(createFormRow(label: "Path:", view: pathField))
        mainStack.addArrangedSubview(createFormRow(label: "", view: savePasswordCheckbox))
        
        // Buttons
        let buttonStack = NSStackView()
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .right
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        
        cancelButton.title = "Cancel"
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        
        connectButton.title = isNewConnection ? "Connect" : "Save"
        connectButton.bezelStyle = .rounded
        connectButton.target = self
        connectButton.action = #selector(connectClicked)
        connectButton.keyEquivalent = "\r"
        
        buttonStack.addArrangedSubview(cancelButton)
        buttonStack.addArrangedSubview(connectButton)
        
        mainStack.addArrangedSubview(buttonStack)
        
        contentView.addSubview(mainStack)
        
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            mainStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            
            passwordField.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            keyPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 200)
        ])
    }
    
    private func createFormRow(label: String, view: NSView) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        
        let labelField: NSView
        if label.isEmpty {
            labelField = NSView()
        } else {
            let textField = NSTextField(labelWithString: label)
            textField.alignment = .right
            textField.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                textField.widthAnchor.constraint(equalToConstant: 80)
            ])
            labelField = textField
        }
        
        row.addArrangedSubview(labelField)
        row.addArrangedSubview(view)
        
        return row
    }
    
    private func configureControls() {
        // Type popup
        typePopup.addItems(withTitles: ["SFTP", "SMB"])
        typePopup.target = self
        typePopup.action = #selector(typeChanged)
        
        // Auth type popup
        authTypePopup.addItems(withTitles: ["Password", "SSH Key"])
        authTypePopup.target = self
        authTypePopup.action = #selector(authTypeChanged)
        
        // Key popup
        keyPopup.isEnabled = false
        
        // Port field
        portField.placeholderString = "Auto"
        
        // Path field
        pathField.placeholderString = "/ (root)"
        
        // Save password checkbox
        savePasswordCheckbox.setButtonType(.switch)
        savePasswordCheckbox.title = "Save password in Keychain"
        savePasswordCheckbox.state = .on
        
        // Name field
        nameField.placeholderString = "My Server"
    }
    
    private func loadSSHKeys() {
        let sshDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh")
        var keys: [(name: String, path: String)] = []
        
        if let contents = try? FileManager.default.contentsOfDirectory(at: sshDir, includingPropertiesForKeys: nil) {
            for url in contents {
                let name = url.lastPathComponent
                // Skip public keys and known_hosts
                if !name.hasSuffix(".pub") && !name.hasPrefix("known_") && !name.hasPrefix("config") {
                    keys.append((name: name, path: url.path))
                }
            }
        }
        
        sshKeys = keys
        keyPopup.removeAllItems()
        
        if keys.isEmpty {
            keyPopup.addItem(withTitle: "No SSH keys found")
            keyPopup.isEnabled = false
        } else {
            for key in keys {
                keyPopup.addItem(withTitle: key.name)
            }
            keyPopup.isEnabled = true
        }
    }
    
    private func populateFields(from profile: ServerProfile) {
        nameField.stringValue = profile.name
        typePopup.selectItem(at: profile.serverType == .sftp ? 0 : 1)
        hostField.stringValue = profile.host
        portField.stringValue = profile.port.map(String.init) ?? ""
        usernameField.stringValue = profile.username ?? ""
        pathField.stringValue = profile.defaultPath ?? ""
        authTypePopup.selectItem(at: profile.authType == .password ? 0 : 1)
        savePasswordCheckbox.state = profile.savePassword ? .on : .off
        
        // Load saved password from keychain if available
        if profile.savePassword {
            if let cred = CredentialStore.shared.loadCredential(
                server: profile.credentialKey,
                username: profile.username
            ) {
                passwordField.stringValue = cred.password
            }
        }
        
        // Select key if applicable
        if let keyId = profile.keyId {
            if let index = sshKeys.firstIndex(where: { $0.name == keyId }) {
                keyPopup.selectItem(at: index)
            }
        }
    }
    
    private func updateKeyPopupVisibility() {
        let isKeyAuth = authTypePopup.indexOfSelectedItem == 1
        passwordField.isHidden = isKeyAuth
        keyPopup.isHidden = !isKeyAuth
    }
    
    // MARK: - Actions
    
    @objc private func typeChanged() {
        // Update default port
        if portField.stringValue.isEmpty {
            portField.placeholderString = typePopup.indexOfSelectedItem == 0 ? "22" : "445"
        }
    }
    
    @objc private func authTypeChanged() {
        updateKeyPopupVisibility()
    }
    
    @objc private func cancelClicked() {
        close()
        onCancel?()
    }
    
    @objc private func connectClicked() {
        // Validate fields
        guard !hostField.stringValue.isEmpty else {
            showAlert(title: "Missing Host", message: "Please enter a server address.")
            return
        }
        
        let authType: AuthType = authTypePopup.indexOfSelectedItem == 0 ? .password : .sshKey
        
        if authType == .password && passwordField.stringValue.isEmpty {
            showAlert(title: "Missing Password", message: "Please enter a password.")
            return
        }
        
        // Create or update profile
        let profileId = profile?.id ?? UUID()
        let serverType: ServerType = typePopup.indexOfSelectedItem == 0 ? .sftp : .smb
        let port = portField.stringValue.isEmpty ? nil : Int(portField.stringValue)
        let savePassword = savePasswordCheckbox.state == .on
        
        let newProfile = ServerProfile(
            id: profileId,
            name: nameField.stringValue.isEmpty ? hostField.stringValue : nameField.stringValue,
            serverType: serverType,
            host: hostField.stringValue,
            port: port ?? (serverType == .sftp ? 22 : 445),
            username: usernameField.stringValue.isEmpty ? nil : usernameField.stringValue,
            defaultPath: pathField.stringValue.isEmpty ? nil : pathField.stringValue,
            authType: authType,
            keyId: authType == .sshKey ? sshKeys[safe: keyPopup.indexOfSelectedItem]?.name : nil,
            savePassword: savePassword
        )
        
        // Save to profile manager
        if isNewConnection {
            ServerProfileManager.shared.addProfile(newProfile)
        } else {
            ServerProfileManager.shared.updateProfile(newProfile)
        }
        
        // Save password to keychain if requested
        if authType == .password && savePassword {
            CredentialStore.shared.saveCredential(
                server: newProfile.credentialKey,
                username: newProfile.username ?? "",
                password: passwordField.stringValue
            )
        }
        
        close()
        
        // Return password if not saving
        let password = savePassword ? nil : passwordField.stringValue
        onConnect?(newProfile, password)
    }
    
    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window!)
    }
    
    // MARK: - Window Delegate
    
    func windowWillClose(_ notification: Notification) {
        NSApp.stopModal()
    }
}

// MARK: - Array Extension

private extension Array {
    subscript(safe index: Int) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}