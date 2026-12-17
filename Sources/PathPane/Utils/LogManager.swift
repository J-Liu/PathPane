// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import Foundation

/// Manages logging for PathPane.
final class LogManager: @unchecked Sendable {

    static let shared = LogManager()

    private let logPath: String
    private let logURL: URL
    private let logQueue = DispatchQueue(label: "com.pathpane.log", qos: .utility)
    private let lock = NSLock()

    private init() {
        let appSupport = NSHomeDirectory() + "/Library/Application Support/PathPane"
        let directoryURL = URL(fileURLWithPath: appSupport)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        self.logPath = appSupport + "/pathpane.log"
        self.logURL = URL(fileURLWithPath: logPath)
    }

    // MARK: - Log Enabled

    var logEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "pathpane.log.enabled") }
        set { UserDefaults.standard.set(newValue, forKey: "pathpane.log.enabled") }
    }

    // MARK: - Public Methods

    /// Write log message to file.
    func log(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        guard logEnabled else { return }
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let fileName = (file as NSString).lastPathComponent
        let formattedMessage = "[\(timestamp)] [\(fileName):\(line)] [\(function)] \(message)"
        logQueue.async { [weak self] in
            self?.writeToFile(formattedMessage)
        }
    }

    /// Clear log file.
    func clear() {
        logQueue.async { [weak self] in
            guard let self = self else { return }
            try? FileManager.default.removeItem(at: self.logURL)
        }
    }

    /// Get log content.
    func getLogContent() -> String {
        return (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
    }

    /// Get log file path.
    var logFilePath: String {
        return logPath
    }

    // MARK: - Private Methods

    private func writeToFile(_ message: String) {
        let line = message + "\n"
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8)!)
            handle.closeFile()
        } else {
            try? line.write(to: logURL, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - Convenience Functions

func PPLog(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    LogManager.shared.log(message, file: file, function: function, line: line)
}