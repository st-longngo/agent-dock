import Foundation
import Darwin

/// Mirrors state.d/ into memory. Files are re-parsed only when their mtime changes
/// (the hooks write atomically, so a changed mtime always means a complete file).
final class SessionStore {
    private(set) var sessions: [String: Session] = [:]
    private var mtimes: [String: Date] = [:]
    private var turnLineCache: [String: (mtime: Date?, line: String?)] = [:]

    /// Working sessions with no hook for this long are treated as idle (a turn that died silently,
    /// e.g. a usage-limit stop). Permission prompts can legitimately wait much longer.
    let workingCap: Double = 15 * 60
    let permissionCap: Double = 2 * 60 * 60
    /// Fallback reaping for files without a pid.
    let stalePruneAge: Double = 15 * 60

    func fileNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: Paths.stateDir)) ?? []).filter { $0.hasSuffix(".json") }
    }

    func reload(now: Double) {
        let fm = FileManager.default
        let files = fileNames()
        let present = Set(files)
        for key in Array(mtimes.keys) where !present.contains(key) {
            mtimes[key] = nil
            sessions[(key as NSString).deletingPathExtension] = nil
        }
        for f in files {
            let full = (Paths.stateDir as NSString).appendingPathComponent(f)
            guard let m = Paths.modificationDate(full), mtimes[f] != m else { continue }
            guard let data = fm.contents(atPath: full),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            mtimes[f] = m
            var s = Session(id: (f as NSString).deletingPathExtension, json: o)
            s.branch = GitBranch.branch(for: s.cwd) // only on a hook event, never on a bare tick
            sessions[s.id] = s
        }

        for id in Array(sessions.keys) {
            guard var s = sessions[id] else { continue }
            s.eff = effectiveState(s, now: now)
            // A session leaves when its `claude` process is gone (closed terminal, quit app).
            let dead = s.pid > 0 ? !pidAlive(s.pid) : (s.eff == .idle && now - s.ts > stalePruneAge)
            if dead {
                try? fm.removeItem(atPath: (Paths.stateDir as NSString).appendingPathComponent(id + ".json"))
                sessions[id] = nil
                mtimes[id + ".json"] = nil
                continue
            }
            sessions[id] = s
        }
        disambiguateNames()
    }

    /// Two clones/worktrees with the same folder name get their parent folder: "work/myrepo".
    private func disambiguateNames() {
        var cwdsByProject: [String: Set<String>] = [:]
        for s in sessions.values where !s.project.isEmpty && !s.cwd.isEmpty {
            cwdsByProject[s.project, default: []].insert(s.cwd)
        }
        for id in Array(sessions.keys) {
            guard var s = sessions[id] else { continue }
            if !s.cwd.isEmpty, (cwdsByProject[s.project]?.count ?? 0) > 1 {
                let parent = ((s.cwd as NSString).deletingLastPathComponent as NSString).lastPathComponent
                s.displayName = parent.isEmpty ? s.project : parent + "/" + s.project
            } else {
                s.displayName = s.project
            }
            sessions[id] = s
        }
    }

    private func pidAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    /// Recovery nets for states the hooks can't close out: an age cap, and Esc / Ctrl+C /
    /// a denied permission, which fire no hook but leave "[Request interrupted by user]" in the transcript.
    func effectiveState(_ s: Session, now: Double) -> EffectiveState {
        switch s.state {
        case "thinking", "tool", "permission":
            let cap = s.state == "permission" ? permissionCap : workingCap
            if now - s.ts > cap { return .idle }
            if !s.transcript.isEmpty, let m = Paths.modificationDate(s.transcript),
               m.timeIntervalSince1970 > s.ts + 0.5, // only text written after the last hook counts
               let last = cachedLastTurnLine(s.transcript, mtime: m),
               last.contains("interrupted by user") {
                return .idle
            }
            return EffectiveState(rawValue: s.state) ?? .idle
        default:
            return .idle
        }
    }

    private func cachedLastTurnLine(_ path: String, mtime: Date) -> String? {
        if let hit = turnLineCache[path], hit.mtime == mtime { return hit.line }
        let line = Self.lastTurnLine(path)
        turnLineCache[path] = (mtime, line)
        return line
    }

    /// The last user/assistant entry in a JSONL transcript, from its final ~8 KB.
    static func lastTurnLine(_ path: String) -> String? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        let start = size > 8192 ? size - 8192 : 0
        try? fh.seek(toOffset: start)
        guard let data = try? fh.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let d = line.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let type = o["type"] as? String else { continue }
            if type == "user" || type == "assistant" { return String(line) }
        }
        return nil
    }
}
