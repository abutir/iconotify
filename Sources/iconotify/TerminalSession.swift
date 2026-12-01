import AppKit
import Darwin

// Where the agent that sent a banner runs, so a click can bring that terminal window or tab back.
struct TerminalSession {
    var bundle: String?
    var tty: String?
    var termSession: String?

    var helperArguments: [String] {
        var arguments: [String] = []
        if let bundle {
            arguments += ["--host-bundle", bundle]
        }
        if let tty {
            arguments += ["--tty", tty]
        }
        if let termSession {
            arguments += ["--term-session", termSession]
        }
        return arguments
    }

    var userInfo: [String: String] {
        var info: [String: String] = [:]
        info["bundle"] = bundle
        info["tty"] = tty
        info["termSession"] = termSession
        return info
    }

    init(bundle: String?, tty: String?, termSession: String?) {
        self.bundle = bundle
        self.tty = tty
        self.termSession = termSession
    }

    init(options: [String: String]) {
        self.init(bundle: options["--host-bundle"], tty: options["--tty"], termSession: options["--term-session"])
    }

    init(userInfo: [AnyHashable: Any]) {
        self.init(bundle: userInfo["bundle"] as? String, tty: userInfo["tty"] as? String, termSession: userInfo["termSession"] as? String)
    }

    static func capture() -> TerminalSession {
        let environment = ProcessInfo.processInfo.environment
        var bundle = environment["__CFBundleIdentifier"]
        var tty: String?
        var pid = getpid()
        // Walk up from this process: the nearest ancestor with a controlling tty is the agent's terminal,
        // and the first one inside an .app bundle is the host when the environment does not name it.
        for _ in 0..<64 {
            guard pid > 1, let info = processInfo(pid) else {
                break
            }
            if tty == nil, info.kp_eproc.e_tdev != -1, let name = devname(info.kp_eproc.e_tdev, S_IFCHR) {
                tty = "/dev/" + String(cString: name)
            }
            if bundle == nil {
                bundle = bundleIdentifier(pid)
            }
            if tty != nil && bundle != nil {
                break
            }
            pid = info.kp_eproc.e_ppid
        }
        return TerminalSession(bundle: bundle, tty: tty, termSession: environment["ITERM_SESSION_ID"] ?? environment["TERM_SESSION_ID"])
    }

    // Selects the matching Terminal or iTerm2 tab when Automation allows it, then brings the app forward.
    // Returns false when no host is known, so the caller can fall back.
    func focus() -> Bool {
        guard let bundle else {
            return false
        }
        if let tty, let script = selectScript(bundle: bundle, tty: tty) {
            do {
                try Shell.run("/usr/bin/osascript", ["-e", script])
            } catch {
                printError("cannot select the terminal tab: \(error)")
            }
        }
        do {
            try Shell.run("/usr/bin/open", ["-b", bundle])
        } catch {
            printError("\(error)")
            return false
        }
        return true
    }

    private func selectScript(bundle: String, tty: String) -> String? {
        switch bundle {
        case "com.apple.Terminal":
            return """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(tty)" then
                            set selected of t to true
                            set index of w to 1
                        end if
                    end repeat
                end repeat
                activate
            end tell
            """
        case "com.googlecode.iterm2":
            return """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(tty)" then
                                select w
                                select t
                                select s
                            end if
                        end repeat
                    end repeat
                end repeat
                activate
            end tell
            """
        default:
            return nil
        }
    }

    private static func processInfo(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        return info
    }

    // The outermost .app in the process path, so a VS Code helper process maps to VS Code itself.
    private static func bundleIdentifier(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else {
            return nil
        }
        let path = String(cString: buffer)
        guard let range = path.range(of: ".app/") else {
            return nil
        }
        let app = String(path[..<range.lowerBound]) + ".app"
        return Bundle(url: URL(fileURLWithPath: app))?.bundleIdentifier
    }
}
