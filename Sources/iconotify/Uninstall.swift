import AppKit
import Foundation

// Removes everything iconotify created. User images outside its own folders are never touched.
enum Uninstall {
    private static let _lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    static func run(yes: Bool) throws {
        let fileManager = FileManager.default
        let binaries = installedBinaries()
        let apps = ([Paths.mainApp, Paths.legacyMainApp] + helperApps()).filter { fileManager.fileExists(atPath: $0.path) }
        let folders = [Paths.supportDir, Paths.configFile.deletingLastPathComponent()].filter { fileManager.fileExists(atPath: $0.path) }
        let tools = AiTools.ids.filter { toolFiles($0).contains(where: mentionsIconotify) }
        let zprofile = Paths.home.appendingPathComponent(".zprofile")
        // install.sh writes $HOME/.local/bin or $PREFIX as given, which may differ from the resolved path.
        let prefixes = binaries.flatMap { [$0.deletingLastPathComponent(), $0.resolvingSymlinksInPath().deletingLastPathComponent()] }
            + [Paths.home.appendingPathComponent(".local/bin")]
        let pathLines = Set(prefixes.map { pathLine(for: $0) }).filter { line in
            return zprofileLines(zprofile).contains(line)
        }.sorted()

        if binaries.isEmpty && apps.isEmpty && folders.isEmpty && tools.isEmpty && pathLines.isEmpty {
            print("Nothing to remove: iconotify is not installed under \(Paths.home.path).")
            return
        }
        print("This removes:")
        for item in binaries + [Paths.mainApp, Paths.legacyMainApp].filter({ apps.contains($0) }) + folders {
            print("  \(item.path)")
        }
        for id in tools {
            print("  the iconotify hooks and instructions in \(AiTools.name(id)) (a backup is written first)")
        }
        for line in pathLines {
            print("  this line in \(zprofile.path) (a backup is written first):\n    \(line)")
        }
        print("Images you picked from other folders are not touched.")
        guard yes || Setup.confirm("Uninstall Icon Notify?", default: false, interactive: true) else {
            print("Nothing removed.")
            return
        }

        quitRunningApps()
        for app in apps {
            _ = try? Shell.run(_lsregister, ["-u", app.path])
        }
        for id in tools {
            try AiTools.disconnect(id)
            print("Removed the iconotify entries from \(AiTools.name(id))")
        }
        if !pathLines.isEmpty {
            try removeLines(pathLines, from: zprofile)
            print("Removed the PATH line from \(zprofile.path)")
        }
        for item in binaries + [Paths.mainApp, Paths.legacyMainApp] + folders where fileManager.fileExists(atPath: item.path) {
            try fileManager.removeItem(at: item)
            print("Removed \(item.path)")
        }
        // The skills folder is left behind empty when the iconotify skill was its only entry.
        let skills = Paths.home.appendingPathComponent(".claude/skills")
        if (try? fileManager.contentsOfDirectory(atPath: skills.path))?.isEmpty == true {
            try? fileManager.removeItem(at: skills)
        }
        print("""

        Icon Notify is uninstalled.
        macOS may still list "Icon Notify" entries under System Settings > Notifications until you restart
        (or log out and back in); they go away by themselves once their apps are gone.
        """)
    }

    // The running CLI unless it sits inside an app bundle or a build folder, plus the default install location.
    private static func installedBinaries() -> [URL] {
        var binaries: [URL] = []
        if let running = Bundle.main.executableURL?.standardizedFileURL,
           !running.path.contains(".app/"), !running.path.contains("/.build/") {
            binaries.append(running)
        }
        let standard = Paths.home.appendingPathComponent(".local/bin/iconotify")
        let known = binaries.map { $0.resolvingSymlinksInPath().path }
        if FileManager.default.fileExists(atPath: standard.path) && !known.contains(standard.resolvingSymlinksInPath().path) {
            binaries.append(standard)
        }
        return binaries
    }

    private static func helperApps() -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(at: Paths.appsDir, includingPropertiesForKeys: nil)) ?? []
        return contents.filter { $0.pathExtension == "app" }
    }

    private static func toolFiles(_ id: String) -> [URL] {
        return AiTools.files(id) + [AiTools.instructionsFile(id)]
    }

    private static func mentionsIconotify(_ file: URL) -> Bool {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        return text.contains("iconotify")
    }

    // Exactly what install.sh appends.
    private static func pathLine(for prefix: URL) -> String {
        return "export PATH=\"\(prefix.path):$PATH\""
    }

    private static func zprofileLines(_ file: URL) -> [String] {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        return text.components(separatedBy: "\n")
    }

    // Also drops the blank line install.sh writes before the export.
    private static func removeLines(_ targets: [String], from file: URL) throws {
        try ClaudeHooks.backup(file)
        var lines = zprofileLines(file)
        for target in targets {
            guard let index = lines.firstIndex(of: target) else {
                continue
            }
            let start = index > 0 && lines[index - 1].isEmpty ? index - 1 : index
            lines.removeSubrange(start...index)
        }
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    // Only copies installed under this HOME, so an uninstall in a test HOME never quits the real app.
    private static func quitRunningApps() {
        let ownFolders = [Paths.mainApp.path, Paths.legacyMainApp.path, Paths.appsDir.path]
        for app in NSWorkspace.shared.runningApplications {
            guard let path = app.bundleURL?.standardizedFileURL.path,
                  ownFolders.contains(where: { path.hasPrefix($0) }) else {
                continue
            }
            app.terminate()
        }
    }
}
