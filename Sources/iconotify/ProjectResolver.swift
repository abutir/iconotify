import Foundation

// Maps any folder to the project it belongs to: the closest configured ancestor, then the git root, then the folder.
enum ProjectResolver {
    static func resolve(_ path: String, config: Config) -> String {
        let folder = Paths.normalize(path)
        if let configured = configuredAncestor(of: folder, config: config) {
            return configured
        }
        return gitRoot(of: folder) ?? folder
    }

    private static func configuredAncestor(of folder: String, config: Config) -> String? {
        let projects = config.projects ?? [:]
        if projects.isEmpty {
            return nil
        }
        let home = Paths.normalize(Paths.home.path)
        var current = folder
        while true {
            // An icon set on the home folder would otherwise claim every unconfigured folder below it.
            if projects[current] != nil && (current != home || current == folder) {
                return current
            }
            if current == "/" {
                return nil
            }
            current = (current as NSString).deletingLastPathComponent
        }
    }

    // Filesystem only, no git process, so the hook stays fast.
    private static func gitRoot(of folder: String) -> String? {
        let home = Paths.normalize(Paths.home.path)
        var current = folder
        while current != "/" {
            // A dotfiles repo in the home folder would otherwise swallow every project below it.
            if current != home, let root = rootFromGit(in: current), root != home, root != "/" {
                return root
            }
            current = (current as NSString).deletingLastPathComponent
        }
        return nil
    }

    private static func rootFromGit(in folder: String) -> String? {
        let dotGit = (folder as NSString).appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDirectory) else {
            return nil
        }
        if isDirectory.boolValue {
            return folder
        }
        guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8),
              let line = text.components(separatedBy: .newlines).first(where: { $0.hasPrefix("gitdir:") }) else {
            return folder
        }
        var gitDir = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        if !gitDir.hasPrefix("/") {
            gitDir = (folder as NSString).appendingPathComponent(gitDir)
        }
        let worktrees = ((gitDir as NSString).standardizingPath as NSString).deletingLastPathComponent
        let common = (worktrees as NSString).deletingLastPathComponent
        // A worktree's gitdir is <repo>/.git/worktrees/<name>; a submodule keeps its own folder.
        if (worktrees as NSString).lastPathComponent == "worktrees" && (common as NSString).lastPathComponent == ".git" {
            return Paths.normalize((common as NSString).deletingLastPathComponent)
        }
        return folder
    }
}
