import Foundation

struct HistoryEntry: Codable {
    var project: String
    var cwd: String?
    var title: String
    var message: String
    var event: String
    var source: String?
    var timestamp: Date
    var muted: Bool?
    var chatTitle: String?
    var hostBundle: String?
    var tty: String?
    var termSession: String?
}

extension Array where Element == HistoryEntry {
    // The newest chat title known for the project, else the newest Claude Code transcript's title, else its folder name.
    func displayName(for project: String) -> String {
        if let title = last(where: { $0.project == project && $0.chatTitle?.isEmpty == false })?.chatTitle {
            return title
        }
        let folders = Set(filter { $0.project == project }.compactMap { $0.cwd } + [project])
        return Transcripts.title(folders: folders) ?? URL(fileURLWithPath: project).lastPathComponent
    }
}

// Finds chat titles for projects whose history predates chatTitle, from Claude Code's own transcripts.
enum Transcripts {
    private static var _cache: [String: (modified: Date, title: String?)] = [:]
    private static let _lock = NSLock()

    static func title(folders: Set<String>) -> String? {
        let projectsDir = Paths.home.appendingPathComponent(".claude/projects")
        var newest: (url: URL, modified: Date)?
        for folder in folders {
            let dir = projectsDir.appendingPathComponent(encode(folder))
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files where file.pathExtension == "jsonl" {
                guard let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else {
                    continue
                }
                if newest == nil || modified > newest!.modified {
                    newest = (file, modified)
                }
            }
        }
        guard let newest else {
            return nil
        }
        _lock.lock()
        defer {
            _lock.unlock()
        }
        if let cached = _cache[newest.url.path], cached.modified == newest.modified {
            return cached.title
        }
        let title = HookEvent.chatTitle(transcript: newest.url.path)
        _cache[newest.url.path] = (newest.modified, title)
        return title
    }

    // Claude Code names a project's transcript folder after its cwd with every non-alphanumeric character as "-".
    private static func encode(_ folder: String) -> String {
        return String(folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }
}

enum History {
    static func record(_ entry: HistoryEntry, limit: Int) throws {
        try update { entries in
            entries.append(entry)
            if entries.count > limit {
                entries.removeFirst(entries.count - limit)
            }
        }
    }

    // A nil project clears everything. Returns how many entries were removed.
    @discardableResult
    static func clear(project: String?) throws -> Int {
        var removed = 0
        try update { entries in
            let before = entries.count
            entries.removeAll { entry in
                return project == nil || entry.project == project
            }
            removed = before - entries.count
        }
        return removed
    }

    // Entries written before projects were resolved only carry the folder, so they are resolved here.
    static func load(config: Config? = nil) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: Paths.historyFile) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
        guard entries.contains(where: { $0.cwd == nil }) else {
            return entries
        }
        let config = config ?? (try? Config.load()) ?? Config()
        return entries.map { entry in
            guard entry.cwd == nil else {
                return entry
            }
            var resolved = entry
            resolved.cwd = entry.project
            resolved.project = ProjectResolver.resolve(entry.project, config: config)
            return resolved
        }
    }

    private static func update(_ change: (inout [HistoryEntry]) -> Void) throws {
        try FileManager.default.createDirectory(at: Paths.supportDir, withIntermediateDirectories: true)
        // Two hooks can fire at once; the lock keeps one read-modify-write from dropping the other's entry.
        let lock = open(Paths.historyLock.path, O_CREAT | O_RDWR | O_EXLOCK | O_CLOEXEC, 0o644)
        guard lock >= 0 else {
            throw CliError("cannot lock \(Paths.historyLock.path)")
        }
        defer {
            close(lock)
        }
        var entries = load()
        change(&entries)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        try encoder.encode(entries).write(to: Paths.historyFile, options: .atomic)
    }
}
