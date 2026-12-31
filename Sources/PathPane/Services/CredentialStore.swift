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
    
    /// Save credentials to Keychain with biometric protection
    /// - Parameters:
    ///   - server: Server identifier (e.g., "smb://192.168.1.1:445")
    ///   - username: Username
    ///   - password: Password
    /// - Returns: true if successful
    /// Save credentials to Keychain with optional biometric protection
    /// - Parameters:
    ///   - server: Server identifier (e.g., UUID string)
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
        if status != errSecSuccess {
            let errorDescription = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
            PPLog("Keychain: Save failed with status: \(status) - \(errorDescription)")
        }
        return status == errSecSuccess
    }
    
    /// Load credentials from Keychain (synchronous, for checking existence)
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
    
    /// Load credentials asynchronously
    /// - Parameters:
    ///   - server: Server identifier
    ///   - username: Username (optional)
    ///   - completion: Callback with (username, password) or nil if not found
    @MainActor
    func loadCredentialAsync(
        server: String,
        username: String? = nil,
        completion: @escaping ((username: String, password: String)?) -> Void
    ) {
        let result = loadCredentialUnprotected(server: server, username: username)
        completion(result)
    }
    
    /// Load credentials without Touch ID prompt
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
    ///   - server: Server identifier (profile UUID)
    ///   - username: Username (optional, will delete all credentials for server if nil)
    /// - Returns: true if successful
    @discardableResult
    func deleteCredential(server: String, username: String? = nil) -> Bool {
        PPLog("Keychain: deleteCredential called with server=\(server), username=\(username ?? "nil")")
        
        // First, find all credentials for this server to see what we're deleting
        let listQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceIdentifier,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        
        var listResult: AnyObject?
        let listStatus = SecItemCopyMatching(listQuery as CFDictionary, &listResult)
        if listStatus == errSecSuccess, let items = listResult as? [[String: Any]] {
            PPLog("Keychain: All stored credentials before delete:")
            for item in items {
                let account = item[kSecAttrAccount as String] as? String ?? "unknown"
                let srv = item[kSecAttrServer as String] as? String ?? "unknown"
                PPLog("Keychain:   - account=\(account), server=\(srv)")
            }
        }
        
        // Delete using account (username@server) for precise matching
        if let username = username {
            // Delete specific credential
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceIdentifier,
                kSecAttrAccount as String: "\(username)@\(server)"
            ]
            let status = SecItemDelete(query as CFDictionary)
            PPLog("Keychain: deleteCredential (with username) status=\(status)")
            return status == errSecSuccess || status == errSecItemNotFound
        } else {
            // Delete all credentials for this server by finding them first
            let findQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceIdentifier,
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitAll
            ]
            
            var findResult: AnyObject?
            let findStatus = SecItemCopyMatching(findQuery as CFDictionary, &findResult)
            
            guard findStatus == errSecSuccess, let items = findResult as? [[String: Any]] else {
                PPLog("Keychain: No credentials found to delete")
                return true
            }
            
            var deletedAny = false
            for item in items {
                guard let account = item[kSecAttrAccount as String] as? String,
                      account.hasSuffix("@\(server)") else { continue }
                
                let deleteQuery: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: serviceIdentifier,
                    kSecAttrAccount as String: account
                ]
                let status = SecItemDelete(deleteQuery as CFDictionary)
                PPLog("Keychain: Deleted credential with account=\(account), status=\(status)")
                if status == errSecSuccess { deletedAny = true }
            }
            
            return deletedAny || items.isEmpty
        }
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