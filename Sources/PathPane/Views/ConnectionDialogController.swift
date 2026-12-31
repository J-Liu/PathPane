// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit
import SMBClient

// MARK: - Dialog Mode

enum ConnectionDialogMode {
    case save      // Settings: save configuration only
    case connect   // Toolbar: save and connect
}

class ConnectionDialogWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        if let parent = sheetParent {
            parent.endSheet(self, returnCode: .cancel)
        } else {
            close()
        }
    }
    
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Handle Cmd+W to close
        if event.modifierFlags.contains(.command) && event.keyCode == 13 {
            if let parent = sheetParent {
                parent.endSheet(self, returnCode: .cancel)
            } else {
                close()
            }
            return true
        }
        
        // Let standard editing shortcuts (Cmd+C/V/X/A/Z) pass to the first responder
        if event.modifierFlags.contains(.command) {
            let keyChar = event.charactersIgnoringModifiers?.lowercased()
            if let responder = firstResponder {
                switch keyChar {
                case "c":
                    if responder.responds(to: NSSelectorFromString("copy:")) {
                        responder.tryToPerform(NSSelectorFromString("copy:"), with: nil)
                        return true
                    }
                case "v":
                    if responder.responds(to: NSSelectorFromString("paste:")) {
                        responder.tryToPerform(NSSelectorFromString("paste:"), with: nil)
                        return true
                    }
                case "x":
                    if responder.responds(to: NSSelectorFromString("cut:")) {
                        responder.tryToPerform(NSSelectorFromString("cut:"), with: nil)
                        return true
                    }
                case "a":
                    if responder.responds(to: NSSelectorFromString("selectAll:")) {
                        responder.tryToPerform(NSSelectorFromString("selectAll:"), with: nil)
                        return true
                    }
                case "z":
                    if event.modifierFlags.contains(.shift) {
                        if responder.responds(to: NSSelectorFromString("redo:")) {
                            responder.tryToPerform(NSSelectorFromString("redo:"), with: nil)
                            return true
                        }
                    } else {
                        if responder.responds(to: NSSelectorFromString("undo:")) {
                            responder.tryToPerform(NSSelectorFromString("undo:"), with: nil)
                            return true
                        }
                    }
                default:
                    break
                }
            }
        }
        
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class ConnectionDialogController: NSWindowController {
    
    var onConnect: ((ServerProfile, String?) -> Void)?
    var onCancel: (() -> Void)?
    
    private var mode: ConnectionDialogMode = .save
    private var editingProfileId: UUID?
    private var selectedKeyPath: String?
    private var keyMonitor: Any?
    private var keyViews: [NSView] = []
    
    private lazy var sftpButton: NSButton = {
        let btn = NSButton(radioButtonWithTitle: "SFTP", target: self, action: #selector(typeChanged(_:)))
        btn.refusesFirstResponder = false
        return btn
    }()
    
    private lazy var smbButton: NSButton = {
        let btn = NSButton(radioButtonWithTitle: "SMB", target: self, action: #selector(typeChanged(_:)))
        btn.refusesFirstResponder = false
        return btn
    }()
    
    private lazy var ftpButton: NSButton = {
        let btn = NSButton(radioButtonWithTitle: "FTP", target: self, action: #selector(typeChanged(_:)))
        btn.refusesFirstResponder = false
        return btn
    }()
    
    private lazy var passwordButton: NSButton = {
        let btn = NSButton(radioButtonWithTitle: "Password", target: self, action: #selector(authChanged(_:)))
        btn.refusesFirstResponder = false
        return btn
    }()
    
    private lazy var sshKeyButton: NSButton = {
        let btn = NSButton(radioButtonWithTitle: "SSH Key", target: self, action: #selector(authChanged(_:)))
        btn.refusesFirstResponder = false
        return btn
    }()
    
    private let nameField = NSTextField()
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let usernameField = NSTextField()
    private let passwordSecureField = NSSecureTextField()
    private let passwordVisibleField = NSTextField()
    private var isPasswordVisible = false
    private let keyPathField = NSTextField()
    private let chooseKeyButton = NSButton()
    private let savePasswordCheckbox = NSButton()
    private let pathField = NSTextField()
    private let pathLabel = NSTextField(labelWithString: "Path (Optional):")
    private let browseButton = NSButton()
    private let rememberShareCheckbox = NSButton()
    
    private var cancelButton: NSButton!
    private var testButton: NSButton!
    private var saveButton: NSButton!
    
    private var passwordLabel: NSTextField!
    private var passwordFieldView: NSView!
    private var showPasswordButton: NSButton!
    private var keyLabel: NSTextField!
    private var keyRowView: NSView!
    private var savePasswordView: NSView!
    
    init(mode: ConnectionDialogMode = .save) {
        self.mode = mode
        let window = ConnectionDialogWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = mode == .connect ? "Connect to Server" : "New Connection"
        window.center()
        super.init(window: window)
        
        setupView()
        sftpButton.state = .on
        passwordButton.state = .on
        savePasswordCheckbox.state = .on
        updateAuthVisibility()
        updateKeyTypeAvailability()
        setupKeyMonitor()
        updateButtonForMode()
    }
    
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    
    /// Load an existing profile for editing
    func loadProfile(_ profile: ServerProfile) {
        editingProfileId = profile.id
        
        nameField.stringValue = profile.name
        hostField.stringValue = profile.host
        let defaultPort: Int
        switch profile.serverType {
        case .sftp: defaultPort = 22
        case .smb: defaultPort = 445
        case .ftp: defaultPort = 21
        }
        portField.stringValue = "\(profile.port ?? defaultPort)"
        usernameField.stringValue = profile.username ?? ""
        
        // Set default path and placeholder based on server type
        if let path = profile.defaultPath {
            pathField.stringValue = path
        } else {
            switch profile.serverType {
            case .sftp: pathField.stringValue = "~"
            case .smb, .ftp: pathField.stringValue = ""
            }
        }
        
        // Set placeholder based on server type
        switch profile.serverType {
        case .sftp: 
            pathField.placeholderString = "Optional, leave empty for home"
            browseButton.isHidden = true
            rememberShareCheckbox.isHidden = true
        case .smb: 
            pathField.placeholderString = "Select share or leave empty"
            browseButton.isHidden = false
            rememberShareCheckbox.isHidden = false
        case .ftp: 
            pathField.placeholderString = "Optional, leave empty for root"
            browseButton.isHidden = true
            rememberShareCheckbox.isHidden = true
        }
        
        // Set type
        switch profile.serverType {
        case .sftp: sftpButton.state = .on
        case .smb: smbButton.state = .on
        case .ftp: ftpButton.state = .on
        }
        
        // Set auth type
        if profile.authType == .sshKey {
            sshKeyButton.state = .on
            selectedKeyPath = profile.keyId
            keyPathField.stringValue = URL(fileURLWithPath: profile.keyId ?? "").lastPathComponent
        } else {
            passwordButton.state = .on
            
            // Load saved password from Keychain with Touch ID authentication
            if profile.savePassword {
                let serverKey = profile.credentialKey
                if let username = profile.username {
                    // Try unprotected first (for legacy credentials)
                    if let cred = CredentialStore.shared.loadCredentialUnprotected(server: serverKey, username: username) {
                        passwordSecureField.stringValue = cred.password
                        passwordVisibleField.stringValue = cred.password
                    } else {
                        // Try with Touch ID authentication
                        CredentialStore.shared.loadCredentialAsync(server: serverKey, username: username) { [weak self] result in
                            guard let self = self, let cred = result else { return }
                            self.passwordSecureField.stringValue = cred.password
                            self.passwordVisibleField.stringValue = cred.password
                        }
                    }
                }
            }
        }
        
        savePasswordCheckbox.state = profile.savePassword ? .on : .off
        
        updateKeyTypeAvailability()
        updateAuthVisibility()
        
        // Update window title
        window?.title = "Edit Connection"
    }
    
    private func setupView() {
        guard let contentView = window?.contentView else { return }
        
        let padding: CGFloat = 20
        let rowHeight: CGFloat = 24
        let labelWidth: CGFloat = 80
        let inputWidth: CGFloat = 300
        let controlHeight: CGFloat = 20
        var y = contentView.bounds.height - padding
        
        // Name
        nameField.placeholderString = "My Server"
        nameField.bezelStyle = .roundedBezel
        nameField.isBezeled = true
        nameField.drawsBackground = true
        y = addRow(contentView, label: "Name:", view: nameField, y: y)
        keyViews.append(nameField)
        
        // Type
        let typeLabel = NSTextField(labelWithString: "Type:")
        typeLabel.alignment = .right
        typeLabel.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        contentView.addSubview(typeLabel)
        
        sftpButton.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: 70, height: controlHeight)
        contentView.addSubview(sftpButton)
        keyViews.append(sftpButton)
        
        smbButton.frame = NSRect(x: padding + labelWidth + 94, y: y - rowHeight + 2, width: 70, height: controlHeight)
        contentView.addSubview(smbButton)
        keyViews.append(smbButton)
        
        ftpButton.frame = NSRect(x: padding + labelWidth + 176, y: y - rowHeight + 2, width: 70, height: controlHeight)
        contentView.addSubview(ftpButton)
        keyViews.append(ftpButton)
        y -= rowHeight + 10
        
        // Host
        hostField.placeholderString = "192.168.1.1"
        hostField.bezelStyle = .roundedBezel
        hostField.isBezeled = true
        hostField.drawsBackground = true
        y = addRow(contentView, label: "Host:", view: hostField, y: y)
        keyViews.append(hostField)
        
        // Port
        portField.placeholderString = "22"
        portField.stringValue = "22"
        portField.bezelStyle = .roundedBezel
        portField.isBezeled = true
        portField.drawsBackground = true
        y = addRow(contentView, label: "Port:", view: portField, y: y, inputWidth: 100)
        keyViews.append(portField)
        
        // Username
        usernameField.placeholderString = "username"
        usernameField.bezelStyle = .roundedBezel
        usernameField.isBezeled = true
        usernameField.drawsBackground = true
        y = addRow(contentView, label: "Username:", view: usernameField, y: y)
        keyViews.append(usernameField)
        
        // Auth
        let authLabel = NSTextField(labelWithString: "Auth:")
        authLabel.alignment = .right
        authLabel.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        contentView.addSubview(authLabel)
        
        passwordButton.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: 90, height: controlHeight)
        contentView.addSubview(passwordButton)
        keyViews.append(passwordButton)
        
        sshKeyButton.frame = NSRect(x: padding + labelWidth + 114, y: y - rowHeight + 2, width: 90, height: controlHeight)
        contentView.addSubview(sshKeyButton)
        keyViews.append(sshKeyButton)
        y -= rowHeight + 10
        
        // Password row (dynamic)
        passwordLabel = NSTextField(labelWithString: "Password:")
        passwordLabel.alignment = .right
        contentView.addSubview(passwordLabel)
        
        passwordFieldView = NSView()
        
        // Secure password field
        passwordSecureField.placeholderString = "Password"
        passwordSecureField.bezelStyle = .roundedBezel
        passwordSecureField.isBezeled = true
        passwordSecureField.drawsBackground = true
        passwordSecureField.frame = NSRect(x: 0, y: 0, width: inputWidth - 32, height: controlHeight)
        passwordFieldView.addSubview(passwordSecureField)
        
        // Visible password field (hidden by default)
        passwordVisibleField.placeholderString = "Password"
        passwordVisibleField.bezelStyle = .roundedBezel
        passwordVisibleField.isBezeled = true
        passwordVisibleField.drawsBackground = true
        passwordVisibleField.frame = NSRect(x: 0, y: 0, width: inputWidth - 32, height: controlHeight)
        passwordVisibleField.isHidden = true
        passwordFieldView.addSubview(passwordVisibleField)
        
        // Show/hide password button (eye icon)
        showPasswordButton = NSButton()
        showPasswordButton.bezelStyle = .inline
        showPasswordButton.isBordered = false
        showPasswordButton.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "Show Password")
        showPasswordButton.imagePosition = .imageOnly
        showPasswordButton.target = self
        showPasswordButton.action = #selector(togglePasswordVisibility)
        showPasswordButton.refusesFirstResponder = false
        showPasswordButton.frame = NSRect(x: inputWidth - 28, y: 2, width: 24, height: controlHeight - 4)
        passwordFieldView.addSubview(showPasswordButton)
        
        contentView.addSubview(passwordFieldView)
        keyViews.append(passwordSecureField)
        keyViews.append(passwordVisibleField)
        
        // Save Password (dynamic)
        savePasswordView = NSView()
        savePasswordCheckbox.setButtonType(.switch)
        savePasswordCheckbox.title = "Save Password in Keychain"
        savePasswordCheckbox.state = .on
        savePasswordCheckbox.refusesFirstResponder = false
        savePasswordCheckbox.frame = NSRect(x: 0, y: 0, width: 200, height: controlHeight)
        savePasswordView.addSubview(savePasswordCheckbox)
        contentView.addSubview(savePasswordView)
        keyViews.append(savePasswordCheckbox)
        
        // SSH Key row (dynamic)
        keyLabel = NSTextField(labelWithString: "SSH Key:")
        keyLabel.alignment = .right
        contentView.addSubview(keyLabel)
        
        keyRowView = NSView()
        keyPathField.placeholderString = "Select SSH key file..."
        keyPathField.bezelStyle = .roundedBezel
        keyPathField.isBezeled = true
        keyPathField.drawsBackground = true
        keyPathField.isEditable = true
        keyPathField.refusesFirstResponder = false
        keyPathField.frame = NSRect(x: 0, y: 0, width: inputWidth - 92, height: controlHeight)
        keyRowView.addSubview(keyPathField)
        
        chooseKeyButton.title = "Choose..."
        chooseKeyButton.bezelStyle = .rounded
        chooseKeyButton.target = self
        chooseKeyButton.action = #selector(chooseKey)
        chooseKeyButton.refusesFirstResponder = false
        chooseKeyButton.frame = NSRect(x: inputWidth - 80, y: 0, width: 80, height: controlHeight)
        keyRowView.addSubview(chooseKeyButton)
        contentView.addSubview(keyRowView)
        keyViews.append(keyPathField)
        keyViews.append(chooseKeyButton)
        
        // Path
        pathLabel.alignment = .right
        contentView.addSubview(pathLabel)
        pathField.placeholderString = "Optional, leave empty for home"
        pathField.stringValue = "~"  // Default for SFTP
        pathField.bezelStyle = .roundedBezel
        pathField.isBezeled = true
        pathField.drawsBackground = true
        pathField.refusesFirstResponder = false
        contentView.addSubview(pathField)
        keyViews.append(pathField)
        
        // Browse button (for SMB)
        browseButton.title = "Browse"
        browseButton.bezelStyle = .rounded
        browseButton.target = self
        browseButton.action = #selector(browseShares)
        browseButton.refusesFirstResponder = false
        browseButton.isHidden = true  // Only visible for SMB
        contentView.addSubview(browseButton)
        keyViews.append(browseButton)
        
        // Remember share checkbox (for SMB)
        rememberShareCheckbox.setButtonType(.switch)
        rememberShareCheckbox.title = "Remember this share"
        rememberShareCheckbox.refusesFirstResponder = false
        rememberShareCheckbox.isHidden = true  // Only visible for SMB
        contentView.addSubview(rememberShareCheckbox)
        keyViews.append(rememberShareCheckbox)
        
        // Buttons
        cancelButton = NSButton()
        cancelButton.title = "Cancel"
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        cancelButton.refusesFirstResponder = false
        contentView.addSubview(cancelButton)
        keyViews.append(cancelButton)
        
        testButton = NSButton()
        testButton.title = "Test"
        testButton.bezelStyle = .rounded
        testButton.target = self
        testButton.action = #selector(testClicked)
        testButton.refusesFirstResponder = false
        contentView.addSubview(testButton)
        keyViews.append(testButton)
        
        saveButton = NSButton()
        saveButton.title = "Save"
        saveButton.bezelStyle = .rounded
        saveButton.target = self
        saveButton.action = #selector(saveClicked)
        saveButton.refusesFirstResponder = false
        saveButton.keyEquivalent = "\r"
        contentView.addSubview(saveButton)
        keyViews.append(saveButton)

        window?.initialFirstResponder = nameField
        relayout()
    }
    
    private func updateButtonForMode() {
        testButton.title = "Test"
        switch mode {
        case .connect:
            saveButton.title = "Connect"
        case .save:
            saveButton.title = "Save"
        }
    }
    
    private func addRow(_ contentView: NSView, label: String, view: NSView, y: CGFloat, inputWidth: CGFloat = 300) -> CGFloat {
        let padding: CGFloat = 20
        let rowHeight: CGFloat = 24
        let labelWidth: CGFloat = 80
        let controlHeight: CGFloat = 20
        
        let labelView = NSTextField(labelWithString: label)
        labelView.alignment = .right
        labelView.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        contentView.addSubview(labelView)
        
        view.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: inputWidth, height: controlHeight)
        contentView.addSubview(view)
        
        return y - rowHeight - 10
    }
    
    private func relayout() {
        guard let contentView = window?.contentView else { return }
        
        let padding: CGFloat = 20
        let rowHeight: CGFloat = 24
        let labelWidth: CGFloat = 80
        let inputWidth: CGFloat = 300
        let controlHeight: CGFloat = 20
        
        var y = contentView.bounds.height - padding
        
        // Name, Type, Host, Port, Username, Auth (6 rows)
        y -= (rowHeight + 10) * 6
        
        let isKeyAuth = sshKeyButton.state == .on
        
        // Password row - always visible, enabled/disabled based on auth
        passwordLabel.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        passwordLabel.isHidden = false
        passwordFieldView.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: inputWidth, height: controlHeight)
        passwordFieldView.isHidden = false
        passwordSecureField.isEnabled = !isKeyAuth
        passwordVisibleField.isEnabled = !isKeyAuth
        passwordSecureField.textColor = isKeyAuth ? .disabledControlTextColor : .controlTextColor
        passwordVisibleField.textColor = isKeyAuth ? .disabledControlTextColor : .controlTextColor
        showPasswordButton.isEnabled = !isKeyAuth
        y -= rowHeight + 10
        
        // Save Password - always visible, enabled/disabled based on auth
        savePasswordView.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: 200, height: controlHeight)
        savePasswordView.isHidden = false
        savePasswordCheckbox.isEnabled = !isKeyAuth
        savePasswordCheckbox.contentTintColor = isKeyAuth ? .disabledControlTextColor : .controlTextColor
        y -= rowHeight + 10
        
        // SSH Key row - always visible, enabled/disabled based on auth
        keyLabel.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        keyLabel.isHidden = false
        keyRowView.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: inputWidth, height: controlHeight)
        keyRowView.isHidden = false
        keyPathField.isEnabled = isKeyAuth
        keyPathField.textColor = isKeyAuth ? .controlTextColor : .disabledControlTextColor
        chooseKeyButton.isEnabled = isKeyAuth
        chooseKeyButton.contentTintColor = isKeyAuth ? .controlAccentColor : .disabledControlTextColor
        y -= rowHeight + 10
        
        // Path
        pathLabel.frame = NSRect(x: padding, y: y - rowHeight + 2, width: labelWidth, height: controlHeight)
        
        let browseWidth: CGFloat = browseButton.isHidden ? 0 : 80
        let browseSpacing: CGFloat = browseButton.isHidden ? 0 : 8
        pathField.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: inputWidth - browseWidth - browseSpacing, height: controlHeight)
        browseButton.frame = NSRect(x: padding + labelWidth + 12 + inputWidth - browseWidth, y: y - rowHeight + 2, width: browseWidth, height: controlHeight)
        y -= rowHeight + 10
        
        // Remember share checkbox (only for SMB)
        if !rememberShareCheckbox.isHidden {
            rememberShareCheckbox.frame = NSRect(x: padding + labelWidth + 12, y: y - rowHeight + 2, width: 200, height: controlHeight)
            y -= rowHeight + 10
        }
        
        // Buttons
        cancelButton.frame = NSRect(x: padding + labelWidth + 12 + inputWidth - 260, y: y - rowHeight + 2, width: 80, height: controlHeight)
        testButton.frame = NSRect(x: padding + labelWidth + 12 + inputWidth - 170, y: y - rowHeight + 2, width: 80, height: controlHeight)
        saveButton.frame = NSRect(x: padding + labelWidth + 12 + inputWidth - 80, y: y - rowHeight + 2, width: 80, height: controlHeight)
    }
    
    private func setupKeyMonitor() {
        let controller = self
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = controller.window, window.isKeyWindow else { return event }
            
            // Let standard editing shortcuts pass through to the responder chain
            if event.modifierFlags.contains(.command) {
                let keyChar = event.charactersIgnoringModifiers?.lowercased()
                if keyChar == "c" || keyChar == "v" || keyChar == "x" || keyChar == "a" || keyChar == "z" {
                    // Let the standard responder chain handle these
                    return event
                }
            }
            
            if event.keyCode == 48 { // Tab
                // Get enabled and visible views only
                let enabledViews = controller.keyViews.filter { view in
                    guard !view.isHidden else { return false }
                    if let control = view as? NSControl {
                        return control.isEnabled
                    }
                    return true
                }
                
                var currentResponder = window.firstResponder as? NSView
                if let textView = currentResponder as? NSTextView {
                    currentResponder = textView.superview?.superview as? NSTextField
                }
                
                if let current = currentResponder, let idx = enabledViews.firstIndex(of: current) {
                    let nextIdx = event.modifierFlags.contains(.shift)
                        ? (idx - 1 + enabledViews.count) % enabledViews.count
                        : (idx + 1) % enabledViews.count
                    window.makeFirstResponder(enabledViews[nextIdx])
                    return nil
                } else if let first = enabledViews.first {
                    window.makeFirstResponder(first)
                    return nil
                }
            }
            
            if event.keyCode == 36 { // Enter
                if let focusedButton = window.firstResponder as? NSButton {
                    focusedButton.performClick(nil)
                    return nil
                }
            }
            
            return event
        }
    }
    
    @objc func typeChanged(_ sender: NSButton) {
        if sender == sftpButton {
            portField.stringValue = "22"
            pathField.stringValue = "~"
            pathField.placeholderString = "Optional, leave empty for home"
            browseButton.isHidden = true
            rememberShareCheckbox.isHidden = true
        } else if sender == smbButton {
            portField.stringValue = "445"
            pathField.stringValue = ""
            pathField.placeholderString = "Select share or leave empty"
            browseButton.isHidden = false
            rememberShareCheckbox.isHidden = false
        } else if sender == ftpButton {
            portField.stringValue = "21"
            pathField.stringValue = ""
            pathField.placeholderString = "Optional, leave empty for root"
            browseButton.isHidden = true
            rememberShareCheckbox.isHidden = true
        }
        updateKeyTypeAvailability()
        relayout()
    }
    
    @objc private func browseShares() {
        // Validate host and credentials first
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else {
            ErrorHandler.shared.showError(title: "Error", message: "Please enter a server address.")
            return
        }
        
        let username = usernameField.stringValue.isEmpty ? nil : usernameField.stringValue
        let password = isPasswordVisible ? passwordVisibleField.stringValue : passwordSecureField.stringValue
        let passwordToUse = password.isEmpty ? nil : password
        
        // Show loading indicator
        browseButton.title = "Loading..."
        browseButton.isEnabled = false
        
        Task {
            do {
                // Create a temporary SMB client to list shares
                let client = SMBClient(host: host)
                try await client.login(username: username, password: passwordToUse)
                let shares = try await client.listShares()
                try? await client.logoff()
                
                await MainActor.run {
                    self.browseButton.title = "Browse"
                    self.browseButton.isEnabled = true
                    self.showShareSelectionMenu(shares: shares)
                }
            } catch {
                await MainActor.run {
                    self.browseButton.title = "Browse"
                    self.browseButton.isEnabled = true
                    ErrorHandler.shared.showError(
                        title: "Connection Failed",
                        message: "Could not list shares: \(error.localizedDescription)"
                    )
                }
            }
        }
    }
    
    private func showShareSelectionMenu(shares: [Share]) {
        // Log all shares for debugging
        for share in shares {
            PPLog("Share: \(share.name), type: \(share.type), isEmpty: \(share.type.isEmpty)")
        }
        
        // Filter to disk shares only (exclude IPC$ and printer shares)
        // .diskTree is an empty OptionSet, so we check for empty type
        // Also exclude IPC$ and ADMIN$ which are special administrative shares
        let excludedNames = ["IPC$", "ADMIN$"]
        let diskShares = shares.filter { share in
            !excludedNames.contains(share.name) &&
            (share.type == .diskTree || share.type.isEmpty || share.type.contains(.diskTree))
        }
        
        PPLog("Filtered disk shares: \(diskShares.map { $0.name })")
        
        guard !diskShares.isEmpty else {
            ErrorHandler.shared.showError(title: "No Shares", message: "No shared folders found on this server.")
            return
        }
        
        let menu = NSMenu()
        for share in diskShares {
            let item = NSMenuItem(title: share.name, action: #selector(selectShare(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = share.name
            menu.addItem(item)
        }
        
        let location = NSPoint(x: 0, y: browseButton.bounds.height + 4)
        menu.popUp(positioning: nil, at: location, in: browseButton)
    }
    
    @objc private func selectShare(_ sender: NSMenuItem) {
        guard let shareName = sender.representedObject as? String else { return }
        pathField.stringValue = shareName
    }
    
    @objc func authChanged(_ sender: NSButton) {
        updateAuthVisibility()
    }
    
    @objc func togglePasswordVisibility() {
        isPasswordVisible.toggle()
        
        // Sync values between fields
        if isPasswordVisible {
            passwordVisibleField.stringValue = passwordSecureField.stringValue
        } else {
            passwordSecureField.stringValue = passwordVisibleField.stringValue
        }
        
        // Toggle visibility
        passwordSecureField.isHidden = isPasswordVisible
        passwordVisibleField.isHidden = !isPasswordVisible
        
        // Update button image
        let iconName = isPasswordVisible ? "eye.slash" : "eye"
        showPasswordButton.image = NSImage(systemSymbolName: iconName, accessibilityDescription: isPasswordVisible ? "Hide Password" : "Show Password")
        
        // Maintain focus on the visible field
        if isPasswordVisible {
            window?.makeFirstResponder(passwordVisibleField)
        } else {
            window?.makeFirstResponder(passwordSecureField)
        }
    }
    
    private func updateKeyTypeAvailability() {
        let isSFTP = sftpButton.state == .on
        sshKeyButton.isEnabled = isSFTP
        if !isSFTP && sshKeyButton.state == .on {
            passwordButton.state = .on
            updateAuthVisibility()
        }
    }
    
    private func getServerType() -> ServerType {
        if sftpButton.state == .on { return .sftp }
        if ftpButton.state == .on { return .ftp }
        return .smb
    }
    
    private func getDefaultPort() -> Int {
        if sftpButton.state == .on { return 22 }
        if ftpButton.state == .on { return 21 }
        return 445
    }
    
    private func updateAuthVisibility() {
        relayout()
    }
    
    @objc func chooseKey() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.message = "Select an SSH private key file"
        if panel.runModal() == .OK, let url = panel.url {
            selectedKeyPath = url.path
            keyPathField.stringValue = url.lastPathComponent
        }
    }
    
    @objc func cancelClicked() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let sheetWindow = window {
            if let parent = sheetWindow.sheetParent {
                parent.endSheet(sheetWindow, returnCode: .cancel)
            } else {
                sheetWindow.close()
            }
        }
        onCancel?()
    }
    
    @objc func testClicked() {
        let host = hostField.stringValue.isEmpty ? (hostField.placeholderString ?? "") : hostField.stringValue
        let port = Int(portField.stringValue) ?? getDefaultPort()
        let username = usernameField.stringValue.isEmpty ? (usernameField.placeholderString ?? "") : usernameField.stringValue
        let password = isPasswordVisible ? passwordVisibleField.stringValue : passwordSecureField.stringValue

        if host.isEmpty {
            showError(title: "Missing Host", message: "Please enter a host address to test.")
            return
        }

        // Disable test button during test
        testButton.isEnabled = false
        testButton.title = "Testing..."

        let serverType = getServerType()

        Task { @MainActor in
            do {
                // Create a temporary config for testing
                let config: FileSystemConnectionConfig
                switch serverType {
                case .sftp:
                    config = FileSystemConnectionConfig(
                        serverType: .sftp,
                        host: host,
                        port: port,
                        username: username.isEmpty ? nil : username,
                        password: password.isEmpty ? nil : password
                    )
                case .ftp:
                    config = FileSystemConnectionConfig(
                        serverType: .ftp,
                        host: host,
                        port: port,
                        username: username.isEmpty ? nil : username,
                        password: password.isEmpty ? nil : password
                    )
                case .smb:
                    config = FileSystemConnectionConfig(
                        serverType: .smb,
                        host: host,
                        port: port,
                        username: username.isEmpty ? nil : username,
                        password: password.isEmpty ? nil : password
                    )
                }

                // Create provider and test connection
                let provider: FileSystemProvider
                switch serverType {
                case .sftp:
                    provider = SFTPFileSystemProvider(config: config)
                case .ftp:
                    provider = FTPFileSystemProvider(config: config)
                case .smb:
                    provider = SMBFileSystemProvider(config: config)
                }

                try await provider.connect()
                await provider.disconnect()

                // Show success
                showSuccess(title: "Connection Successful", message: "Successfully connected to \(host):\(port).")
            } catch {
                // Show error
                showError(title: "Connection Failed", message: "Could not connect to \(host):\(port).\n\nError: \(error.localizedDescription)")
            }

            // Re-enable test button
            testButton.isEnabled = true
            testButton.title = "Test"
        }
    }

    private func showSuccess(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window!)
    }
    
    @objc func saveClicked() {
        let host = hostField.stringValue.isEmpty ? (hostField.placeholderString ?? "") : hostField.stringValue
        
        if host.isEmpty {
            showError(title: "Missing Host", message: "Please enter a host address.")
            return
        }
        
        let serverType = getServerType()
        let isKeyAuth = sshKeyButton.state == .on
        
        let username = usernameField.stringValue.isEmpty ? (usernameField.placeholderString ?? "") : usernameField.stringValue
        let port = Int(portField.stringValue) ?? getDefaultPort()
        let path = pathField.stringValue.isEmpty ? nil : pathField.stringValue
        let savePassword = savePasswordCheckbox.state == .on
        let password = isPasswordVisible ? passwordVisibleField.stringValue : passwordSecureField.stringValue
        
        // Name: use username@host as default if empty
        var name = nameField.stringValue
        if name.isEmpty {
            name = username.isEmpty ? host : "\(username)@\(host)"
        }
        
        // Check name uniqueness
        if !isNameUnique(name) {
            showError(title: "Duplicate Name", message: "A server with name \"\(name)\" already exists. Please use a different name.")
            return
        }
        
        let authType: AuthType = isKeyAuth ? .sshKey : .password
        let profileId = editingProfileId ?? UUID()
        let newProfile = ServerProfile(
            id: profileId,
            name: name,
            serverType: serverType,
            host: host,
            port: port,
            username: username.isEmpty ? nil : username,
            defaultPath: path,
            authType: authType,
            keyId: isKeyAuth ? selectedKeyPath : nil,
            savePassword: savePassword
        )

        // Save password to Keychain if requested
        if savePassword && !isKeyAuth && !username.isEmpty && !password.isEmpty {
            let serverKey = newProfile.credentialKey
            let success = CredentialStore.shared.saveCredential(
                server: serverKey,
                username: username,
                password: password
            )
            if !success {
                PPLog("ConnectionDialog: Failed to save password to Keychain for \(serverKey)")
            }
        } else if savePassword && !isKeyAuth {
            // Log why password was not saved
            if username.isEmpty {
                PPLog("ConnectionDialog: Password not saved - username is empty")
            } else if password.isEmpty {
                PPLog("ConnectionDialog: Password not saved - password is empty")
            }
        }

        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let sheetWindow = window {
            if let parent = sheetWindow.sheetParent {
                parent.endSheet(sheetWindow, returnCode: .OK)
            } else {
                sheetWindow.close()
            }
        }
        onConnect?(newProfile, isKeyAuth ? nil : password)
    }
    
    private func isNameUnique(_ name: String) -> Bool {
        // Check if name is unique (excluding the current profile being edited)
        let existingNames = ServerProfileManager.shared.profiles
            .filter { $0.id != editingProfileId }
            .map { $0.name }
        return !existingNames.contains(name)
    }
    
    private func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window!)
    }
}