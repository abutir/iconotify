import Foundation

enum Sounds {
    static let silent = "none"
    private static let _directory = "/System/Library/Sounds"

    static func available() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: _directory)) ?? []
        return files.filter { $0.hasSuffix(".aiff") }.map { ($0 as NSString).deletingPathExtension }.sorted()
    }

    // Returns the canonical name (matched case-insensitively), or nil for "none".
    static func validate(_ name: String) throws -> String? {
        if name.caseInsensitiveCompare(silent) == .orderedSame {
            return nil
        }
        let names = available()
        guard let match = names.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw CliError("unknown sound '\(name)'. Valid sounds: \(names.joined(separator: ", ")), or none")
        }
        return match
    }

    static func fileName(for name: String) -> String {
        return "\(name).aiff"
    }

    static func systemFile(for name: String) -> URL {
        return URL(fileURLWithPath: _directory).appendingPathComponent(fileName(for: name))
    }
}
