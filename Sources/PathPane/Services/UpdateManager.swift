// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation
import Sparkle

/// Manages auto-update functionality using Sparkle.
@MainActor
final class UpdateManager: NSObject {

    static let shared = UpdateManager()

    private var updaterController: SPUStandardUpdaterController!
    private var checkTimeoutTimer: Timer?
    private let checkTimeoutInterval: TimeInterval = 30 // 30 seconds timeout

    enum CheckFrequency: String, CaseIterable {
        case everyLaunch = "everyLaunch"
        case daily = "daily"
        case weekly = "weekly"
        case monthly = "monthly"
        case never = "never"

        var displayName: String {
            switch self {
            case .everyLaunch: return L("update.frequency.everyLaunch")
            case .daily: return L("update.frequency.daily")
            case .weekly: return L("update.frequency.weekly")
            case .monthly: return L("update.frequency.monthly")
            case .never: return L("update.frequency.never")
            }
        }
    }

    private override init() {
        super.init()
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: self
        )

        // Disable Sparkle's built-in automatic check - we handle it ourselves
        updaterController.updater.automaticallyChecksForUpdates = false
    }

    var checkFrequency: CheckFrequency {
        get {
            let rawValue = UserDefaults.standard.string(forKey: "update.checkFrequency") ?? CheckFrequency.weekly.rawValue
            return CheckFrequency(rawValue: rawValue) ?? .weekly
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "update.checkFrequency")
        }
    }

    private var lastUpdateCheck: String {
        get { UserDefaults.standard.string(forKey: "update.lastCheck") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "update.lastCheck") }
    }

    private func recordUpdateCheck() {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        lastUpdateCheck = formatter.string(from: Date())
    }

    func shouldCheckForUpdates() -> Bool {
        let frequency = checkFrequency
        if frequency == .never { return false }
        if frequency == .everyLaunch { return true }

        let lastCheck = lastUpdateCheck
        guard !lastCheck.isEmpty else { return true }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let lastDate = formatter.date(from: lastCheck) else { return true }

        let now = Date()
        let interval = now.timeIntervalSince(lastDate)
        let day: TimeInterval = 86400

        switch frequency {
        case .daily: return interval >= day
        case .weekly: return interval >= day * 7
        case .monthly: return interval >= day * 30
        default: return true
        }
    }

    /// Called at app launch to check for updates if needed
    func checkForUpdatesOnLaunch() {
        guard shouldCheckForUpdates() else {
            PPLog("[Update] Skipping update check (frequency: \(checkFrequency.rawValue), last check: \(lastUpdateCheck))")
            return
        }

        PPLog("[Update] Starting background update check...")
        startCheckTimeout()

        // Delay to let the app settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            // Use background check - only shows UI if update is found
            self?.updaterController.updater.checkForUpdatesInBackground()
        }
    }

    /// Manual check with UI (from menu "Check for Updates...")
    @objc func checkForUpdates() {
        PPLog("[Update] Starting manual update check...")
        startCheckTimeout()
        updaterController.checkForUpdates(nil)
        recordUpdateCheck()
    }

    private func startCheckTimeout() {
        // Cancel any existing timer
        checkTimeoutTimer?.invalidate()

        // Start new timeout timer
        checkTimeoutTimer = Timer.scheduledTimer(withTimeInterval: checkTimeoutInterval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                PPLog("[Update] Check timed out after \(self?.checkTimeoutInterval ?? 0) seconds")
                self?.checkTimeoutTimer = nil
                // Sparkle should have already finished, but if not, log it
            }
        }
    }

    private func cancelCheckTimeout() {
        checkTimeoutTimer?.invalidate()
        checkTimeoutTimer = nil
    }

    func startUpdater() {
        // Updater already started in init
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateManager: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        Task { @MainActor in
            // Cancel timeout timer
            self.cancelCheckTimeout()

            if let error = error {
                PPLog("[Update] Update check failed: \(error.localizedDescription)")
            } else {
                PPLog("[Update] Update check completed: \(updateCheck)")
            }
            // Only record check time after background check completes
            if updateCheck == SPUUpdateCheck.updatesInBackground {
                recordUpdateCheck()
            }
        }
    }
}

extension UpdateManager: SPUStandardUserDriverDelegate {
    nonisolated func supportsGentleScheduledUpdateReminders() -> Bool {
        return true
    }
}