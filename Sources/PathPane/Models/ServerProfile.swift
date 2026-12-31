// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Authentication Type

/// Authentication method for remote server
enum AuthType: String, Codable, Sendable {
    case password = "password"
    case sshKey = "sshKey"
    case gpgKey = "gpgKey"
}

// MARK: - Server Type

/// Server protocol type
enum ServerType: String, Codable, Sendable {
    case smb = "smb"
    case sftp = "sftp"
    case ftp = "ftp"
}

// MARK: - Server Profile

/// Configuration profile for a remote server connection
struct ServerProfile: Identifiable, Codable, Sendable {
    let id: UUID
    var name: String
    var serverType: ServerType
    var host: String
    var port: Int?
    var username: String?
    var defaultPath: String?
    var authType: AuthType
    var keyId: String?  // SSH key fingerprint or GPG key ID
    var savePassword: Bool
    
    init(
        id: UUID = UUID(),
        name: String,
        serverType: ServerType,
        host: String,
        port: Int? = nil,
        username: String? = nil,
        defaultPath: String? = nil,
        authType: AuthType = .password,
        keyId: String? = nil,
        savePassword: Bool = false
    ) {
        self.id = id
        self.name = name
        self.serverType = serverType
        self.host = host
        self.port = port
        self.username = username
        self.defaultPath = defaultPath
        self.authType = authType
        self.keyId = keyId
        self.savePassword = savePassword
    }
    
    /// Display name for UI
    var displayName: String {
        let proto = serverType.rawValue.uppercased()
        if let port = port {
            return "\(name) (\(proto)://\(host):\(port))"
        }
        return "\(name) (\(proto)://\(host))"
    }
    
    /// URL for this server
    var url: URL? {
        var components = URLComponents()
        components.scheme = serverType.rawValue
        components.host = host
        if let port = port {
            components.port = port
        }
        if let path = defaultPath {
            components.path = path
        }
        return components.url
    }
    
    /// Key for storing credentials in Keychain (uses UUID for stable identification)
    var credentialKey: String {
        id.uuidString
    }
}

// MARK: - Server Profile Manager

/// Manages server profiles and persists them to disk
@MainActor
final class ServerProfileManager: ObservableObject {
    
    // MARK: - Singleton
    
    static let shared = ServerProfileManager()
    
    // MARK: - Properties
    
    @Published var profiles: [ServerProfile] = []
    @Published var defaultProfileId: UUID? {
        didSet {
            NotificationCenter.default.post(name: .serverProfilesDidChange, object: nil)
        }
    }
    
    private let profilesKey = "serverProfiles"
    private let defaultIdKey = "defaultServerProfileId"
    private let userDefaults = UserDefaults.standard
    
    // MARK: - Initialization
    
    private init() {
        loadProfiles()
    }
    
    // MARK: - Public Methods
    
    /// Add a new profile
    func addProfile(_ profile: ServerProfile) {
        profiles.append(profile)
        saveProfiles()
        NotificationCenter.default.post(name: .serverProfilesDidChange, object: nil)
    }
    
    /// Update an existing profile
    func updateProfile(_ profile: ServerProfile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
            saveProfiles()
            NotificationCenter.default.post(name: .serverProfilesDidChange, object: nil)
        }
    }
    
    /// Remove a profile
    func removeProfile(_ profile: ServerProfile) {
        PPLog("removeProfile: Removing profile '\(profile.name)' with id=\(profile.id), credentialKey=\(profile.credentialKey), savePassword=\(profile.savePassword)")
        
        profiles.removeAll { $0.id == profile.id }
        if defaultProfileId == profile.id {
            defaultProfileId = profiles.first?.id
        }
        
        // Delete associated Keychain credential
        if profile.savePassword {
            PPLog("removeProfile: Deleting credential for profile '\(profile.name)'")
            _ = CredentialStore.shared.deleteCredential(server: profile.credentialKey)
        }
        
        saveProfiles()
        NotificationCenter.default.post(name: .serverProfilesDidChange, object: nil)
    }
    
    /// Set the default profile
    func setDefaultProfile(_ profile: ServerProfile?) {
        defaultProfileId = profile?.id
        if let id = profile?.id {
            userDefaults.set(id.uuidString, forKey: defaultIdKey)
        } else {
            userDefaults.removeObject(forKey: defaultIdKey)
        }
    }
    
    /// Get the default profile
    var defaultProfile: ServerProfile? {
        guard let id = defaultProfileId else {
            return profiles.first
        }
        return profiles.first { $0.id == id }
    }
    
    /// Get profile by ID
    func profile(withId id: UUID) -> ServerProfile? {
        return profiles.first { $0.id == id }
    }
    
    // MARK: - Private Methods
    
    private func loadProfiles() {
        // Load profiles
        if let data = userDefaults.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            profiles = decoded
        }
        
        // Load default profile ID
        if let idString = userDefaults.string(forKey: defaultIdKey),
           let id = UUID(uuidString: idString) {
            defaultProfileId = id
        }
    }
    
    private func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            userDefaults.set(data, forKey: profilesKey)
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let serverProfilesDidChange = Notification.Name("serverProfilesDidChange")
}