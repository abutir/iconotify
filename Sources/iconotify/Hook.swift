import Foundation

// Turns a hook payload from Claude Code, Codex or Gemini CLI into a banner.
struct HookEvent {
    var source: String
    var event: String
    var message: String
    var project: String
    var chatTitle: String? = nil

    private static let _transcriptTailBytes = 256 * 1024

    // Only Claude Code transcripts carry title records; other tools' transcripts simply yield none.
    static func parse(_ json: [String: Any]) -> HookEvent {
        var hook = parseEvent(json)
        hook.chatTitle = chatTitle(transcript: json["transcript_path"] as? String)
        return hook
    }

    private static func parseEvent(_ json: [String: Any]) -> HookEvent {
        let isCodex = json["turn_id"] != nil || json["type"] as? String == "agent-turn-complete"
        let env = ProcessInfo.processInfo.environment
        // cwd follows every `cd` the agent runs; the launch folder keeps one session in one project.
        let launchFolder = isCodex ? nil : env["CLAUDE_PROJECT_DIR"] ?? env["GEMINI_PROJECT_DIR"]
        let project = launchFolder ?? json["cwd"] as? String ?? FileManager.default.currentDirectoryPath
        let name = json["hook_event_name"] as? String ?? ""
        // Codex hooks carry turn_id and Gemini hooks carry timestamp; Claude Code has neither.
        let hookSource = json["turn_id"] != nil ? "Codex" : json["timestamp"] != nil ? "Gemini CLI" : "Claude Code"

        if json["type"] as? String == "agent-turn-complete" {
            return HookEvent(source: "Codex", event: "done", message: summary(json["last-assistant-message"] as? String), project: project)
        }
        switch name {
        case "Stop":
            var reply = json["last_assistant_message"] as? String
            if reply == nil || reply?.isEmpty == true {
                reply = lastAssistantText(transcript: json["transcript_path"] as? String)
            }
            return HookEvent(source: hookSource, event: "done", message: summary(reply), project: project)
        case "AfterAgent":
            return HookEvent(source: "Gemini CLI", event: "done", message: summary(json["prompt_response"] as? String), project: project)
        case "Notification":
            let message = (json["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Needs your attention"
            return HookEvent(source: hookSource, event: "action", message: clip(message), project: project)
        case "PermissionRequest":
            let input = json["tool_input"] as? [String: Any] ?? [:]
            let detail = (input["command"] as? String) ?? (input["description"] as? String)
            let tool = json["tool_name"] as? String ?? "a tool"
            let message = detail.map { "Needs permission for \(tool): \($0)" } ?? "Needs permission to use \(tool)"
            return HookEvent(source: hookSource, event: "action", message: clip(message), project: project)
        default:
            let message = (json["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Finished"
            return HookEvent(source: name.isEmpty ? MainApp.displayName : hookSource, event: "done", message: clip(message), project: project)
        }
    }

    // First meaningful line of a reply, without markdown, cut to fit a banner. A heading is used
    // only when the reply has nothing else.
    static func summary(_ text: String?) -> String {
        let raws = (text ?? "").components(separatedBy: .newlines)
        let body = raws.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
        for raw in body + raws {
            let line = stripMarkdown(raw)
            if line.isEmpty || raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                continue
            }
            var sentence = line
            if let end = line.range(of: ". ") {
                sentence = String(line[..<end.lowerBound]) + "."
            }
            return clip(sentence)
        }
        return "Finished"
    }

    // The length limit is applied when posting, from the max-message-length setting.
    static func clip(_ text: String, limit: Int = .max) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.count <= limit {
            return collapsed
        }
        return String(collapsed.prefix(limit - 3)).trimmingCharacters(in: .whitespaces) + "..."
    }

    private static func stripMarkdown(_ line: String) -> String {
        var text = line
        let rules: [(String, String)] = [
            (#"^\s*(#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)"#, ""),
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"(\*\*|__|`)"#, ""),
            (#"^\s*[-*_]{3,}\s*$"#, ""),
        ]
        for (pattern, template) in rules {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    // Reads only the tail of the transcript so a long session cannot slow the hook down.
    private static func lastAssistantText(transcript: String?) -> String? {
        guard let lines = transcriptLines(transcript, tailBytes: _transcriptTailBytes) else {
            return nil
        }
        for line in lines.reversed() {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  entry["type"] as? String == "assistant",
                  let message = entry["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else {
                continue
            }
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    // The newest custom title wins over the newest AI title, which wins over the newest summary.
    // The tail is scanned first; the whole file only when the tail has no title record.
    static func chatTitle(transcript: String?) -> String? {
        for tailBytes in [_transcriptTailBytes, Int.max] {
            if let title = transcriptLines(transcript, tailBytes: tailBytes).flatMap(newestTitle) {
                return title
            }
        }
        return nil
    }

    private static func newestTitle(_ lines: [Substring]) -> String? {
        let kinds = [("custom-title", "customTitle"), ("ai-title", "aiTitle"), ("summary", "summary")]
        var found: [String: String] = [:]
        for line in lines.reversed() {
            guard let kind = kinds.first(where: { line.contains("\"type\":\"\($0.0)\"") }), found[kind.0] == nil,
                  let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  entry["type"] as? String == kind.0,
                  let title = (entry[kind.1] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                continue
            }
            found[kind.0] = title
            if kind.0 == "custom-title" {
                break
            }
        }
        return kinds.lazy.compactMap { found[$0.0] }.first
    }

    // A partial first line of a tail read fails to parse and is skipped by the callers.
    private static func transcriptLines(_ path: String?, tailBytes: Int) -> [Substring]? {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else {
            return nil
        }
        defer {
            try? handle.close()
        }
        guard let size = try? handle.seekToEnd() else {
            return nil
        }
        let start = size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else {
            return nil
        }
        return String(decoding: data, as: UTF8.self).split(separator: "\n")
    }
}
