import Foundation

enum Cli {
    static let usage = """
    Usage:
      iconotify setup [--yes] [--icon <path|url>] [--done <sound>] [--action <sound>]
                      [--claude-settings <file>] [--no-claude]
      iconotify icon set <image.png|jpg|http(s) URL> [--project <path>]
      iconotify icon list
      iconotify icon remove [--project <path>]
      iconotify icon reset          (back to the built-in Icon Notify icon)
      iconotify sound set <done|action|default> <name|none> [--project <path>]
      iconotify sound list
      iconotify notify --message <message> [--title <title>] [--event <done|action>] [--source <name>]
                       [--sound <name|none>] [--project <path>]
      iconotify notify --hook [--source <name>] [--sound <name|none>]
                       (reads Claude Code, Codex or Gemini CLI hook JSON from stdin or the last argument)
      iconotify doctor [--project <path>]
      iconotify project disable|enable [--project <path>]
      iconotify history [--project <path>]
      iconotify history clear [--project <path>] [--yes]
      iconotify clean [--yes]
      iconotify uninstall [--yes]   (removes the app, the CLI, its data and its AI tool entries)
      iconotify config get [<key>]
      iconotify config set <key> <value>
      iconotify connect|disconnect <claude|codex|gemini> [--file <settings file>]
      iconotify app
      iconotify agent-prompt [--copy]
      iconotify agent-guide         (command reference for AI agents)
      iconotify status [<path> | --project <path>] [--json]

    --json works with status, icon list, sound list, history, doctor and config get.
    --project for icon, sound, project and history commands resolves to the project root.

    Without --project, `icon set` and `icon remove` act on the default image.
    `notify` and `doctor` use the current folder as the project when --project is omitted.
    Sounds: hook Stop uses `done`, hook Notification uses `action`, plain notify uses
    `default`. A project's own sound wins over the global one, the closest folder first.
    An explicit --sound always wins; `none` means silent. The title defaults to
    "<source> - <project folder>" (see `config set title-format`).
    Sub-folders count as their project: the closest configured folder above them,
    else the git root (worktrees group with their repo), else the folder itself.
    Config keys: \(AppSettings.keys.joined(separator: ", ")).
    """

    static func run(arguments: [String]) -> Int32 {
        if arguments.contains("--hook") {
            return runHook(arguments: arguments)
        }
        do {
            var parsed = try ParsedArguments(arguments)
            if ["icon", "sound"].contains(parsed.positional.first ?? ""), let project = parsed.options["--project"] {
                parsed.options["--project"] = ProjectResolver.resolve(project, config: try Config.load())
            }
            let json = parsed.flags.contains("--json")
            if parsed.flags.contains("--help") || parsed.positional.isEmpty {
                print(usage)
                return parsed.flags.contains("--help") ? 0 : 1
            }
            switch (parsed.positional[0], parsed.positional.count > 1 ? parsed.positional[1] : "") {
            case ("setup", _):
                try Setup.run(parsed)
            case ("icon", "set"):
                try iconSet(parsed)
            case ("icon", "list"):
                try iconList(json: json)
            case ("icon", "remove"):
                try iconRemove(parsed)
            case ("icon", "reset"):
                try iconRemove(try ParsedArguments(["icon", "remove"]))
            case ("project", "disable"), ("project", "enable"):
                let config = try Config.load()
                let project = ProjectResolver.resolve(parsed.options["--project"] ?? FileManager.default.currentDirectoryPath, config: config)
                try setEnabled(parsed.positional[1] == "enable", project: project)
                print("\(project): notifications \(parsed.positional[1] == "enable" ? "on" : "off")")
            case ("history", "clear"):
                try historyClear(parsed)
            case ("history", _):
                try historyList(parsed, json: json)
            case ("status", _):
                try status(parsed.options["--project"] ?? (parsed.positional.count > 1 ? parsed.positional[1] : FileManager.default.currentDirectoryPath), json: json)
            case ("agent-guide", _):
                print(AgentGuide.text)
            case ("clean", _):
                try clean(yes: parsed.flags.contains("--yes"))
            case ("uninstall", _):
                try Uninstall.run(yes: parsed.flags.contains("--yes"))
            case ("config", _):
                try configCommand(parsed)
            case ("connect", _), ("disconnect", _):
                try connect(parsed)
            case ("sound", "set"):
                try soundSet(parsed)
            case ("sound", "list"):
                try soundList(json: json)
            case ("notify", _):
                try notify(parsed)
            case ("app", _):
                try MainApp.open(project: nil)
            case ("agent-prompt", _):
                try agentPrompt(copy: parsed.flags.contains("--copy"))
            case ("__open-project", _):
                try MainApp.open(project: parsed.positional.count > 1 ? Paths.normalize(parsed.positional[1]) : nil)
            case ("__install-app", _):
                print("Installed \(try HelperApp.installMainApp().path)")
            case ("doctor", _):
                let project = parsed.options["--project"] ?? FileManager.default.currentDirectoryPath
                var lines: [String] = []
                let problems = try Doctor.run(project: project) { line in
                    if json {
                        lines.append(line)
                    } else {
                        print(line)
                    }
                }
                if json {
                    printJson(["problems": problems, "lines": lines])
                }
                return problems == 0 ? 0 : 1
            default:
                throw CliError("unknown command\n\n\(usage)")
            }
            return 0
        } catch {
            printError("\(error)")
            return 1
        }
    }

    // Resolves the image and its helper bundle for a project folder.
    static func helper(forProject project: String, sound: String? = nil) throws -> (URL, URL) {
        let config = try Config.load()
        let image: URL
        if let assigned = config.image(forProject: project) {
            image = URL(fileURLWithPath: assigned)
        } else {
            image = try Images.builtinImage()
        }
        return (image, try HelperApp.ensure(image: image, sound: sound))
    }

    // Without a project this sets the default image. The helper is built now so the next banner is ready.
    static func setImage(_ source: String, project: String?) throws -> URL {
        let image = try Images.importImage(from: source)
        // The images folder doubles as the recent icons list, ordered by modification date.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: image.path)
        _ = try HelperApp.ensure(image: image)
        var config = try Config.load()
        if let project {
            config.updateProject(Paths.normalize(project)) { settings in
                settings.image = image.path
            }
        } else {
            config.defaultImage = image.path
        }
        try config.save()
        return image
    }

    // A global nil or "none" is silent. For a project, nil inherits and "none" is silent.
    static func setSound(_ sound: String?, for event: String, project: String? = nil) throws {
        var config = try Config.load()
        if let project {
            config.updateProject(Paths.normalize(project)) { settings in
                var sounds = settings.sounds ?? [:]
                sounds[event] = sound
                settings.sounds = sounds.isEmpty ? nil : sounds
            }
        } else {
            var sounds = config.sounds ?? [:]
            sounds[event] = sound == Sounds.silent ? nil : sound
            config.sounds = sounds.isEmpty ? nil : sounds
        }
        try config.save()
    }

    // Enabling drops the explicit switch unless a disabled parent still needs overriding.
    static func setEnabled(_ enabled: Bool, project: String) throws {
        var config = try Config.load()
        config.updateProject(project) { settings in
            settings.enabled = enabled ? nil : false
        }
        if enabled && !config.isEnabled(project: project) {
            config.updateProject(project) { settings in
                settings.enabled = true
            }
        }
        try config.save()
    }

    static func defaultTitle(source: String, project: String, format: String, chatTitle: String? = nil) -> String {
        let name = chatTitle.flatMap { $0.isEmpty ? nil : $0 } ?? URL(fileURLWithPath: Paths.normalize(project)).lastPathComponent
        switch format {
        case "project":
            return name
        case "tool":
            return source
        default:
            return "\(source) - \(name)"
        }
    }

    @discardableResult
    static func post(title: String, message: String, sound: String?, project: String, cwd: String, warn: Bool, event: String, source: String?, chatTitle: String? = nil) throws -> URL? {
        let project = Paths.normalize(project)
        let config = try Config.load()
        let settings = config.app
        let message = HookEvent.clip(message, limit: settings.messageLimit)
        let session = TerminalSession.capture()
        var entry = HistoryEntry(project: project, cwd: Paths.normalize(cwd), title: title, message: message, event: event, source: source, timestamp: Date(), chatTitle: chatTitle)
        entry.hostBundle = session.bundle
        entry.tty = session.tty
        entry.termSession = session.termSession
        // Muted: no banner and no sound, but the entry is kept so the user can see what was held back.
        if settings.isPaused || !config.isEnabled(project: project) {
            if settings.recordsHistory {
                var muted = entry
                muted.muted = true
                try? History.record(muted, limit: settings.historySize)
            }
            return nil
        }
        let (_, app) = try helper(forProject: project, sound: sound)
        if warn, let status = HelperStatus.read(for: app) {
            if status.authorizationStatus == "denied" {
                printError("warning: notifications are turned off for this icon; run `iconotify doctor`")
            } else if status.alertStyle == "none" {
                printError("warning: the alert style for this icon is None, so no banner shows; run `iconotify doctor`")
            } else if sound != nil && status.soundSetting == "disabled" {
                printError("warning: sounds are turned off for this icon; run `iconotify doctor`")
            }
        }
        try FileManager.default.createDirectory(at: Paths.supportDir, withIntermediateDirectories: true)
        var helperArguments = ["--title", title, "--message", message, "--project", project] + session.helperArguments
        if let sound {
            helperArguments += ["--sound", sound]
        }
        // -n: a fresh instance per banner; -g: never steal focus. The helper's stderr goes to a log
        // because LaunchServices detaches it from this terminal.
        try Shell.run("/usr/bin/open", ["-n", "-g", "--env", "HOME=\(Paths.home.path)", "--stderr", Paths.helperLog.path, "-a", app.path, "--args"] + helperArguments)
        if settings.recordsHistory {
            try? History.record(entry, limit: settings.historySize)
        }
        return app
    }

    private static func iconSet(_ parsed: ParsedArguments) throws {
        guard parsed.positional.count == 3 else {
            throw CliError("usage: iconotify icon set <image|url> [--project <path>]")
        }
        let project = parsed.options["--project"]
        let image = try setImage(parsed.positional[2], project: project)
        print(project == nil ? "Default icon: \(image.path)" : "Icon for \(Paths.normalize(project!)): \(image.path)")
    }

    static func printJson(_ value: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        print(String(decoding: data, as: UTF8.self))
    }

    private static func status(_ path: String, json: Bool) throws {
        let config = try Config.load()
        let project = ProjectResolver.resolve(path, config: config)
        let image = config.imageSource(forProject: project)
        var sounds: [String: Any] = [:]
        for event in ["done", "action"] {
            let source = config.soundSource(event: event, project: project)
            sounds[event] = ["name": source?.name ?? Sounds.silent, "from": source?.folder ?? (source == nil ? "nothing set" : "global")]
        }
        let history = History.load(config: config)
        let last = history.last { $0.project == project }
        let state: [String: Any] = [
            "project": project,
            "name": history.displayName(for: project),
            "folder": Paths.normalize(path),
            "icon": ["path": image?.path ?? ((try? Images.builtinImage().path) ?? ""), "from": image.map { $0.folder ?? "default icon" } ?? "built-in icon"],
            "sounds": sounds,
            "enabled": config.isEnabled(project: project),
            "paused": config.app.isPaused,
            "last": last.map { ["time": ISO8601DateFormatter().string(from: $0.timestamp), "event": $0.event, "message": $0.message, "muted": $0.muted ?? false] } ?? NSNull(),
        ]
        if json {
            printJson(state)
            return
        }
        print("Project:  \(project)")
        print("Name:     \(state["name"] ?? "")")
        print("Icon:     \(image?.path ?? "built-in") (\(image.map { $0.folder ?? "default icon" } ?? "built-in icon"))")
        for event in ["done", "action"] {
            let sound = sounds[event] as? [String: String] ?? [:]
            print("\(event == "done" ? "Done:    " : "Action:  ")\(sound["name"] ?? "") (\(sound["from"] ?? ""))")
        }
        print("Enabled:  \(config.isEnabled(project: project))\(config.app.isPaused ? " (all paused)" : "")")
        print("Last:     \(last.map { "\($0.timestamp.formatted(date: .numeric, time: .shortened)) \($0.event) \($0.message)" } ?? "none")")
    }

    private static func iconList(json: Bool) throws {
        let config = try Config.load()
        if json {
            var projects: [String: Any] = [:]
            for (path, settings) in config.projects ?? [:] {
                projects[path] = ["image": settings.image as Any? ?? NSNull(), "enabled": settings.enabled as Any? ?? NSNull()]
            }
            printJson(["default": config.defaultImage as Any? ?? NSNull(), "projects": projects])
            return
        }
        print("default: \(describe(config.defaultImage))")
        let projects = config.projects ?? [:]
        for project in projects.keys.sorted() {
            let off = projects[project]?.enabled == false ? " (notifications off)" : projects[project]?.enabled == true ? " (notifications on)" : ""
            if let image = projects[project]?.image {
                print("\(project): \(describe(image))\(off)")
            } else if !off.isEmpty {
                print("\(project): inherited icon\(off)")
            }
        }
    }

    private static func describe(_ image: String?) -> String {
        guard let image else {
            return "(none, built-in icon)"
        }
        if !FileManager.default.fileExists(atPath: image) {
            return "\(image) (missing)"
        }
        return image
    }

    private static func iconRemove(_ parsed: ParsedArguments) throws {
        var config = try Config.load()
        if let project = parsed.options["--project"] {
            let path = Paths.normalize(project)
            guard config.projects?[path]?.image != nil else {
                throw CliError("no icon is assigned to \(path)")
            }
            config.updateProject(path) { settings in
                settings.image = nil
            }
            print("Removed icon for \(path)")
        } else {
            guard config.defaultImage != nil else {
                throw CliError("no default icon is set")
            }
            config.defaultImage = nil
            print("Removed default icon")
        }
        try config.save()
    }

    private static func soundSet(_ parsed: ParsedArguments) throws {
        guard parsed.positional.count == 4, Config.soundEvents.contains(parsed.positional[2]) else {
            throw CliError("usage: iconotify sound set <done|action|default> <name|none> [--project <path>]")
        }
        let sound = try Sounds.validate(parsed.positional[3]) ?? Sounds.silent
        let project = parsed.options["--project"]
        try setSound(sound, for: parsed.positional[2], project: project)
        print("\(project.map { Paths.normalize($0) + " " } ?? "")\(parsed.positional[2]): \(sound)")
    }

    private static func soundList(json: Bool) throws {
        let config = try Config.load()
        if json {
            let projects = (config.projects ?? [:]).compactMapValues { $0.sounds }
            printJson(["global": config.sounds ?? [:], "projects": projects, "available": Sounds.available() + [Sounds.silent]])
            return
        }
        for event in Config.soundEvents {
            print("\(event): \(config.sounds?[event] ?? Sounds.silent)")
        }
        let projects = config.projects ?? [:]
        for project in projects.keys.sorted() {
            let sounds = projects[project]?.sounds ?? [:]
            if !sounds.isEmpty {
                print("\(project): \(sounds.keys.sorted().map { "\($0) \(sounds[$0]!)" }.joined(separator: ", "))")
            }
        }
        print("available: \(Sounds.available().joined(separator: ", ")), none")
    }

    static func resolveSound(explicit: String?, event: String, project: String?, config: Config) throws -> String? {
        if let explicit {
            return try Sounds.validate(explicit)
        }
        guard let configured = config.soundSource(event: event, project: project) else {
            return nil
        }
        return try Sounds.validate(configured.name)
    }

    private static func notify(_ parsed: ParsedArguments) throws {
        let event = parsed.options["--event"]
        if let event, !["done", "action"].contains(event) {
            throw CliError("--event must be done or action")
        }
        let fallback = event == "done" ? "Finished" : event == "action" ? "Needs your attention" : nil
        guard let message = parsed.options["--message"] ?? fallback else {
            throw CliError("notify needs --message (or --event, or --hook)")
        }
        let source = parsed.options["--source"]
        let config = try Config.load()
        let cwd = parsed.options["--project"] ?? FileManager.default.currentDirectoryPath
        let project = ProjectResolver.resolve(cwd, config: config)
        let title = parsed.options["--title"] ?? defaultTitle(source: source ?? MainApp.displayName, project: project, format: config.app.title)
        let sound = try resolveSound(explicit: parsed.options["--sound"], event: event ?? "default", project: project, config: config)
        try post(title: title, message: message, sound: sound, project: project, cwd: cwd, warn: true, event: event ?? "manual", source: source)
    }

    private static func historyList(_ parsed: ParsedArguments, json: Bool) throws {
        let config = try Config.load()
        let project = parsed.options["--project"].map { ProjectResolver.resolve($0, config: config) }
        if json {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let entries = Array(History.load(config: config).filter { project == nil || $0.project == project }.suffix(50))
            print(String(decoding: try encoder.encode(entries), as: UTF8.self))
            return
        }
        if let project {
            print("Project: \(project)")
        }
        let entries = History.load(config: config).filter { project == nil || $0.project == project }.suffix(50)
        if entries.isEmpty {
            print("No notifications.")
        }
        for entry in entries {
            let place = project == nil ? entry.project : relativePath(entry.cwd ?? entry.project, in: entry.project) ?? "."
            print("\(entry.timestamp.formatted(date: .numeric, time: .shortened))  \(entry.event)\(entry.muted == true ? " (muted)" : "")  \(place)  \(entry.message)")
        }
    }

    static func relativePath(_ path: String, in project: String) -> String? {
        guard path != project, path.hasPrefix(project.hasSuffix("/") ? project : project + "/") else {
            return nil
        }
        return String(path.dropFirst(project.hasSuffix("/") ? project.count : project.count + 1))
    }

    private static func historyClear(_ parsed: ParsedArguments) throws {
        let config = try Config.load()
        let project = parsed.options["--project"].map { ProjectResolver.resolve($0, config: config) }
        let count = History.load(config: config).filter { project == nil || $0.project == project }.count
        if count == 0 {
            print("No notifications to clear.")
            return
        }
        let question = "Delete \(count) notification(s) from the history of \(project ?? "every project")?"
        guard parsed.flags.contains("--yes") || Setup.confirm(question, default: false, interactive: true) else {
            print("Nothing deleted.")
            return
        }
        print("Deleted \(try History.clear(project: project)) notification(s).")
    }

    private static func clean(yes: Bool) throws {
        let files = try Cleanup.unusedFiles()
        if files.isEmpty {
            print("Nothing to clean up.")
            return
        }
        print("Unused files:")
        for file in files {
            print("  \(file.path)")
        }
        guard yes || Setup.confirm("Delete these \(files.count) item(s)?", default: false, interactive: true) else {
            print("Nothing deleted.")
            return
        }
        try Cleanup.delete(files)
        print("Deleted \(files.count) item(s).")
    }

    private static func configCommand(_ parsed: ParsedArguments) throws {
        var config = try Config.load()
        var settings = config.app
        let arguments = Array(parsed.positional.dropFirst())
        switch (arguments.first ?? "", arguments.count) {
        case ("get", 1) where parsed.flags.contains("--json"):
            var values: [String: String] = [:]
            for key in AppSettings.keys {
                values[key] = try settings.value(key)
            }
            printJson(values)
        case ("get", 1):
            for key in AppSettings.keys {
                print("\(key): \(try settings.value(key))")
            }
        case ("get", 2):
            print(try settings.value(arguments[1]))
        case ("set", 3):
            try settings.set(arguments[1], arguments[2])
            config.settings = settings
            try config.save()
            print("\(arguments[1]): \(try settings.value(arguments[1]))")
        default:
            throw CliError("usage: iconotify config get [<key>] | iconotify config set <key> <value>\nkeys: \(AppSettings.keys.joined(separator: ", "))")
        }
    }

    private static func connect(_ parsed: ParsedArguments) throws {
        guard parsed.positional.count == 2, AiTools.ids.contains(parsed.positional[1]) else {
            throw CliError("usage: iconotify connect|disconnect <claude|codex|gemini> [--file <settings file>]")
        }
        let id = parsed.positional[1]
        let file = parsed.options["--file"]
        if parsed.positional[0] == "connect" {
            try AiTools.connect(id, override: file)
        } else {
            let changed = try AiTools.disconnect(id, override: file)
            print(changed == 0 ? "No iconotify entries found for \(AiTools.name(id))." : "Disconnected \(AiTools.name(id)).")
        }
    }

    private static func agentPrompt(copy: Bool) throws {
        guard let data = embeddedSection("__agent_prompt") else {
            throw CliError("the setup prompt is missing from this binary")
        }
        if copy {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pbcopy")
            let pipe = Pipe()
            process.standardInput = pipe
            try process.run()
            pipe.fileHandleForWriting.write(data)
            try pipe.fileHandleForWriting.close()
            process.waitUntilExit()
            print("Copied the setup prompt to the clipboard.")
            return
        }
        FileHandle.standardOutput.write(data)
    }

    // A hook must never break the calling tool, so every failure exits 0 without output.
    // Codex `notify` passes the JSON as the last argument; the others write it to stdin.
    private static func runHook(arguments: [String]) -> Int32 {
        guard let parsed = try? ParsedArguments(arguments), let config = try? Config.load() else {
            return 0
        }
        let input: Data
        if let last = parsed.positional.last, last.hasPrefix("{") {
            input = Data(last.utf8)
        } else {
            input = FileHandle.standardInput.readDataToEndOfFile()
        }
        let json = (try? JSONSerialization.jsonObject(with: input) as? [String: Any]) ?? [:]
        let hook = HookEvent.parse(json)
        let source = parsed.options["--source"] ?? hook.source
        let project = ProjectResolver.resolve(hook.project, config: config)
        let title = parsed.options["--title"] ?? defaultTitle(source: source, project: project, format: config.app.title, chatTitle: hook.chatTitle)
        let message = parsed.options["--message"] ?? hook.message
        let sound = (try? resolveSound(explicit: parsed.options["--sound"], event: hook.event, project: project, config: config)) ?? nil
        _ = try? post(title: title, message: message, sound: sound, project: project, cwd: hook.project, warn: false, event: hook.event, source: source, chatTitle: hook.chatTitle)
        return 0
    }
}
