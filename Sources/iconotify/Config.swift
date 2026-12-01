import Foundation

struct ProjectSettings: Codable {
    var image: String?
    var sounds: [String: String]?
    var enabled: Bool?

    var isEmpty: Bool { image == nil && (sounds ?? [:]).isEmpty && enabled == nil }

    init(image: String? = nil, sounds: [String: String]? = nil) {
        self.image = image
        self.sounds = sounds
    }

    // Older configs store a project as a bare image path; saving rewrites it as an object.
    init(from decoder: Decoder) throws {
        if let image = try? decoder.singleValueContainer().decode(String.self) {
            self.image = image
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        image = try container.decodeIfPresent(String.self, forKey: .image)
        sounds = try container.decodeIfPresent([String: String].self, forKey: .sounds)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled)
    }
}

// App-wide preferences. A missing value means the default, so older configs need no migration.
struct AppSettings: Codable {
    static let titleFormats = ["tool-project", "project", "tool"]
    static let appearances = ["system", "light", "dark"]
    static let themes = ["default", "orange", "graphite", "ocean", "dracula"]
    static let clickActions = ["terminal", "app", "nothing"]
    static let keys = ["theme", "appearance", "paused", "click-action", "record-history", "title-format", "max-message-length", "history-limit"]

    var paused: Bool?
    var appearance: String?
    var theme: String?

    var openOnClick: Bool?
    var clickAction: String?
    var recordHistory: Bool?
    var titleFormat: String?
    var maxMessageLength: Int?
    var historyLimit: Int?

    var isPaused: Bool { paused ?? false }
    var look: String { appearance ?? "system" }
    var colors: String { theme ?? "default" }
    // Older configs only have openOnClick; false there means a click does nothing.
    var onClick: String { clickAction ?? (openOnClick == false ? "nothing" : "terminal") }
    var recordsHistory: Bool { recordHistory ?? true }
    var title: String { titleFormat ?? "tool-project" }
    var messageLimit: Int { maxMessageLength ?? 140 }
    var historySize: Int { historyLimit ?? 500 }

    func value(_ key: String) throws -> String {
        switch key {
        case "theme":
            return colors
        case "appearance":
            return look
        case "paused":
            return "\(isPaused)"
        case "click-action":
            return onClick
        case "record-history":
            return "\(recordsHistory)"
        case "title-format":
            return title
        case "max-message-length":
            return "\(messageLimit)"
        case "history-limit":
            return "\(historySize)"
        default:
            throw CliError("unknown key \(key); keys: \(AppSettings.keys.joined(separator: ", "))")
        }
    }

    mutating func set(_ key: String, _ value: String) throws {
        switch key {
        case "theme":
            guard AppSettings.themes.contains(value) else {
                throw CliError("theme must be one of \(AppSettings.themes.joined(separator: ", "))")
            }
            theme = value
        case "appearance":
            guard AppSettings.appearances.contains(value) else {
                throw CliError("appearance must be one of \(AppSettings.appearances.joined(separator: ", "))")
            }
            appearance = value
        case "paused":
            paused = try AppSettings.bool(value)
        case "click-action":
            guard AppSettings.clickActions.contains(value) else {
                throw CliError("click-action must be one of \(AppSettings.clickActions.joined(separator: ", "))")
            }
            clickAction = value
        case "record-history":
            recordHistory = try AppSettings.bool(value)
        case "title-format":
            guard AppSettings.titleFormats.contains(value) else {
                throw CliError("title-format must be one of \(AppSettings.titleFormats.joined(separator: ", "))")
            }
            titleFormat = value
        case "max-message-length":
            guard let number = Int(value), (60...300).contains(number) else {
                throw CliError("max-message-length must be a number from 60 to 300")
            }
            maxMessageLength = number
        case "history-limit":
            guard let number = Int(value), number >= 1 else {
                throw CliError("history-limit must be a positive number")
            }
            historyLimit = number
        default:
            _ = try self.value(key)
        }
    }

    private static func bool(_ value: String) throws -> Bool {
        switch value.lowercased() {
        case "true", "on", "yes", "1":
            return true
        case "false", "off", "no", "0":
            return false
        default:
            throw CliError("expected true or false, got \(value)")
        }
    }
}

struct Config: Codable {
    static let soundEvents = ["done", "action", "default"]

    var defaultImage: String?
    var projects: [String: ProjectSettings]?
    var sounds: [String: String]?
    var settings: AppSettings?

    var app: AppSettings { settings ?? AppSettings() }

    static func load() throws -> Config {
        guard FileManager.default.fileExists(atPath: Paths.configFile.path) else {
            return Config()
        }
        let data = try Data(contentsOf: Paths.configFile)
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            throw CliError("cannot read \(Paths.configFile.path): \(error.localizedDescription)")
        }
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Paths.configFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: Paths.configFile, options: .atomic)
    }

    func image(forProject project: String) -> String? {
        return imageSource(forProject: project)?.path
    }

    // Closest assigned ancestor folder wins, then the default image (folder nil).
    func imageSource(forProject project: String) -> (path: String, folder: String?)? {
        let found = closest(to: project) { settings in
            return settings.image.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        }
        if let found {
            return (found.value, found.folder)
        }
        if let image = defaultImage, FileManager.default.fileExists(atPath: image) {
            return (image, nil)
        }
        return nil
    }

    // Same rule as icons: closest project with a sound for the event, then the global sound (folder nil).
    // The name can be "none". Nil means nothing is configured, which is silent.
    func soundSource(event: String, project: String?) -> (name: String, folder: String?)? {
        if let project, let found = closest(to: project, { $0.sounds?[event] }) {
            return (found.value, found.folder)
        }
        if let global = sounds?[event] {
            return (global, nil)
        }
        return nil
    }

    // Closest project with an explicit switch wins, so an enabled sub-folder overrides a disabled parent.
    func isEnabled(project: String) -> Bool {
        return closest(to: project) { $0.enabled }?.value ?? true
    }

    mutating func updateProject(_ path: String, _ change: (inout ProjectSettings) -> Void) {
        var all = projects ?? [:]
        var settings = all[path] ?? ProjectSettings()
        change(&settings)
        all[path] = settings.isEmpty ? nil : settings
        projects = all.isEmpty ? nil : all
    }

    private func closest<T>(to project: String, _ pick: (ProjectSettings) -> T?) -> (value: T, folder: String)? {
        let assigned = projects ?? [:]
        var current = Paths.normalize(project)
        while true {
            if let settings = assigned[current], let value = pick(settings) {
                return (value, current)
            }
            if current == "/" {
                return nil
            }
            current = (current as NSString).deletingLastPathComponent
        }
    }
}
