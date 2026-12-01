import Foundation

enum HelperApp {
    private static let _binaryHashKey = "IconotifyBinaryHash"
    private static let _iconSizes: [(Int, String)] = [
        (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
        (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
        (512, "512x512"), (1024, "512x512@2x"),
    ]

    // Reuses the bundle unless it embeds a different iconotify binary, so a rebuilt CLI
    // never talks to a helper that speaks an older argument format.
    static func ensure(image: URL, sound: String? = nil) throws -> URL {
        let app = try ensureBundle(image: image)
        if let sound {
            try addSound(sound, to: app)
        }
        return app
    }

    // UNNotificationSound(named:) only finds files in the app's own bundle, not in /System/Library/Sounds.
    private static func addSound(_ sound: String, to app: URL) throws {
        let resources = app.appendingPathComponent("Contents/Resources")
        let destination = resources.appendingPathComponent(Sounds.fileName(for: sound))
        if FileManager.default.fileExists(atPath: destination.path) {
            return
        }
        let staging = resources.appendingPathComponent(".\(UUID().uuidString).aiff")
        try FileManager.default.copyItem(at: Sounds.systemFile(for: sound), to: staging)
        do {
            try FileManager.default.moveItem(at: staging, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            if !FileManager.default.fileExists(atPath: destination.path) {
                throw error
            }
        }
        try Shell.run("/usr/bin/codesign", ["--force", "-s", "-", app.path])
    }

    private static func ensureBundle(image: URL) throws -> URL {
        let shortHash = String(try sha256Hex(of: image).prefix(12))
        let app = Paths.appsDir.appendingPathComponent("iconotify-\(shortHash).app")
        let executable = try currentExecutable()
        let binaryHash = try currentBinaryHash()
        if embeddedBinaryHash(of: app) == binaryHash {
            return app
        }

        try FileManager.default.createDirectory(at: Paths.appsDir, withIntermediateDirectories: true)
        let staging = Paths.appsDir.appendingPathComponent(".staging-\(shortHash)-\(ProcessInfo.processInfo.processIdentifier).app")
        try? FileManager.default.removeItem(at: staging)
        defer {
            try? FileManager.default.removeItem(at: staging)
        }
        // An existing helper keeps its name, so a rebuild changes nothing the user already allowed.
        let name = existingName(of: app) ?? helperName(for: image)
        try build(at: staging, image: image, executable: executable, bundleId: Paths.helperBundlePrefix + shortHash, binaryHash: binaryHash, extraInfo: ["CFBundleName": name, "CFBundleDisplayName": name])

        if FileManager.default.fileExists(atPath: app.path) {
            if embeddedBinaryHash(of: app) == binaryHash {
                return app
            }
            try FileManager.default.removeItem(at: app)
        }
        do {
            try FileManager.default.moveItem(at: staging, to: app)
        } catch {
            // Another invocation finished the same bundle first.
            if embeddedBinaryHash(of: app) != binaryHash {
                throw error
            }
        }
        return app
    }

    // The main app is a regular Dock app that receives iconotify:// links from banner clicks.
    static func installMainApp() throws -> URL {
        let app = Paths.mainApp
        let staging = app.deletingLastPathComponent().appendingPathComponent(".iconotify-staging-\(ProcessInfo.processInfo.processIdentifier).app")
        try FileManager.default.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: staging)
        defer {
            try? FileManager.default.removeItem(at: staging)
        }
        let extraInfo: [String: Any] = [
            "CFBundleName": MainApp.displayName,
            "CFBundleDisplayName": MainApp.displayName,
            "LSUIElement": false,
            "NSHighResolutionCapable": true,
            "CFBundleURLTypes": [["CFBundleURLName": Paths.mainBundleId, "CFBundleURLSchemes": [MainApp.scheme]]],
        ]
        try build(at: staging, image: try Images.builtinImage(), executable: try currentExecutable(), bundleId: Paths.mainBundleId, binaryHash: try currentBinaryHash(), extraInfo: extraInfo)
        if FileManager.default.fileExists(atPath: app.path) {
            try FileManager.default.removeItem(at: app)
        }
        try FileManager.default.moveItem(at: staging, to: app)
        try? FileManager.default.removeItem(at: Paths.legacyMainApp)
        _ = try? Shell.run("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", ["-f", app.path])
        return app
    }

    private static func build(at app: URL, image: URL, executable: URL, bundleId: String, binaryHash: String, extraInfo: [String: Any]) throws {
        let contents = app.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: executable, to: macOS.appendingPathComponent("iconotify"))

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("iconotify-\(UUID().uuidString)")
        let iconset = work.appendingPathComponent("AppIcon.iconset")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: work)
        }
        let master = work.appendingPathComponent("master.png")
        try Images.writeSquareMaster(from: image, to: master)
        for (size, name) in _iconSizes {
            let output = iconset.appendingPathComponent("icon_\(name).png")
            try Shell.run("/usr/bin/sips", ["-z", "\(size)", "\(size)", master.path, "--out", output.path])
        }
        try Shell.run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path])

        var info: [String: Any] = [
            "CFBundleIdentifier": bundleId,
            "CFBundleName": "iconotify",
            "CFBundleDisplayName": "iconotify",
            "CFBundleExecutable": "iconotify",
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "13.0",
            "LSUIElement": true,
            "NSAppleEventsUsageDescription": "Icon Notify selects the Terminal or iTerm2 tab of the session you clicked.",
            _binaryHashKey: binaryHash,
        ]
        info.merge(extraInfo) { _, extra in
            return extra
        }
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))

        try Shell.run("/usr/bin/codesign", ["--force", "-s", "-", app.path])
    }

    // Tells the helpers apart in System Settings > Notifications.
    private static func helperName(for image: URL) -> String {
        let config = (try? Config.load()) ?? Config()
        let folders = (config.projects ?? [:]).filter { $0.value.image == image.path }.keys.sorted().map { URL(fileURLWithPath: $0).lastPathComponent }
        if !folders.isEmpty {
            return "\(MainApp.displayName) - \(folders.prefix(2).joined(separator: ", "))"
        }
        if config.defaultImage == image.path {
            return "\(MainApp.displayName) - default"
        }
        return MainApp.displayName
    }

    private static func existingName(of app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return info["CFBundleDisplayName"] as? String
    }

    private static func embeddedBinaryHash(of app: URL) -> String? {
        let infoUrl = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoUrl),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return info[_binaryHashKey] as? String
    }

    // codesign rewrites the binary copied into an .app, so inside the main app the hash of the CLI it was
    // built from comes from Info.plist; otherwise the app and the CLI would keep rebuilding each other's helpers.
    private static func currentBinaryHash() throws -> String {
        if let hash = Bundle.main.object(forInfoDictionaryKey: _binaryHashKey) as? String {
            return hash
        }
        return try sha256Hex(of: try currentExecutable())
    }

    private static func currentExecutable() throws -> URL {
        guard let url = Bundle.main.executableURL else {
            throw CliError("cannot locate the iconotify executable")
        }
        return url.resolvingSymlinksInPath()
    }
}
