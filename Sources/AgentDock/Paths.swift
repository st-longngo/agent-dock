import Foundation

/// Where the hooks write and the app reads. `AGENT_DOCK_HOME` overrides the home
/// directory so the app can be smoke-tested without touching the real ~/.claude.
enum Paths {
    static let home = ProcessInfo.processInfo.environment["AGENT_DOCK_HOME"] ?? NSHomeDirectory()
    static let dataDir = (home as NSString).appendingPathComponent(".claude/agent-dock")
    static let stateDir = (dataDir as NSString).appendingPathComponent("state.d")
    static let usageFile = (dataDir as NSString).appendingPathComponent("usage.json")
    static let quitMarker = (dataDir as NSString).appendingPathComponent("quit-intent")
    /// The app bundle's path, read by the SessionStart hook to notice the app was trashed.
    static let appPathFile = (dataDir as NSString).appendingPathComponent("app-path")

    static func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
