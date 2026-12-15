import Foundation

/// What the menu bar shows for a session after the recovery rules are applied.
enum EffectiveState: String {
    case permission, thinking, tool, idle

    var isWorking: Bool { self == .thinking || self == .tool }

    /// A session awaiting your permission is never hidden behind one that is merely working.
    var priority: Int {
        switch self {
        case .permission: return 2
        case .thinking, .tool: return 1
        case .idle: return 0
        }
    }
}

/// One Claude Code session, as written by the hooks to state.d/<id>.json.
struct Session: Identifiable, Equatable {
    let id: String
    var state: String
    var label: String
    var project: String
    var cwd: String
    var transcript: String
    var entrypoint: String
    var termProgram: String
    var pid: Int32
    var started: Bool
    var startedAt: Double
    var ts: Double

    // Derived by the app.
    var branch = ""
    var displayName = ""
    var eff: EffectiveState = .idle

    init(id: String, json o: [String: Any]) {
        func str(_ k: String) -> String { o[k] as? String ?? "" }
        func num(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
        self.id = id
        state = str("state")
        label = str("label")
        project = str("project")
        cwd = str("cwd")
        transcript = str("transcript")
        entrypoint = str("entrypoint")
        termProgram = str("term_program")
        pid = Int32(truncatingIfNeeded: Int(num("pid")))
        started = o["started"] as? Bool ?? true
        startedAt = num("startedAt")
        ts = num("ts")
        displayName = project
    }

    var isDesktop: Bool { entrypoint == "claude-desktop" }
    var surfaceTag: String { isDesktop ? "APP" : (entrypoint.isEmpty && termProgram.isEmpty ? "" : "CLI") }
    var name: String { displayName.isEmpty ? (project.isEmpty ? "Claude" : project) : displayName }
}
