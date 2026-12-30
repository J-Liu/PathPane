// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import Security
import LocalAuthentication

// MARK: - Credential Store

/// Manages secure storage of server credentials in macOS Keychain
/// Credentials are protected with Touch ID / password requirement on access
final class CredentialStore: @unchecked Sendable {
    
    // MARK: - Singleton
    
    static let shared = CredentialStore()
    
    // MARK: - Constants
    
    private let serviceIdentifier = "com.jialiu.pathpane.credentials"
    
    // MARK: - Initialization
    
    private init() {}
    
    // MARK: - Public Methods
    
    /// Save credentials to Keychain with Touch ID protection
    /// - Parameters:
    ///   - server: Server identifier (e.g., "smb://192.168.1.1:445")
    ///   - username: Username
    ///   - password: Password
    /// - Returns: true if successful
    @discardableResult
    func saveCredential(server: String, username: String, password: String) -> Bool {
        // Delete any existing credential first
        deleteCredential(server: server, username: username)
        
        // Create access control requiring user presence (Touch ID or password)
        let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .userPresence,
            nil
        )
        
        guard let accessControl = access else {
            print("Failed to create access control for Keychain")
            return false
        }
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrAccount as String: "\(username)@\(server)",
            kSecAttrServer as String: server,
            kSecValueData as String: password.data(using: .utf8)!,
            kSecAttrAccessControl as String: accessControl
        ]
        
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }
    
    /// Load credentials from Keychain (synchronous, for checking existence)
    /// Note: For Touch ID protected credentials, use loadCredentialAsync instead
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional)
    /// - Returns: true if credentials exist (does not return password)
    func hasCredential(server: String, username: String? = nil) -> Bool {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrServer as String: server,
            kSecReturnData as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        if let username = username {
            query[kSecAttrAccount as String] = "\(username)@\(server)"
        }
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return status == errSecSuccess
    }
    
    /// Load credentials with Touch ID / password authentication
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional)
    ///   - completion: Callback with (username, password) or nil if not found/cancelled
    @MainActor
    func loadCredentialAsync(server: String, username: String? = nil, completion: @escaping ((username: String, password: String)?) -> Void) {
        // Use a local authentication context for Touch ID prompt
        let context = LAContext()
        context.localizedReason = "Authenticate to access server credentials"
        
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecAttrServer as String: server,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        
        if let username = username {
            query[kSecAttrAccount as String] = "\(username)@\(server)"
        }
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecUserCanceled {
            completion(nil)
            return
        }
        
        guard status == errSecSuccess,
              let item = result as? [String: Any],
              let passwordData = item[kSecValueData as String] as? Data,
              let password = String(data: passwordData, encoding: .utf8),
              let account = item[kSecAttrAccount as String] as? String else {
            completion(nil)
            return
        }
        
        // Parse username from account string
        let accountParts = account.split(separator: "@", maxSplits: 1)
        let retrievedUsername = accountParts.first.map(String.init) ?? username ?? ""
        
        completion((retrievedUsername, password))
    }
    
    /// Load credentials without Touch ID prompt (for non-protected legacy credentials)
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional)
    /// - Returns: (username, password) tuple, or nil if not found
    func loadCredentialUnprotected(server: String, username: String? = nil) -> (username: String, password: String)? {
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