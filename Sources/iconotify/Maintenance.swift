import Foundation

// Connect and disconnect for the AI tools, shared by the CLI and the app's Settings window.
enum AiTools {
    static let ids = ["claude", "codex", "gemini"]
    private static let _hookCommand = "iconotify notify --hook"

    static func name(_ id: String) -> String {
        switch id {
        case "claude":
            return "Claude Code"
        case "codex":
            return "Codex"
        default:
            return "Gemini CLI"
        }
    }

    // The first file is the one Connect writes; Claude Code hooks may also sit in settings.local.json.
    static func files(_ id: String, override: String? = nil) -> [URL] {
        if let override {
            return [URL(fileURLWithPath: Paths.normalize(override))]
        }
        let home = Paths.home
        switch id {
        case "claude":
            return [home.appendingPathComponent(".claude/settings.json"), home.appendingPathComponent(".claude/settings.local.json")]
        case "codex":
            return [home.appendingPathComponent(".codex/config.toml")]
        default:
            return [home.appendingPathComponent(".gemini/settings.json")]
        }
    }

    private static var _installed: [String: Bool] = [:]
    private static let _installLock = NSLock()

    static func installDocs(_ id: String) -> String {
        switch id {
        case "claude":
            return "https://docs.anthropic.com/en/docs/claude-code"
        case "codex":
            return "https://github.com/openai/codex"
        default:
            return "https://github.com/google-gemini/gemini-cli"
        }
    }

    // Only a found binary counts; a leftover config folder does not. A GUI app gets a minimal PATH,
    // so the login shell and the usual install folders are checked too. Cached for the session.
    static func installed(_ id: String) -> Bool {
        _installLock.lock()
        defer {
            _installLock.unlock()
        }
        if let known = _installed[id] {
            return known
        }
        let home = Paths.home.path
        var folders = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
        for nodeRoot in ["\(home)/.nvm/versions/node", "\(home)/.local/share/fnm/node-versions", "\(home)/Library/Application Support/fnm/node-versions"] {
            for version in (try? FileManager.default.contentsOfDirectory(atPath: nodeRoot)) ?? [] {
                folders += ["\(nodeRoot)/\(version)/bin", "\(nodeRoot)/\(version)/installation/bin"]
            }
        }
        var found = folders.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(id)") }
        if !found {
            found = (try? Shell.run("/bin/zsh", ["-lc", "command -v \(id)"])) != nil
        }
        _installed[id] = found
        return found
    }

    static func skillInstalled() -> Bool {
        return FileManager.default.fileExists(atPath: instructionsFile("claude").path)
    }

    // Connect never creates a tool's own folder: a missing one means the tool was never set up here.
    static func requireFolder(of file: URL, tool id: String) throws {
        let folder = file.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw CliError("\(folder.path) does not exist. Install \(name(id)) and run it once first (\(installDocs(id))).")
        }
    }

    static func connected(_ id: String, override: String? = nil) -> Bool {
        return files(id, override: override).contains { file in
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            return text.contains(id == "codex" ? "\"iconotify\"" : "iconotify notify")
        }
    }

    static func connect(_ id: String, override: String? = nil) throws {
        let file = files(id, override: override)[0]
        if override == nil && !installed(id) {
            throw CliError("\(name(id)) is not installed. See \(installDocs(id))")
        }
        try requireFolder(of: file, tool: id)
        switch id {
        case "claude":
            try ClaudeHooks.merge(into: file, events: ["Stop", "Notification"], command: _hookCommand, interactive: false)
        case "codex":
            try CodexNotify.merge(into: file, interactive: false)
        default:
            try ClaudeHooks.merge(into: file, events: ["AfterAgent", "Notification"], command: _hookCommand, interactive: false)
        }
        try installInstructions(id, override: override)
    }

    // Lives beside the tool's settings file: a Claude Code skill, or a marked block in AGENTS.md / GEMINI.md.
    static func instructionsFile(_ id: String, override: String? = nil) -> URL {
        let folder = files(id, override: override)[0].deletingLastPathComponent()
        switch id {
        case "claude":
            return folder.appendingPathComponent("skills/iconotify/SKILL.md")
        case "codex":
            return folder.appendingPathComponent("AGENTS.md")
        default:
            return folder.appendingPathComponent("GEMINI.md")
        }
    }

    static func installInstructions(_ id: String, override: String? = nil) throws {
        let file = instructionsFile(id, override: override)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if id == "claude" {
            try AgentGuide.instructions(skill: true).write(to: file, atomically: true, encoding: .utf8)
            print("   Installed the iconotify skill: \(file.path)")
            return
        }
        var text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        if FileManager.default.fileExists(atPath: file.path) {
            try ClaudeHooks.backup(file)
        }
        text = withoutBlock(text)
        if !text.isEmpty {
            text += text.hasSuffix("\n") ? "\n" : "\n\n"
        }
        try (text + AgentGuide.instructions(skill: false)).write(to: file, atomically: true, encoding: .utf8)
        print("   Added iconotify instructions to \(file.path)")
    }

    // Removes exactly what installInstructions added. Returns whether anything changed.
    static func removeInstructions(_ id: String, override: String? = nil) throws -> Bool {
        let file = instructionsFile(id, override: override)
        if id == "claude" {
            let folder = file.deletingLastPathComponent()
            guard FileManager.default.fileExists(atPath: file.path) else {
                return false
            }
            try FileManager.default.removeItem(at: folder)
            return true
        }
        guard let text = try? String(contentsOf: file, encoding: .utf8), text.contains(AgentGuide.beginMarker) else {
            return false
        }
        try ClaudeHooks.backup(file)
        let rest = withoutBlock(text)
        // A file that only ever held the block was created by Connect.
        if rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try FileManager.default.removeItem(at: file)
            return true
        }
        try rest.write(to: file, atomically: true, encoding: .utf8)
        return true
    }

    // Also drops the blank line installInstructions put before the block.
    private static func withoutBlock(_ text: String) -> String {
        guard let begin = text.range(of: AgentGuide.beginMarker),
              let end = text.range(of: AgentGuide.endMarker, range: begin.upperBound..<text.endIndex) else {
            return text
        }
        var lower = begin.lowerBound
        var upper = end.upperBound
        if upper < text.endIndex && text[upper] == "\n" {
            upper = text.index(after: upper)
        }
        if text[..<lower].hasSuffix("\n\n") {
            lower = text.index(before: lower)
        }
        return text.replacingCharacters(in: lower..<upper, with: "")
    }

    // Removes only iconotify entries and keeps every other key and hook. Returns how many files changed.
    @discardableResult
    static func disconnect(_ id: String, override: String? = nil) throws -> Int {
        var changed = try removeInstructions(id, override: override) ? 1 : 0
        for file in files(id, override: override) {
            if id == "codex" {
                changed += try CodexNotify.remove(from: file) ? 1 : 0
                continue
            }
            guard let data = try? Data(contentsOf: file),
                  var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  var hooks = root["hooks"] as? [String: Any] else {
                continue
            }
            var removed = 0
            for (event, value) in hooks {
                guard var groups = value as? [[String: Any]] else {
                    continue
                }
                removed += ClaudeHooks.remove(from: &groups) { command in
                    return command.contains("iconotify notify")
                }
                hooks[event] = groups.isEmpty ? nil : groups
            }
            if removed == 0 {
                continue
            }
            try ClaudeHooks.backup(file)
            root["hooks"] = hooks.isEmpty ? nil : hooks
            try ClaudeHooks.write(root, to: file, original: data)
            changed += 1
        }
        return changed
    }
}

enum Cleanup {
    // Copied images and helper apps that neither the config nor the built-in icon uses.
    static func unusedFiles() throws -> [URL] {
        let images = try usedImages()
        let keptHashes = Set(images.compactMap { image in
            return (try? sha256Hex(of: URL(fileURLWithPath: image))).map { String($0.prefix(12)) }
        })
        var unused = try unusedImages()
        for file in contents(of: Paths.appsDir) where file.lastPathComponent.hasPrefix("iconotify-") {
            let hash = file.lastPathComponent.dropFirst("iconotify-".count).prefix { $0 != "." }
            if !keptHashes.contains(String(hash)) {
                unused.append(file)
            }
        }
        return unused
    }

    // Copied images that neither the default, a project nor the built-in icon uses.
    static func unusedImages() throws -> [URL] {
        let kept = Set(try usedImages().map { Paths.normalize($0) })
        return contents(of: Paths.imagesDir).filter { file in
            return !kept.contains(Paths.normalize(file.path))
        }
    }

    private static func usedImages() throws -> [String] {
        let config = try Config.load()
        var images = (config.projects ?? [:]).values.compactMap { $0.image }
        if let image = config.defaultImage {
            images.append(image)
        }
        images.append(try Images.builtinImage().path)
        return images
    }

    static func delete(_ files: [URL]) throws {
        for file in files {
            try FileManager.default.removeItem(at: file)
        }
    }

    // Hidden staging folders belong to a build in progress and are left alone.
    private static func contents(of folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.path < $1.path }
    }
}
