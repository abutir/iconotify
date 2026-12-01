import Foundation

enum Setup {
    private static let _authorizationWaitMs = 120_000
    private static let _hookCommand = "iconotify notify --hook"

    static func run(_ parsed: ParsedArguments) throws {
        let interactive = !parsed.flags.contains("--yes")
        let config = try Config.load()

        print("Icon Notify setup (press Enter to accept the default in brackets)\n")

        let currentIcon = config.defaultImage ?? "built-in"
        let icon = parsed.options["--icon"] ?? ask("1. Default icon, a file path or http(s) URL", default: currentIcon, interactive: interactive)
        if icon != currentIcon {
            print("   Default icon: \(try Cli.setImage(icon, project: nil).path)")
        }

        print("\n2. Sounds. Available: \(Sounds.available().joined(separator: ", ")), none")
        let done = try Sounds.validate(parsed.options["--done"] ?? ask("   Sound when Claude finishes (done)", default: config.sounds?["done"] ?? "Glass", interactive: interactive))
        let action = try Sounds.validate(parsed.options["--action"] ?? ask("   Sound when Claude needs you (action)", default: config.sounds?["action"] ?? "Ping", interactive: interactive))
        try Cli.setSound(done, for: "done")
        try Cli.setSound(action, for: "action")

        let home = Paths.home
        print("\n3. AI tools")
        if !parsed.flags.contains("--no-claude") {
            let claudeDir = home.appendingPathComponent(".claude")
            var file = parsed.options["--claude-settings"].map { URL(fileURLWithPath: Paths.normalize($0)) }
            if file == nil && AiTools.installed("claude") && confirm("   Add Claude Code hooks?", default: true, interactive: interactive) {
                let choice = ask("   Which file: 1) ~/.claude/settings.json  2) ~/.claude/settings.local.json", default: "1", interactive: interactive)
                file = claudeDir.appendingPathComponent(choice == "2" ? "settings.local.json" : "settings.json")
            }
            if file == nil && !AiTools.installed("claude") {
                print("   Claude Code is not installed; skipped.")
            }
            if let file {
                try AiTools.requireFolder(of: file, tool: "claude")
                try ClaudeHooks.merge(into: file, events: ["Stop", "Notification"], command: _hookCommand, interactive: interactive)
                try AiTools.installInstructions("claude", override: file.path)
            }
        }
        if !parsed.flags.contains("--no-codex") {
            var file = parsed.options["--codex-config"].map { URL(fileURLWithPath: Paths.normalize($0)) }
            if file == nil && AiTools.installed("codex") && confirm("   Codex found. Add iconotify as its notify command?", default: true, interactive: interactive) {
                file = home.appendingPathComponent(".codex/config.toml")
            }
            if let file {
                try AiTools.requireFolder(of: file, tool: "codex")
                try CodexNotify.merge(into: file, interactive: interactive)
                try AiTools.installInstructions("codex", override: file.path)
            }
        }
        if !parsed.flags.contains("--no-gemini") {
            var file = parsed.options["--gemini-settings"].map { URL(fileURLWithPath: Paths.normalize($0)) }
            if file == nil && AiTools.installed("gemini") && confirm("   Gemini CLI found. Add iconotify hooks?", default: true, interactive: interactive) {
                file = home.appendingPathComponent(".gemini/settings.json")
            }
            if let file {
                try AiTools.requireFolder(of: file, tool: "gemini")
                try ClaudeHooks.merge(into: file, events: ["AfterAgent", "Notification"], command: _hookCommand, interactive: interactive)
                try AiTools.installInstructions("gemini", override: file.path)
            }
        }

        print("\n4. Sending a test banner. If macOS asks, click Allow on the \"Icon Notify\" (or older \"iconotify\") prompt.")
        let project = FileManager.default.currentDirectoryPath
        let (_, app) = try Cli.helper(forProject: project, sound: done)
        try? FileManager.default.removeItem(at: HelperStatus.file(for: app))
        try Cli.post(title: "Icon Notify", message: "Setup works", sound: done, project: project, cwd: project, warn: false, event: "manual", source: "Icon Notify")
        let status = Doctor.waitForStatus(of: app, timeoutMs: _authorizationWaitMs) { status in
            return status.authorizationStatus != "notDetermined"
        }
        if status == nil {
            print("   No answer within \(_authorizationWaitMs) ms.")
        }
        print("\nChecklist:")
        let problems = try Doctor.run(project: project)
        print(problems == 0 ? "\nAll set." : "\nFix the items above, then run `iconotify doctor` again.")

        print("\nOpen the Icon Notify app any time with `iconotify app` to pick icons and sounds per project.")
    }

    private static func ask(_ question: String, default value: String, interactive: Bool) -> String {
        guard interactive else {
            return value
        }
        print("\(question) [\(value)]: ", terminator: "")
        fflush(stdout)
        let answer = (readLine() ?? "").trimmingCharacters(in: .whitespaces)
        return answer.isEmpty ? value : answer
    }

    static func confirm(_ question: String, default value: Bool, interactive: Bool) -> Bool {
        guard interactive else {
            return value
        }
        print("\(question) [\(value ? "Y/n" : "y/N")]: ", terminator: "")
        fflush(stdout)
        let answer = (readLine() ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if answer.isEmpty {
            return value
        }
        return answer.hasPrefix("y")
    }
}

// Claude Code and Gemini CLI share this settings.json hooks shape.
enum ClaudeHooks {
    private static let _legacyMarkers = ["osascript", "afplay", "terminal-notifier"]

    static func merge(into file: URL, events: [String], command: String, interactive: Bool) throws {
        var root: [String: Any] = [:]
        var original: Data?
        if FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CliError("\(file.path) is not a JSON object; left unchanged")
            }
            root = parsed
            original = data
            try backup(file)
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var summary: [String] = []
        for event in events {
            var groups = hooks[event] as? [[String: Any]] ?? []
            let replaced = remove(from: &groups) { hookCommand in
                return hookCommand.contains("iconotify notify")
            }
            let legacy = commands(in: groups).filter { hookCommand in
                return _legacyMarkers.contains { hookCommand.contains($0) }
            }
            if !legacy.isEmpty {
                print("   Old notification hooks in \(event):")
                for hookCommand in legacy {
                    print("     \(hookCommand)")
                }
                if Setup.confirm("   Remove them so you do not get two notifications?", default: false, interactive: interactive) {
                    let removed = remove(from: &groups) { hookCommand in
                        return legacy.contains(hookCommand)
                    }
                    summary.append("- \(event): removed \(removed) old hook(s)")
                }
            }
            groups.append(["hooks": [["type": "command", "command": command]]])
            hooks[event] = groups
            summary.append(replaced > 0 ? "~ \(event): replaced the iconotify hook" : "+ \(event): \(command)")
        }
        root["hooks"] = hooks

        try write(root, to: file, original: original)
        print("   Updated \(file.path):")
        for line in summary {
            print("     \(line)")
        }
    }

    // Writes like JSON.stringify(value, null, 2) and keeps the key order of the original text,
    // so a file tracked in git only shows the hook lines that changed.
    // shortcut: hand-formatted layout (inline arrays, 4-space indent, \u escapes) is normalized, upgrade to text edits if users report it.
    static func write(_ root: [String: Any], to file: URL, original: Data?) throws {
        let text = original.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        var output = ""
        try serialize(root, path: "", indent: "", order: keyOrder(of: text), into: &output)
        if text.isEmpty || text.hasSuffix("\n") {
            output += "\n"
        }
        try Data(output.utf8).write(to: file, options: .atomic)
    }

    // Keys of every object in the order they appear, by path ("hooks/Stop/0" with \u{1} separators).
    private static func keyOrder(of text: String) -> [String: [String]] {
        struct Frame {
            var path: String
            var isObject: Bool
            var index = 0
            var key = ""
            var awaitingKey: Bool
        }
        var order: [String: [String]] = [:]
        var stack: [Frame] = []
        let chars = Array(text.unicodeScalars)
        var position = 0
        while position < chars.count {
            let char = chars[position]
            switch char {
            case "{", "[":
                let path = stack.last.map { frame in
                    return frame.path + "\u{1}" + (frame.isObject ? frame.key : String(frame.index))
                } ?? ""
                stack.append(Frame(path: path, isObject: char == "{", awaitingKey: char == "{"))
            case "}", "]":
                stack.removeLast()
            case ",":
                if stack.last?.isObject == true {
                    stack[stack.count - 1].awaitingKey = true
                } else if !stack.isEmpty {
                    stack[stack.count - 1].index += 1
                }
            case "\"":
                let start = position
                position += 1
                while chars[position] != "\"" {
                    position += chars[position] == "\\" ? 2 : 1
                }
                if stack.last?.awaitingKey == true {
                    var literal = String.UnicodeScalarView()
                    literal.append(contentsOf: chars[start...position])
                    let key = (try? JSONSerialization.jsonObject(with: Data(String(literal).utf8), options: .fragmentsAllowed)) as? String ?? ""
                    order[stack[stack.count - 1].path, default: []].append(key)
                    stack[stack.count - 1].key = key
                    stack[stack.count - 1].awaitingKey = false
                }
            default:
                break
            }
            position += 1
        }
        return order
    }

    private static func serialize(_ value: Any, path: String, indent: String, order: [String: [String]], into output: inout String) throws {
        let inner = indent + "  "
        if let object = value as? [String: Any], !object.isEmpty {
            let known = (order[path] ?? []).filter { key in
                return object[key] != nil
            }
            let added = object.keys.filter { key in
                return !known.contains(key)
            }
            let keys = known + added.sorted()
            output += "{\n"
            for (offset, key) in keys.enumerated() {
                output += inner
                try serialize(key, path: path, indent: inner, order: order, into: &output)
                output += ": "
                try serialize(object[key]!, path: path + "\u{1}" + key, indent: inner, order: order, into: &output)
                output += offset < keys.count - 1 ? ",\n" : "\n"
            }
            output += indent + "}"
            return
        }
        if let array = value as? [Any], !array.isEmpty {
            output += "[\n"
            for (offset, element) in array.enumerated() {
                output += inner
                try serialize(element, path: path + "\u{1}" + String(offset), indent: inner, order: order, into: &output)
                output += offset < array.count - 1 ? ",\n" : "\n"
            }
            output += indent + "]"
            return
        }
        // Scalars and empty containers: Foundation already formats them like JSON.stringify.
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        output += String(decoding: data, as: UTF8.self)
    }

    static func backup(_ file: URL) throws {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = file.path + ".bak-" + formatter.string(from: Date())
        var backup = URL(fileURLWithPath: base)
        var index = 1
        // Two changes within the same second must not collide.
        while FileManager.default.fileExists(atPath: backup.path) {
            backup = URL(fileURLWithPath: "\(base)-\(index)")
            index += 1
        }
        try FileManager.default.copyItem(at: file, to: backup)
        print("   Backup: \(backup.path)")
    }

    private static func commands(in groups: [[String: Any]]) -> [String] {
        return groups.flatMap { group in
            return (group["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
        }
    }

    // Removes matching hook entries and drops groups that end up empty. Returns how many were removed.
    static func remove(from groups: inout [[String: Any]], where matches: (String) -> Bool) -> Int {
        var removed = 0
        groups = groups.compactMap { group in
            guard let entries = group["hooks"] as? [[String: Any]] else {
                return group
            }
            let kept = entries.filter { entry in
                return !matches(entry["command"] as? String ?? "")
            }
            removed += entries.count - kept.count
            if kept.isEmpty && !entries.isEmpty {
                return nil
            }
            var updated = group
            updated["hooks"] = kept
            return updated
        }
        return removed
    }
}

// Codex runs `notify` with the JSON payload as its last argument after each finished turn.
enum CodexNotify {
    static let line = #"notify = ["iconotify", "notify", "--hook"]"#

    static func merge(into file: URL, interactive: Bool) throws {
        var lines: [String] = []
        if FileManager.default.fileExists(atPath: file.path) {
            lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            try ClaudeHooks.backup(file)
        }
        if let range = notifyRange(in: lines) {
            let (start, end) = (range.lowerBound, range.upperBound)
            let existing = lines[start...end].joined(separator: "\n")
            if !existing.contains("iconotify") {
                print("   \(file.path) already has:\n     \(existing)")
                guard Setup.confirm("   Replace it with iconotify?", default: false, interactive: interactive) else {
                    print("   Left \(file.path) unchanged")
                    return
                }
            }
            lines.replaceSubrange(start...end, with: [line])
        } else {
            lines.insert(line, at: 0)
        }
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        print("   Updated \(file.path): \(line)")
    }

    // Removes the notify line only when it runs iconotify. Returns whether the file changed.
    static func remove(from file: URL) throws -> Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            return false
        }
        var lines = text.components(separatedBy: "\n")
        guard let range = notifyRange(in: lines), lines[range].joined().contains("iconotify") else {
            return false
        }
        try ClaudeHooks.backup(file)
        lines.removeSubrange(range)
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        return true
    }

    // Top-level keys must come before the first [table] header; the array may span several lines.
    private static func notifyRange(in lines: [String]) -> ClosedRange<Int>? {
        let firstTable = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("[") } ?? lines.count
        guard let start = lines[..<firstTable].firstIndex(where: { $0.range(of: #"^\s*notify\s*="#, options: .regularExpression) != nil }) else {
            return nil
        }
        var end = start
        while end < firstTable - 1 && !lines[start...end].joined().contains("]") {
            end += 1
        }
        return start...end
    }
}
