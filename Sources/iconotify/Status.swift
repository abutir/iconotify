import Foundation
import UserNotifications

// What macOS reports for one helper app, written by the helper because only it can read its own settings.
struct HelperStatus: Codable {
    var authorizationStatus: String
    var alertSetting: String
    var soundSetting: String
    var alertStyle: String
    var notificationCenterSetting: String
    var checkedAt: Date

    init(_ settings: UNNotificationSettings) {
        switch settings.authorizationStatus {
        case .notDetermined:
            authorizationStatus = "notDetermined"
        case .denied:
            authorizationStatus = "denied"
        case .authorized:
            authorizationStatus = "authorized"
        case .provisional:
            authorizationStatus = "provisional"
        default:
            authorizationStatus = "unknown"
        }
        switch settings.alertStyle {
        case .none:
            alertStyle = "none"
        case .banner:
            alertStyle = "banner"
        case .alert:
            alertStyle = "alert"
        @unknown default:
            alertStyle = "unknown"
        }
        alertSetting = HelperStatus.describe(settings.alertSetting)
        soundSetting = HelperStatus.describe(settings.soundSetting)
        notificationCenterSetting = HelperStatus.describe(settings.notificationCenterSetting)
        checkedAt = Date()
    }

    private static func describe(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .enabled:
            return "enabled"
        case .disabled:
            return "disabled"
        case .notSupported:
            return "notSupported"
        @unknown default:
            return "unknown"
        }
    }

    static func file(for app: URL) -> URL {
        return app.deletingPathExtension().appendingPathExtension("status.json")
    }

    static func read(for app: URL) -> HelperStatus? {
        guard let data = try? Data(contentsOf: file(for: app)) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(HelperStatus.self, from: data)
    }

    func write(for app: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: HelperStatus.file(for: app), options: .atomic)
    }
}

enum Doctor {
    static let settingsLink = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
    private static let _statusTimeoutMs = 10_000
    private static let _pollIntervalMs = 100

    // Returns the number of problems found.
    @discardableResult
    static func run(project: String, output: (String) -> Void = { print($0) }) throws -> Int {
        let (image, app) = try Cli.helper(forProject: project)
        output("Project:   \(Paths.normalize(project))")
        output("Icon:      \(image.path)")
        output("Helper:    \(app.path)")
        output("Bundle ID: \(Bundle(url: app)?.bundleIdentifier ?? "unknown")")
        output("")

        try? FileManager.default.removeItem(at: HelperStatus.file(for: app))
        try Shell.run("/usr/bin/open", ["-n", "-g", "--env", "HOME=\(Paths.home.path)", "--stderr", Paths.helperLog.path, "-a", app.path, "--args", "--status-only"])
        guard let status = waitForStatus(of: app, timeoutMs: _statusTimeoutMs, until: { _ in
            return true
        }) else {
            output("[x] The helper did not report its settings within \(_statusTimeoutMs) ms. See \(Paths.helperLog.path)")
            return 1
        }

        var problems = 0
        let entry = "System Settings > Notifications > iconotify (the one with this icon)"
        switch status.authorizationStatus {
        case "notDetermined":
            problems += 1
            output("[x] Permission was never asked for this icon.")
            output("    Fix: run `iconotify notify --title Test --message Hello` and click Allow on the prompt.")
        case "denied":
            problems += 1
            output("[x] Notifications are not allowed.")
            output("    Fix: \(entry) > turn on Allow notifications.")
            output("    Open it: open \"\(settingsLink)\"")
        default:
            output("[ok] Notifications are allowed.")
        }
        if status.authorizationStatus != "notDetermined" {
            if status.alertStyle == "none" {
                problems += 1
                output("[x] Alert style is None, so no banner appears.")
                output("    Fix: \(entry) > set the alert style to Banners or Alerts.")
            } else {
                output("[ok] Alert style: \(status.alertStyle).")
            }
            if status.soundSetting == "disabled" {
                problems += 1
                output("[x] Sounds are off for this icon.")
                output("    Fix: \(entry) > turn on Play sound for notifications.")
            } else {
                output("[ok] Sounds are on.")
            }
            if status.notificationCenterSetting == "disabled" {
                output("[i] Show in Notification Center is off, so missed banners are not kept.")
            }
        }
        if focusIsActive() == true {
            output("[!] A Focus (Do Not Disturb) looks active and may hide banners. Check Control Center > Focus.")
        } else {
            output("[i] If banners still do not show, check that no Focus is on in Control Center > Focus.")
        }
        if ((try? Config.load()) ?? Config()).app.onClick == "terminal" {
            output("[i] A banner click goes to the terminal. To select the exact Terminal or iTerm2 tab, allow the Icon Notify helper in System Settings > Privacy & Security > Automation.")
        }
        return problems
    }

    static func waitForStatus(of app: URL, timeoutMs: Int, until accept: (HelperStatus) -> Bool) -> HelperStatus? {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000)
        while Date() < deadline {
            if let status = HelperStatus.read(for: app), accept(status) {
                return status
            }
            Thread.sleep(forTimeInterval: Double(_pollIntervalMs) / 1000)
        }
        return nil
    }

    // shortcut: macOS has no public Focus API and this file usually needs Full Disk Access, so nil means unknown.
    private static func focusIsActive() -> Bool? {
        let file = Paths.home.appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["data"] as? [[String: Any]] else {
            return nil
        }
        return entries.contains { entry in
            return !((entry["storeAssertionRecords"] as? [Any]) ?? []).isEmpty
        }
    }
}
