import Foundation
import AppKit

/// One rate-limit window (5-hour or 7-day), from Claude Code's statusLine `rate_limits`.
struct UsageWindow: Equatable {
    var usedPercentage: Double
    var resetsAt: Double // epoch seconds; 0 = unknown

    var level: UsageLevel { UsageLevel(percent: usedPercentage) }
}

enum UsageLevel {
    case normal, warning, critical
    init(percent: Double) {
        self = percent >= 95 ? .critical : (percent >= 80 ? .warning : .normal)
    }
}

struct Usage: Equatable {
    var fiveHour: UsageWindow?
    var sevenDay: UsageWindow?
    var updatedAt: Double
    /// "statusline" (Claude Code's status line) or "cli" (the background `claude /usage` probe).
    var source: String = "statusline"

    var isEmpty: Bool { fiveHour == nil && sevenDay == nil }
}

/// Reads ~/.claude/agent-dock/usage.json (written by statusline.js or UsageProbe),
/// re-parsing only on mtime change.
final class UsageStore {
    private var mtime: Date?
    private var cached: Usage?

    /// When the newest sample was taken, even if every window in it has since reset.
    var lastUpdatedAt: Double { cached?.updatedAt ?? 0 }

    func load(now: Double) -> Usage? {
        let m = Paths.modificationDate(Paths.usageFile)
        if m != mtime {
            mtime = m
            cached = m == nil ? nil : parse()
        }
        guard var u = cached else { return nil }
        // Claude Code drops a window once it resets; do the same so we never show a stale number.
        if let w = u.fiveHour, w.resetsAt > 0, w.resetsAt <= now { u.fiveHour = nil }
        if let w = u.sevenDay, w.resetsAt > 0, w.resetsAt <= now { u.sevenDay = nil }
        return u.isEmpty ? nil : u
    }

    private func parse() -> Usage? {
        guard let data = FileManager.default.contents(atPath: Paths.usageFile),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func window(_ k: String) -> UsageWindow? {
            guard let w = o[k] as? [String: Any], let p = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            return UsageWindow(usedPercentage: p, resetsAt: (w["resets_at"] as? NSNumber)?.doubleValue ?? 0)
        }
        return Usage(fiveHour: window("five_hour"), sevenDay: window("seven_day"),
                     updatedAt: (o["ts"] as? NSNumber)?.doubleValue ?? 0,
                     source: o["source"] as? String ?? "statusline")
    }
}
