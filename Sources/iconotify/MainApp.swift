import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum MainApp {
    static let scheme = "iconotify"
    static let displayName = "Icon Notify"
    static let version = "1.1.0"

    static func run() -> Never {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {
            app.run()
        }
        exit(0)
    }

    // Banner clicks and `iconotify __open-project` both come through here. A URL reaches a running app too,
    // where `open --args` would be dropped.
    static func open(project: String?) throws {
        guard FileManager.default.fileExists(atPath: Paths.mainApp.path) else {
            throw CliError("the Icon Notify app is not installed at \(Paths.mainApp.path); reinstall with `curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash`")
        }
        var components = URLComponents()
        components.scheme = scheme
        components.host = "project"
        if let project {
            components.queryItems = [URLQueryItem(name: "path", value: project)]
        }
        try Shell.run("/usr/bin/open", ["-a", Paths.mainApp.path, components.url?.absoluteString ?? "\(scheme)://project"])
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let _model = AppModel()
    private var _window: NSWindow?
    private var _settingsWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 620), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = MainApp.displayName
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ContentView(model: _model))
        // By default the hosting view resizes the window to the content's ideal width, which long unwrapped text pushes off screen.
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.center()
        window.setFrameAutosaveName("iconotify")
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            var frame = window.frame
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
            frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
            window.setFrame(frame, display: false)
        }
        _window = window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        _model.reload()
    }

    // Only a link with a path selects a project; a plain open or a click without one selects nothing.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == MainApp.scheme {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let path = items.first(where: { $0.name == "path" })?.value
            _model.select(path.map { ProjectResolver.resolve($0, config: _model.config) })
        }
        showWindow()
    }

    @objc func showGuide(_ sender: Any?) {
        _model.openGuide()
        showWindow()
    }

    @objc func showSettings(_ sender: Any?) {
        if _settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: _model))
            window.center()
            _settingsWindow = window
        }
        _settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showWindow() {
        _window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Without a menu Cmd+Q and the clipboard shortcuts do nothing.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings...", action: #selector(showSettings(_:)), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(MainApp.displayName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: MainApp.displayName, action: nil, keyEquivalent: "").submenu = appMenu
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = editMenu
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Setup Guide", action: #selector(showGuide(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Help", action: nil, keyEquivalent: "").submenu = helpMenu
        NSApp.helpMenu = helpMenu
        return menu
    }
}

// Accents keep white button text at 4.9:1 or better; tints keep primary text above 10:1 in both modes.
struct Theme {
    let id: String
    let name: String
    let swatch: String
    let accentLight: String
    let accentDark: String
    let sidebar: (light: Double, dark: Double)
    let detail: (light: Double, dark: Double)

    static let all = [
        Theme(id: "default", name: "Default", swatch: "", accentLight: "", accentDark: "", sidebar: (0, 0), detail: (0, 0)),
        Theme(id: "orange", name: "Orange", swatch: "F2994A", accentLight: "B4540A", accentDark: "B4540A", sidebar: (0.05, 0.12), detail: (0.04, 0.06)),
        Theme(id: "graphite", name: "Graphite", swatch: "8E8E93", accentLight: "5B5B60", accentDark: "6B6B70", sidebar: (0.05, 0.12), detail: (0.04, 0.06)),
        Theme(id: "ocean", name: "Ocean", swatch: "22A6C8", accentLight: "0A6A86", accentDark: "0E7490", sidebar: (0.05, 0.12), detail: (0.04, 0.06)),
        Theme(id: "dracula", name: "Dracula", swatch: "4B6EAF", accentLight: "4B6EAF", accentDark: "4B6EAF", sidebar: (1, 1), detail: (1, 1)),
    ]

    // Darcula palette. Secondary text is lightened from Darcula's 808080 (2.69:1 on the sidebar) to AAAAAA (4.57:1).
    private static let _fallbackAccent = "2F6FEB"
    private static let _darculaSidebar = "3C3F41"
    private static let _darculaDetail = "2B2B2B"
    private static let _darculaText = "BBBBBB"
    private static let _darculaSecondaryText = "AAAAAA"
    private static let _darculaCheck = "6A8759"

    var isDarkOnly: Bool {
        return id == "dracula"
    }

    // A graphite system accent makes primary buttons and steps look disabled, so Default falls back to a fixed blue (4.57:1 with white).
    var accentColor: Color {
        if let accent {
            return accent
        }
        let system = NSColor.controlAccentColor.usingColorSpace(.sRGB)
        if let system, system.saturationComponent >= 0.25 {
            return Color(nsColor: .controlAccentColor)
        }
        return Color(nsColor: Theme.rgb(Theme._fallbackAccent))
    }

    var cardFill: Color {
        if isDarkOnly {
            return Color(nsColor: Theme.rgb(Theme._darculaSidebar))
        }
        return Theme.dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.06))
    }

    var checkColor: Color {
        return isDarkOnly ? Color(nsColor: Theme.rgb(Theme._darculaCheck)) : Color.green
    }

    static func named(_ id: String) -> Theme {
        return all.first { $0.id == id } ?? all[0]
    }

    var accent: Color? {
        if id == "default" {
            return nil
        }
        return Theme.dynamic(light: Theme.rgb(accentLight), dark: Theme.rgb(accentDark))
    }

    var sidebarTint: Color {
        if isDarkOnly {
            return Color(nsColor: Theme.rgb(Theme._darculaSidebar))
        }
        return tint(sidebar)
    }

    var detailTint: Color {
        if isDarkOnly {
            return Color(nsColor: Theme.rgb(Theme._darculaDetail))
        }
        return tint(detail)
    }

    var textColors: (primary: Color, secondary: Color)? {
        if !isDarkOnly {
            return nil
        }
        return (Color(nsColor: Theme.rgb(Theme._darculaText)), Color(nsColor: Theme.rgb(Theme._darculaSecondaryText)))
    }

    var swatchColor: Color {
        return id == "default" ? Color.accentColor : Color(nsColor: Theme.rgb(swatch))
    }

    private func tint(_ amount: (light: Double, dark: Double)) -> Color {
        if id == "default" {
            return Color.clear
        }
        let base = Theme.rgb(swatch)
        return Theme.dynamic(light: base.withAlphaComponent(amount.light), dark: base.withAlphaComponent(amount.dark))
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        return Color(nsColor: NSColor(name: nil) { appearance in
            return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    static func rgb(_ hex: String) -> NSColor {
        let value = Int(hex, radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    func themed(_ model: AppModel) -> some View {
        let theme = Theme.named(model.config.app.colors)
        return self.tint(theme.accentColor).accentColor(theme.accentColor).modifier(ThemeText(theme: theme))
    }

    func themedForm(_ model: AppModel) -> some View {
        return self.formStyle(.grouped).font(.system(size: 13)).controlSize(.small).scrollContentBackground(.hidden).background(Theme.named(model.config.app.colors).detailTint).themed(model)
    }
}

private struct ThemeText: ViewModifier {
    let theme: Theme

    func body(content: Content) -> some View {
        if let colors = theme.textColors {
            content.foregroundStyle(colors.primary, colors.secondary)
        } else {
            content
        }
    }
}

struct ProjectRow: Identifiable {
    let path: String
    let last: Date?
    let count: Int
    let name: String
    var id: String { path }
}

final class AppModel: ObservableObject {
    static let inheritTag = ":inherit"

    @Published var config = Config()
    @Published var history: [HistoryEntry] = []
    @Published var selection: String?
    @Published var status = ""
    @Published var busy = false
    @Published var iconError = ""
    @Published var tools: [String: String] = [:]
    @Published var checks: [String] = []
    @Published var showGuide = false
    @Published var guideStep = 0
    @Published var testAllowed = false
    @Published var permission = ""
    private var _thumbnails: [String: NSImage] = [:]
    private var _stamps: [Date?] = []
    private var _watch: Timer?
    private let _watchIntervalMs = 2000

    init() {
        reload()
        // Hooks write these files while the app is open; a cheap poll of their dates picks that up.
        _watch = Timer.scheduledTimer(withTimeInterval: Double(_watchIntervalMs) / 1000, repeats: true) { [weak self] _ in
            guard let self, self.fileStamps() != self._stamps else {
                return
            }
            self.reload()
        }
    }

    private func fileStamps() -> [Date?] {
        return [Paths.historyFile, Paths.configFile].map { file in
            return (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        }
    }

    var rows: [ProjectRow] {
        var latest: [String: (Date, Int)] = [:]
        for entry in history {
            let current = latest[entry.project]
            latest[entry.project] = (max(current?.0 ?? .distantPast, entry.timestamp), (current?.1 ?? 0) + 1)
        }
        let paths = Set(latest.keys).union((config.projects ?? [:]).keys)
        let rows = paths.map { path in
            return ProjectRow(path: path, last: latest[path]?.0, count: latest[path]?.1 ?? 0, name: history.displayName(for: path))
        }
        return rows.sorted { left, right in
            return (left.last ?? .distantPast, right.path) > (right.last ?? .distantPast, left.path)
        }
    }

    var setupPrompt: String {
        return embeddedSection("__agent_prompt").map { String(decoding: $0, as: UTF8.self) } ?? "The setup prompt is missing from this binary."
    }

    func reload() {
        _stamps = fileStamps()
        do {
            config = try Config.load()
        } catch {
            status = "\(error)"
        }
        history = History.load(config: config)
        switch Theme.named(config.app.colors).isDarkOnly ? "dark" : config.app.look {
        case "light":
            NSApp?.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp?.appearance = nil
        }
        if let selection, !rows.contains(where: { $0.path == selection }) {
            self.selection = nil
        }
    }

    func select(_ path: String?) {
        reload()
        selection = path
    }

    func openGuide() {
        selection = nil
        showGuide = true
        guideStep = 1
        refreshTools()
    }

    func entries(for project: String) -> [HistoryEntry] {
        return history.filter { $0.project == project }.reversed()
    }

    // Effective icon and where it comes from. A nil project means the default icon.
    func icon(for project: String?) -> (path: String, origin: String) {
        let builtin = (try? Images.builtinImage().path) ?? ""
        let source = project.map { config.imageSource(forProject: $0) } ?? config.defaultImage.flatMap { image in
            return FileManager.default.fileExists(atPath: image) ? (image, nil) : nil
        }
        guard let source else {
            return (builtin, "Built-in Icon Notify icon")
        }
        if let folder = source.folder {
            return (source.path, folder == project ? "Set for this project" : "Inherited from \(folder)")
        }
        return (source.path, "Your default icon")
    }

    func thumbnail(_ path: String) -> NSImage {
        if let cached = _thumbnails[path] {
            return cached
        }
        let image = NSImage(contentsOfFile: path) ?? NSImage()
        _thumbnails[path] = image
        return image
    }

    // Every icon ever set is copied into the images folder, so its newest files are the recent icons.
    func recentIcons(limit: Int) -> [String] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.imagesDir, includingPropertiesForKeys: keys)) ?? []
        let images = files.filter { file in
            return ["png", "jpg"].contains(file.pathExtension.lowercased())
        }
        let dated = images.map { file in
            return (path: file.path, date: (try? file.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast)
        }
        return dated.sorted { $0.date > $1.date }.prefix(limit).map { $0.path }
    }

    func useRecentIcon(_ path: String, project: String?) {
        if project == nil && path == (try? Images.builtinImage().path) {
            resetIcon(project: nil)
            return
        }
        setIcon(path, project: project)
    }

    // Only images that the default, no project and not the built-in icon use can be removed.
    func removableIcons() -> Set<String> {
        let unused = (try? Cleanup.unusedImages()) ?? []
        return Set(unused.map { Paths.normalize($0.path) })
    }

    func removeRecentIcon(_ path: String) {
        perform("Removed from recents.") {
            guard try Cleanup.unusedImages().contains(where: { Paths.normalize($0.path) == Paths.normalize(path) }) else {
                throw CliError("This icon is in use, so it was kept.")
            }
            try Cleanup.delete([URL(fileURLWithPath: path)])
        }
    }

    func hasOwnIcon(_ project: String?) -> Bool {
        guard let project else {
            return config.defaultImage != nil
        }
        return config.projects?[project]?.image != nil
    }

    // The stored value for the picker: a sound name, "none", or the inherit tag for a project.
    func soundTag(event: String, project: String?) -> String {
        guard let project else {
            return config.sounds?[event] ?? Sounds.silent
        }
        return config.projects?[project]?.sounds?[event] ?? AppModel.inheritTag
    }

    func inheritedSound(event: String, project: String) -> String {
        let parent = (project as NSString).deletingLastPathComponent
        let source = project == "/" ? config.soundSource(event: event, project: nil) : config.soundSource(event: event, project: parent)
        return source?.name ?? Sounds.silent
    }

    func effectiveSound(event: String, project: String?) -> String {
        let tag = soundTag(event: event, project: project)
        if tag == AppModel.inheritTag, let project {
            return inheritedSound(event: event, project: project)
        }
        return tag
    }

    func setSound(_ tag: String, event: String, project: String?) {
        do {
            try Cli.setSound(tag == AppModel.inheritTag ? nil : tag, for: event, project: project)
            status = ""
        } catch {
            status = "\(error)"
        }
        reload()
    }

    func setIcon(_ source: String, project: String?, done: @escaping (Bool) -> Void = { _ in }) {
        iconError = ""
        perform("Icon saved. The first banner with a new icon asks for permission: click Allow.", {
            _ = try Cli.setImage(source, project: project)
        }, failed: { error in
            self.iconError = error
        }, done: done)
    }

    func resetIcon(project: String?) {
        perform("Icon reset.") {
            var config = try Config.load()
            if let project {
                config.updateProject(project) { settings in
                    settings.image = nil
                }
            } else {
                config.defaultImage = nil
            }
            try config.save()
        }
    }

    func sendTest(project: String) {
        perform("Test notification sent.") {
            let config = try Config.load()
            let sound = try Cli.resolveSound(explicit: nil, event: "done", project: project, config: config)
            let title = Cli.defaultTitle(source: MainApp.displayName, project: project, format: config.app.title)
            try Cli.post(title: title, message: "Test notification", sound: sound, project: project, cwd: project, warn: false, event: "manual", source: MainApp.displayName)
        }
    }

    func isEnabled(_ project: String) -> Bool {
        return config.isEnabled(project: project)
    }

    func setEnabled(_ enabled: Bool, project: String) {
        do {
            try Cli.setEnabled(enabled, project: project)
            status = ""
        } catch {
            status = "\(error)"
        }
        reload()
    }

    func clearHistory(project: String?) {
        perform("History cleared.") {
            try History.clear(project: project)
        }
    }

    // The icon images and helper apps stay on disk; "Clean up unused" removes them.
    func removeProject(_ project: String) {
        selection = nil
        perform("Project removed.") {
            try History.clear(project: project)
            var config = try Config.load()
            config.projects?[project] = nil
            if config.projects?.isEmpty == true {
                config.projects = nil
            }
            try config.save()
        }
    }

    func cleanUp(_ files: [URL]) {
        perform("Deleted \(files.count) unused item(s).") {
            try Cleanup.delete(files)
        }
    }

    func setSetting(_ key: String, _ value: String) {
        do {
            var config = try Config.load()
            var settings = config.app
            try settings.set(key, value)
            config.settings = settings
            try config.save()
            status = ""
        } catch {
            status = "\(error)"
        }
        reload()
    }

    func refreshTools() {
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [String: String] = [:]
            for id in AiTools.ids {
                if !AiTools.installed(id) {
                    found[id] = "Not installed"
                } else if !AiTools.connected(id) {
                    found[id] = "Installed, not connected"
                } else {
                    found[id] = id == "claude" && !AiTools.skillInstalled() ? "Connected, no agent skill" : "Connected"
                }
            }
            // The guide's test step is done once the default icon's helper reports a permission answer of yes.
            let home = Paths.home.path
            let app = try? Cli.helper(forProject: home).1
            let permission = app.flatMap { HelperStatus.read(for: $0) }?.authorizationStatus ?? ""
            DispatchQueue.main.async {
                self.tools = found
                self.permission = permission
                self.testAllowed = ["authorized", "provisional"].contains(permission)
            }
        }
    }

    func addSkill() {
        perform("Added the iconotify skill for Claude Code.", {
            try AiTools.installInstructions("claude")
        }, done: { _ in
            self.refreshTools()
        })
    }

    func setTool(_ id: String, connected: Bool) {
        perform(connected ? "Connected \(AiTools.name(id)). A backup of its settings was saved next to the file." : "Disconnected \(AiTools.name(id)).", {
            if connected {
                try AiTools.connect(id)
            } else {
                try AiTools.disconnect(id)
            }
        }, done: { _ in
            self.refreshTools()
        })
    }

    func runChecks() {
        checks = ["Checking..."]
        perform("Checks finished.") {
            var lines: [String] = []
            try Doctor.run(project: "/") { line in
                lines.append(line)
            }
            DispatchQueue.main.async {
                self.checks = lines
            }
        }
    }

    func copySetupPrompt() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(setupPrompt, forType: .string)
    }

    // Downloads and helper builds can take seconds, so they run off the main thread.
    private func perform(_ success: String, _ work: @escaping () throws -> Void, failed: ((String) -> Void)? = nil, done: ((Bool) -> Void)? = nil) {
        busy = true
        status = "Working..."
        DispatchQueue.global(qos: .userInitiated).async {
            var error: String?
            do {
                try work()
            } catch let thrown {
                error = "\(thrown)"
            }
            DispatchQueue.main.async {
                self.busy = false
                self.status = error.map { failed == nil ? $0 : "" } ?? success
                if let error {
                    failed?(error)
                }
                self.reload()
                done?(error == nil)
            }
        }
    }
}

private struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var _confirmClearAll = false

    var body: some View {
        // A plain split: NavigationSplitView in a hand-made NSWindow can open with its sidebar collapsed.
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $model.selection) {
                    Section("Projects") {
                        if model.rows.isEmpty {
                            Text("No projects yet")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(model.rows) { row in
                            ProjectRowView(model: model, row: row)
                                .tag(row.path)
                                .contextMenu {
                                    Button(model.isEnabled(row.path) ? "Turn off notifications" : "Turn on notifications") {
                                        model.setEnabled(!model.isEnabled(row.path), project: row.path)
                                    }
                                    Button("Clear history", role: .destructive) {
                                        model.clearHistory(project: row.path)
                                    }
                                }
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                Divider()
                HStack(spacing: 2) {
                    TrashButton(help: "Clear all history") {
                        _confirmClearAll = true
                    }
                    .disabled(model.history.isEmpty)
                    if model.config.app.isPaused {
                        Label("Paused", systemImage: "bell.slash").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        model.openGuide()
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(FooterIconButton())
                    .help("Setup guide")
                    .accessibilityLabel("Open the setup guide")
                    AppearanceMenu(model: model)
                    Button {
                        NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(FooterIconButton())
                    .help("Settings")
                    .accessibilityLabel("Settings")
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
            }
            .background(Theme.named(model.config.app.colors).sidebarTint)
            .frame(minWidth: 250, idealWidth: 270, maxWidth: 400)
            .alert("Clear all history?", isPresented: $_confirmClearAll) {
                Button("Clear all", role: .destructive) {
                    model.clearHistory(project: nil)
                }
                Button("Cancel", role: .cancel) {
                }
            } message: {
                Text("This deletes every recorded notification. Icons and sounds stay.")
            }
            Group {
                if let selection = model.selection {
                    ProjectDetailView(model: model, project: selection)
                        .id(selection)
                } else if model.rows.isEmpty || model.showGuide {
                    SetupGuide(model: model)
                } else {
                    HowToView(model: model)
                }
            }
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
        }
        .frame(minWidth: 760, minHeight: 480)
        .themed(model)
        .onChange(of: model.selection) { selection in
            if selection != nil {
                model.showGuide = false
            }
        }
    }
}

private struct AppearanceMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let darkOnly = Theme.named(model.config.app.colors).isDarkOnly
        let look = darkOnly ? "dark" : model.config.app.look
        Menu {
            Picker("Appearance", selection: settingBinding(model, "appearance", look)) {
                Label("Light", systemImage: "sun.max").tag("light")
                Label("Dark", systemImage: "moon").tag("dark")
                Label("System", systemImage: "circle.lefthalf.filled").tag("system")
            }
            .pickerStyle(.inline)
            .disabled(darkOnly)
            if darkOnly {
                Text("Dracula is always dark")
            }
            Picker("Theme", selection: settingBinding(model, "theme", model.config.app.colors)) {
                ForEach(Theme.all, id: \.id) { theme in
                    Text(theme.name).tag(theme.id)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: look == "light" ? "sun.max" : look == "dark" ? "moon" : "circle.lefthalf.filled")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(.secondary)
        .modifier(FooterIcon())
        .help("Appearance and theme")
        .accessibilityLabel("Appearance and theme")
    }
}

private struct SetupGuide: View {
    @ObservedObject var model: AppModel
    @State private var _finished = false
    @State private var _toast = ""
    private let _stepAnimationMs = 200
    private let _toastMs = 2500
    private let _tabs = ["Connect", "Personalize", "Try it", "Agent prompt"]

    private var step: Int {
        return max(model.guideStep, 1)
    }

    private var theme: Theme {
        return Theme.named(model.config.app.colors)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                stepBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                Divider()
                GeometryReader { area in
                    ScrollView {
                        VStack(alignment: .leading, spacing: GuideMetrics.cardSpacing) {
                            header
                                .padding(.top, 6)
                            content(wide: geo.size.width >= GuideMetrics.twoUpWidth)
                        }
                        .frame(maxWidth: GuideMetrics.contentWidth, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                        .frame(maxWidth: .infinity, minHeight: area.size.height)
                    }
                }
                .id(step)
                .transition(.opacity)
                .overlay(alignment: .bottom) {
                    if !_toast.isEmpty {
                        Text(_toast)
                            .font(.caption)
                            .lineLimit(2)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                            .padding(.horizontal, 24)
                            .padding(.bottom, 10)
                            .transition(.opacity)
                    }
                }
                Divider()
                bottomBar
            }
        }
        .font(.system(size: GuideMetrics.body))
        .controlSize(.large)
        .background(theme.detailTint)
        .themed(model)
        .onAppear {
            model.refreshTools()
            if model.guideStep == 0 {
                model.guideStep = firstUndone()
            }
        }
        .onDisappear {
            model.guideStep = 0
        }
        .onChange(of: model.status) { status in
            showToast(status)
        }
    }

    private func showToast(_ text: String) {
        guard !text.isEmpty else {
            return
        }
        withAnimation {
            _toast = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(_toastMs)) {
            if _toast == text {
                withAnimation {
                    _toast = ""
                }
            }
        }
    }

    private var bottomBar: some View {
        return HStack {
            Button("Previous") {
                go(step - 1)
            }
            .buttonStyle(.bordered)
            .disabled(step == 1)
            .keyboardShortcut("[", modifiers: .command)
            Spacer()
            Text("Step \(step) of 4").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(step == 4 ? "Done" : "Next") {
                if step < 4 {
                    go(step + 1)
                } else {
                    finish()
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .frame(height: GuideMetrics.barHeight)
        .background(alignment: .center) {
            arrowKeys
        }
    }

    private var stepBar: some View {
        return HStack(alignment: .top, spacing: 0) {
            ForEach(1...4, id: \.self) { number in
                stepDot(number)
                if number < 4 {
                    Rectangle()
                        .fill(number < step ? theme.accentColor : Color(nsColor: .separatorColor))
                        .frame(height: number < step ? 2 : 1)
                        .padding(.top, GuideMetrics.stepCircle / 2 + 3)
                }
            }
        }
        .frame(maxWidth: GuideMetrics.contentWidth)
        .frame(maxWidth: .infinity)
    }

    private func stepDot(_ number: Int) -> some View {
        let current = number == step
        let done = isDone(number)
        return Button {
            go(number)
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if done {
                        Circle().fill(theme.accentColor)
                        Image(systemName: "checkmark").font(.system(size: GuideMetrics.stepLabel, weight: .bold)).foregroundStyle(.white)
                    } else if current {
                        Circle().strokeBorder(theme.accentColor, lineWidth: 2)
                        Text("\(number)").font(.system(size: GuideMetrics.stepLabel, weight: .semibold)).foregroundStyle(theme.accentColor)
                    } else {
                        Circle().strokeBorder(Color.secondary, lineWidth: 1)
                        Text("\(number)").font(.system(size: GuideMetrics.stepLabel)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: GuideMetrics.stepCircle, height: GuideMetrics.stepCircle)
                .padding(3)
                .overlay(Circle().strokeBorder(theme.accentColor.opacity(current ? 0.45 : 0), lineWidth: 2))
                Text(_tabs[number - 1])
                    .font(.system(size: GuideMetrics.stepLabel, weight: current ? .semibold : .regular))
                    .foregroundStyle(current ? theme.accentColor : Color.secondary)
                    .fixedSize()
            }
            .frame(width: GuideMetrics.stepWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(number): \(_tabs[number - 1])\(done ? ", done" : "")")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private var header: some View {
        let parts: (String, String, String)
        switch step {
        case 1:
            parts = ("powerplug", "Connect your AI tools", "Icon Notify wires itself only into the tools installed on this Mac.")
        case 2:
            parts = ("paintbrush", "Make it yours", "The icon, sounds and look every project uses until you change it.")
        case 3:
            parts = ("bell.badge", "Try it", "Send a banner and check that macOS lets it through.")
        default:
            parts = ("text.bubble", "Let your AI agent do it", "An agent can do the whole setup for you with this prompt.")
        }
        return HStack(spacing: 14) {
            Image(systemName: parts.0)
                .font(.system(size: GuideMetrics.headerSymbol))
                .foregroundStyle(theme.accentColor)
                .frame(width: GuideMetrics.headerCircle, height: GuideMetrics.headerCircle)
                .background(Circle().fill(theme.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(parts.1).font(.system(size: GuideMetrics.title, weight: .semibold))
                Text(parts.2).font(.system(size: GuideMetrics.subtitle)).foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func content(wide: Bool) -> some View {
        switch step {
        case 1:
            split(wide) {
                Card(model: model, large: true, title: "AI tools") {
                    VStack(spacing: GuideMetrics.rowSpacing) {
                        ForEach(AiTools.ids, id: \.self) { id in
                            ToolRow(model: model, id: id, large: true)
                        }
                    }
                }
            } right: {
                Card(model: model, large: true, title: "Agent skill") {
                    SkillControls(model: model)
                }
            }
        case 2:
            split(wide) {
                Card(model: model, large: true, title: "Default icon") {
                    IconPreview(model: model)
                }
                Card(model: model, large: true, title: "Sounds") {
                    VStack(alignment: .leading, spacing: 8) {
                        SoundRow(model: model, project: nil, title: "Done", event: "done")
                        SoundRow(model: model, project: nil, title: "Action", event: "action")
                    }
                }
            } right: {
                Card(model: model, large: true, title: "Appearance") {
                    AppearanceControls(model: model)
                }
            }
        case 3:
            split(wide) {
                Card(model: model, large: true, title: "Test banner") {
                    TestControls(model: model)
                }
            } right: {
                Card(model: model, large: true, title: "Checks") {
                    ChecksList(model: model)
                }
            }
        default:
            split(wide) {
                Card(model: model, large: true, title: "Setup prompt") {
                    PromptView(model: model).frame(height: 240)
                }
            } right: {
                Card(model: model, large: true, title: "What the agent will do") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("- Check your macOS version and developer tools")
                        Text("- Ask you for an icon and two sounds")
                        Text("- Install Icon Notify and wire only its own tool")
                        Text("- Send a test banner and run the checks")
                    }
                }
            }
            if _finished {
                Label("Projects appear here after your agent's first notification", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func split<Left: View, Right: View>(_ wide: Bool, @ViewBuilder _ left: () -> Left, @ViewBuilder right: () -> Right) -> some View {
        if wide {
            HStack(alignment: .top, spacing: GuideMetrics.cardSpacing) {
                VStack(spacing: GuideMetrics.cardSpacing) {
                    left()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: GuideMetrics.cardSpacing) {
                    right()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: GuideMetrics.cardSpacing) {
                left()
                right()
            }
        }
    }

    // Hidden buttons give the window plain arrow and Cmd+] shortcuts without stealing them from a focused text field.
    private var arrowKeys: some View {
        return ZStack {
            Button("") {
                if !textHasFocus() {
                    go(step - 1)
                }
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            Button("") {
                if !textHasFocus() {
                    go(step + 1)
                }
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            Button("") {
                go(step + 1)
            }
            .keyboardShortcut("]", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func isDone(_ number: Int) -> Bool {
        switch number {
        case 1:
            return model.tools.values.contains { $0.hasPrefix("Connected") }
        case 2:
            return model.config.defaultImage != nil || model.config.sounds != nil
        case 3:
            return model.testAllowed
        default:
            return false
        }
    }

    private func firstUndone() -> Int {
        return (1...3).first { !isDone($0) } ?? 4
    }

    private func go(_ number: Int) {
        guard (1...4).contains(number), number != step else {
            return
        }
        _finished = false
        _toast = ""
        withAnimation(.easeInOut(duration: Double(_stepAnimationMs) / 1000)) {
            model.guideStep = number
        }
    }

    private func finish() {
        if model.rows.isEmpty {
            _finished = true
            return
        }
        model.showGuide = false
    }

    private func textHasFocus() -> Bool {
        return NSApp.keyWindow?.firstResponder is NSText
    }
}

private struct Card<Content: View>: View {
    @ObservedObject var model: AppModel
    var large = false
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: large ? GuideMetrics.cardTitle : 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            content
        }
        .padding(large ? GuideMetrics.cardPadding : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.named(model.config.app.colors).cardFill))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

private struct HowToView: View {
    @ObservedObject var model: AppModel
    @State private var _copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("How to use Icon Notify").font(.system(size: 17, weight: .semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14, alignment: .top)], spacing: 14) {
                    tip("Pick a project", "sidebar.left", "Choose a project on the left to set its icon and sounds.")
                    tip("Custom icon per project", "photo", "Drop in any image or link; recent icons are one click away.")
                    tip("Sounds", "speaker.wave.2", "Different sounds for done and for needs-you.")
                    tip("Click a banner", "cursorarrow.click", "Takes you back to the terminal that needs you.")
                    tip("Mute or pause", "bell.slash", "Turn a project off, or pause everything from the sidebar.")
                    tip("Let your agent do it", "sparkles", "Ask your AI agent to change icons or sounds for you.") {
                        Button(_copied ? "Copied" : "Copy agent prompt") {
                            model.copySetupPrompt()
                            _copied = true
                        }
                    }
                    tip("Connect AI tools", "point.3.connected.trianglepath.dotted", "Claude Code, Codex and Gemini CLI.") {
                        Button("Open setup guide") {
                            model.openGuide()
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.named(model.config.app.colors).detailTint)
    }

    private func tip(_ title: String, _ symbol: String, _ text: String) -> some View {
        return tip(title, symbol, text) {
            EmptyView()
        }
    }

    private func tip<Action: View>(_ title: String, _ symbol: String, _ text: String, @ViewBuilder action: () -> Action) -> some View {
        return Card(model: model, title: title) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.named(model.config.app.colors).accentColor)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 8) {
                    Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    action()
                }
            }
        }
    }
}

private struct ToolRow: View {
    @ObservedObject var model: AppModel
    let id: String
    var large = false

    private var symbol: String {
        switch id {
        case "claude":
            return "terminal"
        case "codex":
            return "chevron.left.forwardslash.chevron.right"
        default:
            return "sparkles"
        }
    }

    var body: some View {
        let state = model.tools[id] ?? ""
        let accent = Theme.named(model.config.app.colors).accentColor
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: large ? 18 : 13, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: large ? GuideMetrics.toolTile : 30, height: large ? GuideMetrics.toolTile : 30)
                .background(RoundedRectangle(cornerRadius: large ? 9 : 7).fill(accent.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(AiTools.name(id)).font(.system(size: large ? GuideMetrics.toolName : 13, weight: .medium))
                HStack(spacing: 5) {
                    Circle()
                        .fill(state.hasPrefix("Connected") ? Color.green : state == "Installed, not connected" ? Color.orange : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(state.isEmpty ? "Checking..." : state).font(.system(size: large ? GuideMetrics.toolStatus : 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if state == "Not installed", let url = URL(string: AiTools.installDocs(id)) {
                Link("How to install", destination: url).font(.caption)
            } else if state == "Installed, not connected" {
                Button("Connect") {
                    model.setTool(id, connected: true)
                }
                .buttonStyle(.borderedProminent)
            } else if state.hasPrefix("Connected") {
                Button("Disconnect") {
                    model.setTool(id, connected: false)
                }
                .buttonStyle(.bordered)
                .controlSize(large ? .regular : .small)
            }
        }
        .disabled(model.busy)
    }
}

// One size table for the setup guide, so its scale is tuned in one place.
private enum GuideMetrics {
    static let stepCircle: CGFloat = 36
    static let stepLabel: CGFloat = 15
    static let stepWidth: CGFloat = 130
    static let headerCircle: CGFloat = 64
    static let headerSymbol: CGFloat = 28
    static let title: CGFloat = 26
    static let subtitle: CGFloat = 15
    static let cardTitle: CGFloat = 12
    static let body: CGFloat = 15
    static let toolTile: CGFloat = 40
    static let toolName: CGFloat = 16
    static let toolStatus: CGFloat = 13
    static let rowSpacing: CGFloat = 14
    static let contentWidth: CGFloat = 860
    static let twoUpWidth: CGFloat = 760
    static let cardPadding: CGFloat = 20
    static let cardSpacing: CGFloat = 20
    static let barHeight: CGFloat = 52
}

private struct SkillControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let state = model.tools["claude"] ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text("Your agent can change Icon Notify for you when you ask in plain words.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\"Use ~/logo.png as the notification icon for this project\"")
                Text("\"Mute notifications here\"")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if state == "Connected, no agent skill" {
                Button("Add skill") {
                    model.addSkill()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy)
            } else if state == "Connected" {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.named(model.config.app.colors).checkColor)
                    Text("Skill added to Claude Code").foregroundStyle(.secondary)
                }
                .font(.caption)
            } else {
                Text("Connect Claude Code first to add the skill. Other tools get the same instructions when connected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct IconPreview: View {
    @ObservedObject var model: AppModel
    @State private var _showIcon = false

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: model.thumbnail(model.icon(for: nil).path))
                .resizable()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 6) {
                Text(model.hasOwnIcon(nil) ? "Custom icon" : "Built-in robot").fontWeight(.medium)
                Button("Change...") {
                    _showIcon = true
                }
                .buttonStyle(.bordered)
                .popover(isPresented: $_showIcon, arrowEdge: .bottom) {
                    IconControls(model: model, project: nil)
                        .padding(12)
                        .frame(width: 380)
                        .themed(model)
                }
            }
        }
    }
}

private struct ThemeSwatches: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Theme.all, id: \.id) { theme in
                Circle()
                    .fill(theme.swatchColor)
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: model.config.app.colors == theme.id ? 2 : 0))
                    .help(theme.name)
                    .onTapGesture {
                        model.setSetting("theme", theme.id)
                    }
                    .accessibilityLabel(theme.name)
                    .accessibilityAddTraits(.isButton)
            }
        }
    }
}

private struct AppearanceControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let darkOnly = Theme.named(model.config.app.colors).isDarkOnly
        VStack(alignment: .leading, spacing: 10) {
            Picker("Appearance", selection: settingBinding(model, "appearance", darkOnly ? "dark" : model.config.app.look)) {
                Text("Light").tag("light")
                Text("Dark").tag("dark")
                Text("System").tag("system")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(darkOnly)
            if darkOnly {
                Text("Dracula is always dark").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("Theme")
                Spacer()
                ThemeSwatches(model: model)
            }
        }
    }
}

private struct TestControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let home = Paths.home.path
        let permission: (String, Color) = {
            switch model.permission {
            case "authorized":
                return ("Allowed", Theme.named(model.config.app.colors).checkColor)
            case "provisional":
                return ("Allowed quietly", Color.orange)
            case "denied":
                return ("Denied", Color.red)
            default:
                return ("Not asked yet", Color.secondary)
            }
        }()
        VStack(alignment: .leading, spacing: 8) {
            Button("Send test notification") {
                model.sendTest(project: home)
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(3000)) {
                    model.refreshTools()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy)
            Text("First banner asks permission: click Allow").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text("Permission")
                Circle().fill(permission.1).frame(width: 7, height: 7)
                Text(permission.0).foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.refreshTools()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Check again")
                .accessibilityLabel("Check permission again")
            }
            if model.permission == "denied", let url = URL(string: Doctor.settingsLink) {
                Link("Open Notification settings", destination: url).font(.caption)
            }
        }
    }
}

private struct ChecksList: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("Run checks") {
                model.runChecks()
            }
            .buttonStyle(.bordered)
            .disabled(model.busy)
            ForEach(Array(model.checks.enumerated()), id: \.offset) { _, line in
                if line.contains(Doctor.settingsLink), let url = URL(string: Doctor.settingsLink) {
                    Link("Open Notification settings", destination: url).font(.caption)
                } else {
                    Text(line).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct PromptView: View {
    @ObservedObject var model: AppModel
    @State private var _copied = false
    private let _copiedResetMs = 1500

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text("Paste this into any AI coding agent and it sets up Icon Notify for you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(_copied ? "Copied" : "Copy") {
                    model.copySetupPrompt()
                    _copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(_copiedResetMs)) {
                        _copied = false
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            ScrollView {
                Text(model.setupPrompt)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: .separatorColor)))
        }
    }
}

private struct ProjectRowView: View {
    @ObservedObject var model: AppModel
    let row: ProjectRow

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: model.thumbnail(model.icon(for: row.path).path))
                .resizable()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(row.name).font(.system(size: 13, weight: .medium)).lineLimit(2).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                    if !model.isEnabled(row.path) {
                        Image(systemName: "bell.slash").font(.system(size: 11)).help("Notifications are off")
                    }
                }
                Text(URL(fileURLWithPath: row.path).lastPathComponent).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(shortDate(row.last)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                Text("\(row.count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
        }
        .padding(.vertical, 1)
        .opacity(model.isEnabled(row.path) ? 1 : 0.5)
        .help(row.path)
    }

    private func shortDate(_ date: Date?) -> String {
        guard let date else {
            return "never"
        }
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }
}

private struct ProjectDetailView: View {
    @ObservedObject var model: AppModel
    let project: String
    @State private var _confirmRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card(model: model, title: "Project") {
                    Text(model.history.displayName(for: project)).font(.system(size: 15, weight: .semibold)).textSelection(.enabled)
                    Text(project).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).help(project)
                    HStack {
                        Text("Notifications")
                        Spacer()
                        Toggle("Notifications", isOn: Binding(get: {
                            return model.isEnabled(project)
                        }, set: { enabled in
                            model.setEnabled(enabled, project: project)
                        }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                    if !model.isEnabled(project) {
                        Text("Off: no banners or sounds from this project or its sub-folders").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Send test notification") {
                            model.sendTest(project: project)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Remove project...") {
                            _confirmRemove = true
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        TrashButton(help: "Clear this project's history") {
                            model.clearHistory(project: project)
                        }
                        .disabled(model.entries(for: project).isEmpty)
                    }
                    .disabled(model.busy)
                }
                Card(model: model, title: "Icon") {
                    IconControls(model: model, project: project)
                }
                Card(model: model, title: "Sounds") {
                    SoundRow(model: model, project: project, title: "Done", event: "done")
                    SoundRow(model: model, project: project, title: "Action", event: "action")
                }
                Card(model: model, title: "Recent notifications") {
                    let entries = model.entries(for: project)
                    if entries.isEmpty {
                        Text("No notifications yet").foregroundStyle(.secondary)
                    }
                    ForEach(Array(entries.prefix(50).enumerated()), id: \.offset) { _, entry in
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened)).font(.caption).frame(width: 130, alignment: .leading)
                            Text(entry.event).font(.caption).foregroundStyle(.secondary).frame(width: 55, alignment: .leading)
                            Text(entry.source ?? "").font(.caption).foregroundStyle(.secondary).frame(width: 85, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    if entry.muted == true {
                                        Image(systemName: "bell.slash").foregroundStyle(.secondary).help("Muted: no banner was shown")
                                    }
                                    Text(entry.message).lineLimit(2)
                                }
                                if let sub = entry.cwd.flatMap({ Cli.relativePath($0, in: project) }) {
                                    Text(sub).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                StatusLine(model: model)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .font(.system(size: 13))
        .background(Theme.named(model.config.app.colors).detailTint)
        .themed(model)
        .alert("Remove this project?", isPresented: $_confirmRemove) {
            Button("Remove", role: .destructive) {
                model.removeProject(project)
            }
            Button("Cancel", role: .cancel) {
            }
        } message: {
            Text("This clears its history and removes its own icon and sounds. The image files stay on disk.")
        }
    }
}

private struct TrashButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash").foregroundStyle(.red)
        }
        .buttonStyle(FooterIconButton())
        .help(help)
        .accessibilityLabel(help)
    }
}

// Shared look for the small icon buttons, so buttons and the appearance menu match.
private struct FooterIconButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(.secondary)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .modifier(FooterIcon())
    }
}

private struct FooterIcon: ViewModifier {
    @Environment(\.isEnabled) private var _isEnabled
    @State private var _hovering = false

    func body(content: Content) -> some View {
        return content
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(_hovering && _isEnabled ? 0.08 : 0)))
            .contentShape(Rectangle())
            .opacity(_isEnabled ? 1 : 0.4)
            .onHover { hovering in
                _hovering = hovering
            }
    }
}

private struct StatusLine: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if !model.status.isEmpty {
            Text(model.status).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// Shared by a project and by the default icon in Settings (project nil).
private struct IconControls: View {
    @ObservedObject var model: AppModel
    let project: String?
    @State private var _link = ""

    private var linkIsValid: Bool {
        guard let url = URL(string: _link.trimmingCharacters(in: .whitespaces)), url.host != nil else {
            return false
        }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    var body: some View {
        let icon = model.icon(for: project)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 2) {
                    Image(nsImage: model.thumbnail(icon.path))
                        .resizable()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(.secondary))
                        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                            return drop(providers)
                        }
                        .help("Drop a PNG or JPG here")
                    Text(icon.origin).font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if project == nil {
                        Text(model.hasOwnIcon(nil) ? "Custom" : "Built-in").font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: Capsule())
                    }
                    HStack {
                        Button("Choose image...") {
                            chooseImage()
                        }
                        Button(project == nil ? "Reset to Icon Notify icon" : "Reset to inherited") {
                            model.resetIcon(project: project)
                        }
                        .disabled(!model.hasOwnIcon(project))
                    }
                    Text("The first banner with a new icon asks for permission: click Allow.").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("Image link")
                TextField("", text: $_link, prompt: Text("Paste a link to a PNG or JPG"))
                    .labelsHidden()
                if model.busy {
                    ProgressView().controlSize(.small)
                }
                Button("Use") {
                    model.setIcon(_link.trimmingCharacters(in: .whitespaces), project: project) { ok in
                        if ok {
                            _link = ""
                        }
                    }
                }
                .disabled(!linkIsValid || model.busy)
            }
            RecentIcons(model: model, project: project, current: icon.path)
            if !model.iconError.isEmpty {
                Text(model.iconError).font(.caption).foregroundStyle(.red)
            }
        }
        .disabled(model.busy)
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.setIcon(url.path, project: project)
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else {
            return false
        }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else {
                return
            }
            DispatchQueue.main.async {
                model.setIcon(url.path, project: project)
            }
        }
        return true
    }
}

private struct RecentIcons: View {
    @ObservedObject var model: AppModel
    let project: String?
    let current: String
    @State private var _hovered: String?
    @State private var _badgeHovered: String?

    var body: some View {
        let recents = model.recentIcons(limit: 6)
        let removable = model.removableIcons()
        let accent = Theme.named(model.config.app.colors).accentColor
        if recents.contains(where: { $0 != current }) {
            HStack(spacing: 6) {
                Text("Recent").font(.caption).foregroundStyle(.secondary)
                ForEach(recents, id: \.self) { path in
                    let inUse = path == current
                    let canRemove = !inUse && removable.contains(Paths.normalize(path))
                    Image(nsImage: model.thumbnail(path))
                        .resizable()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 8).fill(_hovered == path && !inUse ? Color.primary.opacity(0.08) : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(inUse ? accent : Color.clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            _hovered = hovering ? path : nil
                        }
                        .onTapGesture {
                            if !inUse {
                                model.useRecentIcon(path, project: project)
                            }
                        }
                        .help(inUse ? "In use" : "Use this icon")
                        .overlay(alignment: .topTrailing) {
                            if canRemove && (_hovered == path || _badgeHovered == path) {
                                removeBadge(path)
                            }
                        }
                        .contextMenu {
                            if canRemove {
                                Button("Remove from Recents") {
                                    model.removeRecentIcon(path)
                                }
                            }
                        }
                }
            }
        }
    }

    private func removeBadge(_ path: String) -> some View {
        let hot = _badgeHovered == path
        return Image(systemName: "xmark")
            .font(.system(size: 7, weight: .bold))
            .foregroundStyle(hot ? Color.white : Color.secondary)
            .frame(width: 14, height: 14)
            .background(Circle().fill(hot ? Color.red.opacity(0.85) : Color(nsColor: .controlBackgroundColor)))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
            .contentShape(Circle())
            .onHover { hovering in
                _badgeHovered = hovering ? path : nil
            }
            .onTapGesture {
                _badgeHovered = nil
                model.removeRecentIcon(path)
            }
            .help("Remove from recents")
            .offset(x: 4, y: -4)
    }
}

private struct SoundRow: View {
    @ObservedObject var model: AppModel
    let project: String?
    let title: String
    let event: String

    var body: some View {
        let binding = Binding<String>(
            get: {
                return model.soundTag(event: event, project: project)
            },
            set: { tag in
                model.setSound(tag, event: event, project: project)
            }
        )
        HStack {
            Picker(title, selection: binding) {
                if let project {
                    Text("Inherited (\(model.inheritedSound(event: event, project: project)))").tag(AppModel.inheritTag)
                }
                Text("None").tag(Sounds.silent)
                ForEach(Sounds.available(), id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Button {
                NSSound(named: model.effectiveSound(event: event, project: project))?.play()
            } label: {
                Image(systemName: "play.fill")
            }
            .disabled(model.effectiveSound(event: event, project: project) == Sounds.silent)
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            GeneralTab(model: model).tabItem {
                Text("General")
            }
            BannersTab(model: model).tabItem {
                Text("Banners")
            }
            ToolsTab(model: model).tabItem {
                Text("AI tools")
            }
            MaintenanceTab(model: model).tabItem {
                Text("Maintenance")
            }
        }
        .padding()
        .frame(width: 560, height: 520)
        .themed(model)
    }
}

private func settingBinding<T>(_ model: AppModel, _ key: String, _ value: T) -> Binding<T> {
    return Binding<T>(
        get: {
            return value
        },
        set: { newValue in
            model.setSetting(key, "\(newValue)")
        }
    )
}

private struct GeneralTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Default icon") {
                IconControls(model: model, project: nil)
            }
            Section("Default sounds") {
                SoundRow(model: model, project: nil, title: "Done", event: "done")
                SoundRow(model: model, project: nil, title: "Action", event: "action")
            }
            Section {
                let darkOnly = Theme.named(model.config.app.colors).isDarkOnly
                Picker("Appearance", selection: settingBinding(model, "appearance", darkOnly ? "dark" : model.config.app.look)) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .disabled(darkOnly)
                if darkOnly {
                    Text("Dracula is always dark").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Theme")
                    Spacer()
                    ThemeSwatches(model: model)
                }
                Toggle("Pause all notifications", isOn: settingBinding(model, "paused", model.config.app.isPaused))
                Picker("When a banner is clicked", selection: settingBinding(model, "click-action", model.config.app.onClick)) {
                    Text("Go to the terminal").tag("terminal")
                    Text("Open Icon Notify").tag("app")
                    Text("Do nothing").tag("nothing")
                }
                Toggle("Record notification history", isOn: settingBinding(model, "record-history", model.config.app.recordsHistory))
            }
            StatusLine(model: model)
        }
        .themedForm(model)
    }
}

private struct BannersTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let limit = model.config.app.messageLimit
        Form {
            Picker("Title", selection: settingBinding(model, "title-format", model.config.app.title)) {
                Text("<Tool> - <Project>").tag("tool-project")
                Text("<Project>").tag("project")
                Text("<Tool>").tag("tool")
            }
            Stepper("Maximum message length: \(limit)", value: settingBinding(model, "max-message-length", limit), in: 60...300, step: 10)
        }
        .themedForm(model)
    }
}

private struct ToolsTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Connections") {
                ForEach(AiTools.ids, id: \.self) { id in
                    ToolRow(model: model, id: id)
                }
                StatusLine(model: model)
            }
            Section("Agent skill") {
                SkillControls(model: model)
            }
            Section("Setup prompt") {
                PromptView(model: model).frame(height: 200)
            }
        }
        .themedForm(model)
        .onAppear {
            model.refreshTools()
        }
    }
}

private struct MaintenanceTab: View {
    @ObservedObject var model: AppModel
    @State private var _confirmClearAll = false
    @State private var _unused: [URL] = []
    @State private var _confirmClean = false

    var body: some View {
        let limit = model.config.app.historySize
        Form {
            Section("History") {
                Stepper("Keep the newest \(limit) notifications", value: settingBinding(model, "history-limit", limit), in: 100...10_000, step: 100)
                HStack {
                    Text("Clear all history")
                    Spacer()
                    TrashButton(help: "Clear all history") {
                        _confirmClearAll = true
                    }
                }
            }
            Section("Files") {
                Button("Clean up unused") {
                    _unused = (try? Cleanup.unusedFiles()) ?? []
                    _confirmClean = true
                }
                Text("Deletes helper apps and copied images that no icon setting uses.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Checks") {
                ChecksList(model: model)
            }
            StatusLine(model: model)
            Text("Icon Notify \(MainApp.version)").font(.caption).foregroundStyle(.secondary)
        }
        .themedForm(model)
        .alert("Clear all history?", isPresented: $_confirmClearAll) {
            Button("Clear all", role: .destructive) {
                model.clearHistory(project: nil)
            }
            Button("Cancel", role: .cancel) {
            }
        }
        .alert(_unused.isEmpty ? "Nothing to clean up" : "Delete \(_unused.count) unused item(s)?", isPresented: $_confirmClean) {
            if !_unused.isEmpty {
                Button("Delete", role: .destructive) {
                    model.cleanUp(_unused)
                }
            }
            Button(_unused.isEmpty ? "OK" : "Cancel", role: .cancel) {
            }
        } message: {
            Text(_unused.prefix(10).map { $0.lastPathComponent }.joined(separator: "\n") + (_unused.count > 10 ? "\n..." : ""))
        }
    }
}
