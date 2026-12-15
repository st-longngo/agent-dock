import AppKit

/// The app is started by the hooks and quits itself once nothing needs it:
/// no live session file and the Claude desktop app is not running.
final class Lifecycle {
    static let desktopBundleID = "com.anthropic.claudefordesktop"

    private let launchedAt = Date()
    private let launchGrace: TimeInterval = 5   // settle time after launch
    private let idleQuitDelay: TimeInterval = 3 // "not needed" must last this long
    private var notNeededSince: Date?
    private(set) var desktopRunning = false
    private let autoQuitDisabled = ProcessInfo.processInfo.environment["AGENT_DOCK_NO_AUTOQUIT"] == "1"

    init() {
        // Any launch clears an earlier explicit Quit (hooks only relaunch us when it's absent,
        // so a launch with the marker present was a manual one).
        try? FileManager.default.removeItem(atPath: Paths.quitMarker)
        desktopRunning = Self.desktopRunningLive()
        let nc = NSWorkspace.shared.notificationCenter
        for (name, running) in [(NSWorkspace.didLaunchApplicationNotification, true),
                                (NSWorkspace.didTerminateApplicationNotification, false)] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == Self.desktopBundleID else { return }
                self?.desktopRunning = running
            }
        }
    }

    static func desktopRunningLive() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: desktopBundleID).isEmpty
    }

    func check(sessionFileCount: Int) {
        if autoQuitDisabled { return }
        let now = Date()
        if now.timeIntervalSince(launchedAt) < launchGrace { return }
        if desktopRunning || sessionFileCount > 0 { notNeededSince = nil; return }
        guard let since = notNeededSince else { notNeededSince = now; return }
        if now.timeIntervalSince(since) >= idleQuitDelay {
            // A missed notification may only delay a quit, never quit under a live desktop app.
            if Self.desktopRunningLive() { desktopRunning = true; notNeededSince = nil; return }
            NSApp.terminate(nil)
        }
    }

    /// Menu Quit: the marker stops the hooks from relaunching us until the next new session.
    static func quitByUser() {
        try? FileManager.default.createDirectory(atPath: Paths.dataDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: Paths.quitMarker, contents: nil)
        NSApp.terminate(nil)
    }
}
