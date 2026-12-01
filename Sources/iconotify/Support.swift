import CryptoKit
import Foundation

struct CliError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

enum Paths {
    static let mainBundleId = "io.github.abutir.iconotify"
    static let helperBundlePrefix = mainBundleId + "."

    // Foundation's home lookups ignore $HOME, so an install under another HOME would write into the real one.
    static var home: URL {
        if let path = ProcessInfo.processInfo.environment["HOME"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var supportDir: URL {
        return home.appendingPathComponent("Library/Application Support/iconotify", isDirectory: true)
    }

    static var imagesDir: URL {
        return supportDir.appendingPathComponent("images", isDirectory: true)
    }

    static var appsDir: URL {
        return supportDir.appendingPathComponent("apps", isDirectory: true)
    }

    static var historyFile: URL {
        return supportDir.appendingPathComponent("history.json")
    }

    static var historyLock: URL {
        return supportDir.appendingPathComponent("history.lock")
    }

    static var mainApp: URL {
        let home = Paths.home
        return home.appendingPathComponent("Applications/Icon Notify.app")
    }

    static var legacyMainApp: URL {
        let home = Paths.home
        return home.appendingPathComponent("Applications/iconotify.app")
    }

    static var helperLog: URL {
        return supportDir.appendingPathComponent("helper.log")
    }

    static var configFile: URL {
        let home = Paths.home
        return home.appendingPathComponent(".config/iconotify/config.json")
    }

    static func normalize(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.resolvingSymlinksInPath().path
    }
}

struct ParsedArguments {
    private static let _valueOptions: Set<String> = ["--project", "--title", "--message", "--sound", "--icon", "--done", "--action", "--claude-settings", "--codex-config", "--gemini-settings", "--event", "--source", "--file", "--host-bundle", "--tty", "--term-session"]

    var positional: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []

    init(_ arguments: [String]) throws {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if ParsedArguments._valueOptions.contains(argument) {
                guard index + 1 < arguments.count else {
                    throw CliError("\(argument) needs a value")
                }
                options[argument] = arguments[index + 1]
                index += 2
                continue
            }
            if argument.hasPrefix("--") {
                flags.insert(argument)
            } else {
                positional.append(argument)
            }
            index += 1
        }
    }
}

enum Shell {
    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let message = String(data: errorData, encoding: .utf8) ?? ""
            throw CliError("\(tool) failed (\(process.terminationStatus)): \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return process.terminationStatus
    }
}

func sha256Hex(of url: URL) throws -> String {
    let data = try Data(contentsOf: url)
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data("iconotify: \(message)\n".utf8))
}

// Files linked into the binary with -sectcreate (see Package.swift), so every copy of it carries them.
func embeddedSection(_ name: String) -> Data? {
    var size: UInt = 0
    guard let bytes = getsectiondata(#dsohandle.assumingMemoryBound(to: mach_header_64.self), "__TEXT", name, &size) else {
        return nil
    }
    return Data(bytes: bytes, count: Int(size))
}
