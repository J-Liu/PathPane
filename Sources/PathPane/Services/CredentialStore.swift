// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import Security

// MARK: - Credential Store

/// Manages secure storage of server credentials in macOS Keychain
final class CredentialStore: @unchecked Sendable {
    
    // MARK: - Singleton
    
    static let shared = CredentialStore()
    
    // MARK: - Constants
    
    private let serviceIdentifier = "com.jialiu.pathpane.credentials"
    
    // MARK: - Initialization
    
    private init() {}
    
    // MARK: - Public Methods
    
    /// Save credentials to Keychain
    /// - Parameters:
    ///   - server: Server identifier (e.g., "smb://192.168.1.1:445")
    ///   - username: Username
    ///   - password: Password
    /// - Returns: true if successful
    @discardableResult
    func saveCredential(server: String, username: String, password: String) -> Bool {
        // Delete any existing credential first
        deleteCredential(server: server, username: username)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrAccount as String: "\(username)@\(server)",
            kSecAttrServer as String: server,
            kSecValueData as String: password.data(using: .utf8)!,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }
    
    /// Load credentials from Keychain
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional, will return password for any username if nil)
    /// - Returns: (username, password) tuple, or nil if not found
    func loadCredential(server: String, username: String? = nil) -> (username: String, password: String)? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrServer as String: server,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        if let username = username {
            query[kSecAttrAccount as String] = "\(username)@\(server)"
        }
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess,
              let item = result as? [String: Any],
              let passwordData = item[kSecValueData as String] as? Data,
              let password = String(data: passwordData, encoding: .utf8),
              let account = item[kSecAttrAccount as String] as? String else {
            return nil
        }
        
        // Parse username from account string
        let accountParts = account.split(separator: "@", maxSplits: 1)
        let retrievedUsername = accountParts.first.map(String.init) ?? username ?? ""
        
        return (retrievedUsername, password)
    }
    
    /// Delete credentials from Keychain
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional, will delete all credentials for server if nil)
    /// - Returns: true if successful
    @discardableResult
    func deleteCredential(server: String, username: String? = nil) -> Bool {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrServer as String: server
        ]
        
        if let username = username {
            query[kSecAttrAccount as String] = "\(username)@\(server)"
        }
        
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
    
    /// Delete all stored credentials
    /// - Returns: true if successful
    @discardableResult
    func deleteAllCredentials() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier
        ]
        
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
    
    /// Check if credentials exist for a server
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional)
    /// - Returns: true if credentials exist
    func hasCredential(server: String, username: String? = nil) -> Bool {
        return loadCredential(server: server, username: username) != nil
    }
    
    /// List all stored credentials (server identifiers only)
    /// - Returns: Array of server identifiers
    func listAllServers() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess,
              let items = result as? [[String: Any]] else {
            return []
        }
        
        return items.compactMap { item in
            item[kSecAttrServer as String] as? String
        }
    }
}