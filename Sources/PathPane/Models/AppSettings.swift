// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

// MARK: - Selection Behavior

enum SelectionBehavior: String {
    case clickSelect = "clickSelect"
    case hoverSelect = "hoverSelect"
}

// MARK: - Open Behavior

enum OpenBehavior: String, CaseIterable {
    case doubleClick = "doubleClick"
    case singleClick = "singleClick"

    var displayName: String {
        switch self {
        case .doubleClick:
            return L("openbehavior.doubleClick")
        case .singleClick:
            return L("openbehavior.singleClick")
        }
    }
}

// MARK: - Default New Tab Location

enum DefaultNewTabLocation: String, CaseIterable {
    case currentTab = "currentTab"
    case desktop = "desktop"
    case downloads = "downloads"
    case documents = "documents"
    case home = "home"

    var displayName: String {
        switch self {
        case .currentTab:
            return L("newtab.currentTab")
        case .desktop:
            return L("newtab.desktop")
        case .downloads:
            return L("newtab.downloads")
        case .documents:
            return L("newtab.documents")
        case .home:
            return L("newtab.home")
        }
    }

    func resolvedURL(currentURL: URL? = nil) -> URL {
        switch self {
        case .currentTab:
            return currentURL ?? FileManager.default.homeDirectoryForCurrentUser
        case .desktop:
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        case .downloads:
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        case .documents:
            return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        case .home:
            return FileManager.default.homeDirectoryForCurrentUser
        }
    }
}

// MARK: - Default New Window Location

enum DefaultNewWindowLocation: String, CaseIterable {
    case desktop = "desktop"
    case downloads = "downloads"
    case documents = "documents"
    case home = "home"
    case custom = "custom"

    var displayName: String {
        switch self {
        case .desktop:
            return L("newtab.desktop")
        case .downloads:
            return L("newtab.downloads")
        case .documents:
            return L("newtab.documents")
        case .home:
            return L("newtab.home")
        case .custom:
            return L("newtab.other")
        }
    }

    func resolvedURL(customPath: String? = nil) -> URL {
        switch self {
        case .desktop:
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        case .downloads:
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        case .documents:
            return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        case .home:
            return FileManager.default.homeDirectoryForCurrentUser
        case .custom:
            if let path = customPath, !path.isEmpty {
                return URL(fileURLWithPath: path)
            }
            return FileManager.default.homeDirectoryForCurrentUser
        }
    }
}

// MARK: - Settings Keys

enum SettingsKey {
    static let selectionBehavior = "selectionBehavior"
    static let viewMode = "viewMode"
    static let showHiddenFiles = "showHiddenFiles"
    static let dualPaneMode = "dualPaneMode"
    static let windowSize = "windowSize"
    static let lastVisitedDirectory = "lastVisitedDirectory"
    static let defaultNewTabLocation = "defaultNewTabLocation"
    static let defaultNewWindowLocation = "defaultNewWindowLocation"
    static let customNewWindowPath = "customNewWindowPath"
    static let sidebarVisible = "sidebarVisible"
    static let directoryViewModes = "directoryViewModes"
    static let openBehavior = "openBehavior"
    static let sidebarShortcuts = "sidebarShortcuts"
}

// MARK: - Settings Manager

@MainActor
class SettingsManager {
    
    // MARK: - Shared Instance
    
    static let shared = SettingsManager()
    
    // MARK: - Properties
    
    private let defaults = UserDefaults.standard
    
    // MARK: - Selection Behavior
    
    var selectionBehavior: SelectionBehavior {
        get {
            if let rawValue = defaults.string(forKey: SettingsKey.selectionBehavior),
               let behavior = SelectionBehavior(rawValue: rawValue) {
                return behavior
            }
            return .clickSelect
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.selectionBehavior)
        }
    }
    
    // MARK: - View Mode

    var viewMode: ViewMode {
        get {
            if let rawValue = defaults.string(forKey: SettingsKey.viewMode),
               let mode = ViewMode(rawValue: rawValue) {
                return mode
            }
            return .icon
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.viewMode)
        }
    }

    // MARK: - Open Behavior

    var openBehavior: OpenBehavior {
        get {
            if let rawValue = defaults.string(forKey: SettingsKey.openBehavior),
               let behavior = OpenBehavior(rawValue: rawValue) {
                return behavior
            }
            return .doubleClick
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.openBehavior)
        }
    }

    // MARK: - Show Hidden Files

    var showHiddenFiles: Bool {
        get {
            defaults.bool(forKey: SettingsKey.showHiddenFiles)
        }
        set {
            defaults.set(newValue, forKey: SettingsKey.showHiddenFiles)
        }
    }

    // MARK: - Dual Pane Mode

    var dualPaneMode: Bool {
        get {
            // Default to true if not set
            if defaults.object(forKey: SettingsKey.dualPaneMode) == nil {
                return true
            }
            return defaults.bool(forKey: SettingsKey.dualPaneMode)
        }
        set {
            defaults.set(newValue, forKey: SettingsKey.dualPaneMode)
        }
    }

    // MARK: - Window Size

    var windowSize: NSSize? {
        get {
            guard let sizeString = defaults.string(forKey: SettingsKey.windowSize),
                  let width = Double(sizeString.split(separator: ",").first ?? ""),
                  let height = Double(sizeString.split(separator: ",").last ?? "") else {
                return nil
            }
            return NSSize(width: width, height: height)
        }
        set {
            if let size = newValue {
                let sizeString = "\(size.width),\(size.height)"
                defaults.set(sizeString, forKey: SettingsKey.windowSize)
            }
        }
    }

    // MARK: - Last Visited Directory

    var lastVisitedDirectory: URL? {
        get {
            guard let path = defaults.string(forKey: SettingsKey.lastVisitedDirectory) else {
                return nil
            }
            return URL(fileURLWithPath: path)
        }
        set {
            defaults.set(newValue?.path, forKey: SettingsKey.lastVisitedDirectory)
        }
    }

    // MARK: - Default New Tab Location

    var defaultNewTabLocation: DefaultNewTabLocation {
        get {
            if let rawValue = defaults.string(forKey: SettingsKey.defaultNewTabLocation),
               let location = DefaultNewTabLocation(rawValue: rawValue) {
                return location
            }
            return .currentTab
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.defaultNewTabLocation)
        }
    }

    func newTabURL(currentURL: URL? = nil) -> URL {
        let location = defaultNewTabLocation
        return location.resolvedURL(currentURL: currentURL)
    }

    // MARK: - Default New Window Location

    var defaultNewWindowLocation: DefaultNewWindowLocation {
        get {
            if let rawValue = defaults.string(forKey: SettingsKey.defaultNewWindowLocation),
               let location = DefaultNewWindowLocation(rawValue: rawValue) {
                return location
            }
            return .desktop
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.defaultNewWindowLocation)
        }
    }

    var customNewWindowPath: String? {
        get {
            defaults.string(forKey: SettingsKey.customNewWindowPath)
        }
        set {
            defaults.set(newValue, forKey: SettingsKey.customNewWindowPath)
        }
    }

    var newWindowURL: URL {
        let location = defaultNewWindowLocation
        return location.resolvedURL(customPath: customNewWindowPath)
    }

    // MARK: - Sidebar Visibility

    var sidebarVisible: Bool {
        get {
            // Default to true if not set
            if defaults.object(forKey: SettingsKey.sidebarVisible) == nil {
                return true
            }
            return defaults.bool(forKey: SettingsKey.sidebarVisible)
        }
        set {
            defaults.set(newValue, forKey: SettingsKey.sidebarVisible)
        }
    }

    // MARK: - Directory View Modes

    /// Get view mode for a specific directory
    func viewMode(for path: String) -> ViewMode? {
        guard let modes = defaults.dictionary(forKey: SettingsKey.directoryViewModes) as? [String: String],
              let rawValue = modes[path],
              let viewMode = ViewMode(rawValue: rawValue) else {
            return nil
        }
        return viewMode
    }

    /// Set view mode for a specific directory
    func setViewMode(_ mode: ViewMode, for path: String) {
        var modes = defaults.dictionary(forKey: SettingsKey.directoryViewModes) as? [String: String] ?? [:]
        modes[path] = mode.rawValue
        defaults.set(modes, forKey: SettingsKey.directoryViewModes)
    }

    /// Remove custom view mode for a directory
    func removeViewMode(for path: String) {
        var modes = defaults.dictionary(forKey: SettingsKey.directoryViewModes) as? [String: String] ?? [:]
        modes.removeValue(forKey: path)
        defaults.set(modes, forKey: SettingsKey.directoryViewModes)
    }

    /// Check if directory has custom view mode
    func hasCustomViewMode(for path: String) -> Bool {
        guard let modes = defaults.dictionary(forKey: SettingsKey.directoryViewModes) as? [String: String] else {
            return false
        }
        return modes[path] != nil
    }

    // MARK: - Sidebar Shortcuts

    var sidebarShortcuts: [URL] {
        get {
            guard let paths = defaults.array(forKey: SettingsKey.sidebarShortcuts) as? [String] else {
                return []
            }
            return paths.map { URL(fileURLWithPath: $0) }
        }
        set {
            let paths = newValue.map { $0.path }
            defaults.set(paths, forKey: SettingsKey.sidebarShortcuts)
        }
    }

    func addSidebarShortcut(_ url: URL) {
        var shortcuts = sidebarShortcuts
        if !shortcuts.contains(url) {
            shortcuts.append(url)
            sidebarShortcuts = shortcuts
        }
    }

    func removeSidebarShortcut(_ url: URL) {
        var shortcuts = sidebarShortcuts
        shortcuts.removeAll { $0 == url }
        sidebarShortcuts = shortcuts
    }
}