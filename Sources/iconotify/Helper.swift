import Foundation
import UserNotifications

// Runs inside a generated helper .app, so the banner carries that bundle's icon.
enum Helper {
    private static let _authorizationTimeoutMs = 120_000
    private static let _callTimeoutMs = 10_000
    private static let _clickWaitMs = 5_000
    private static let _clickPollMs = 50

    static func run(arguments: [String]) -> Int32 {
        guard let parsed = try? ParsedArguments(arguments) else {
            return 0
        }
        let center = UNUserNotificationCenter.current()
        let app = Bundle.main.bundleURL

        if parsed.flags.contains("--status-only") {
            return writeStatus(center: center, app: app) ? 0 : 1
        }
        guard let title = parsed.options["--title"], let message = parsed.options["--message"] else {
            return handleClick(center: center)
        }

        let presenter = ForegroundPresenter()
        center.delegate = presenter

        let granted = waitFor(timeoutMs: _authorizationTimeoutMs) { (done: @escaping (Bool) -> Void) in
            center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    printError("authorization failed: \(error.localizedDescription)")
                }
                done(granted)
            }
        }
        _ = writeStatus(center: center, app: app)
        guard granted == true else {
            printError("notifications are not allowed for \(Bundle.main.bundleIdentifier ?? "helper"); run `iconotify doctor`")
            return 1
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        var userInfo = TerminalSession(options: parsed.options).userInfo
        userInfo["project"] = parsed.options["--project"]
        content.userInfo = userInfo
        if let sound = parsed.options["--sound"] {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(Sounds.fileName(for: sound)))
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let added = waitFor(timeoutMs: _callTimeoutMs) { (done: @escaping (Bool) -> Void) in
            center.add(request) { error in
                if let error {
                    printError("posting failed: \(error.localizedDescription)")
                }
                done(error == nil)
            }
        }
        return added == true ? 0 : 1
    }

    // A click on a banner launches the helper without a payload and then delivers the response,
    // so it waits briefly for it. Without one, or without a known terminal, it opens the app instead.
    private static func handleClick(center: UNUserNotificationCenter) -> Int32 {
        let receiver = ClickReceiver()
        center.delegate = receiver
        let deadline = DispatchTime.now() + .milliseconds(_clickWaitMs)
        while receiver.userInfo.get() == nil && DispatchTime.now() < deadline {
            _ = receiver.received.wait(timeout: .now() + .milliseconds(_clickPollMs))
            CFRunLoopRunInMode(.defaultMode, 0, true)
        }
        let userInfo = receiver.userInfo.get() ?? [:]
        let action = ((try? Config.load()) ?? Config()).app.onClick
        if action == "nothing" {
            return 0
        }
        if action == "terminal" && TerminalSession(userInfo: userInfo).focus() {
            return 0
        }
        let project = userInfo["project"] as? String
        do {
            try MainApp.open(project: project?.isEmpty == false ? project : nil)
        } catch {
            printError("\(error)")
            return 1
        }
        return 0
    }

    private static func writeStatus(center: UNUserNotificationCenter, app: URL) -> Bool {
        let settings = waitFor(timeoutMs: _callTimeoutMs) { (done: @escaping (UNNotificationSettings) -> Void) in
            center.getNotificationSettings { settings in
                done(settings)
            }
        }
        guard let settings else {
            return false
        }
        do {
            try HelperStatus(settings).write(for: app)
            return true
        } catch {
            printError("cannot write status: \(error.localizedDescription)")
            return false
        }
    }

    private static func waitFor<T>(timeoutMs: Int, _ start: (@escaping (T) -> Void) -> Void) -> T? {
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<T>()
        start { value in
            box.set(value)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + .milliseconds(timeoutMs)) == .timedOut {
            printError("timed out after \(timeoutMs) ms")
            return nil
        }
        return box.get()
    }
}

final class ResultBox<T>: @unchecked Sendable {
    private let _lock = NSLock()
    private var _value: T?

    func set(_ value: T) {
        _lock.lock()
        _value = value
        _lock.unlock()
    }

    func get() -> T? {
        _lock.lock()
        defer {
            _lock.unlock()
        }
        return _value
    }
}

private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

private final class ClickReceiver: NSObject, UNUserNotificationCenterDelegate {
    let userInfo = ResultBox<[AnyHashable: Any]>()
    let received = DispatchSemaphore(value: 0)

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        userInfo.set(response.notification.request.content.userInfo)
        received.signal()
        completionHandler()
    }
}
