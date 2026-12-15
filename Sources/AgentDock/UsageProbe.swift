import Foundation

/// Fetches usage limits by running `claude -p /usage` in the background and parsing its text,
/// so usage stays fresh even when only the Desktop app's Code tab is used (it never runs the
/// status line). The probe disables hooks (so it never shows up as a session), skips MCP
/// servers, keeps no transcript, and runs in its own folder.
///
/// Parsing Claude Code's human-readable output is not a stable interface: if the format
/// changes, the probe reports an error and the status-line source keeps working.
final class UsageProbe {
    enum Status: Equatable {
        case idle
        case running
        case cliNotFound
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastSuccess: Date?
    private var lastAttempt: Date?
    var onFinish: (() -> Void)?

    /// Background refresh cadence; failures back off longer so a broken CLI isn't relaunched constantly.
    let interval: TimeInterval = 5 * 60
    let failureBackoff: TimeInterval = 15 * 60
    let timeout: TimeInterval = 45

    static let probeDir = (Paths.dataDir as NSString).appendingPathComponent("usage-probe")

    /// Called from the poll loop. `usageUpdatedAt` is the newest usage from any source,
    /// so a fresh status-line sample also postpones the probe.
    func runIfDue(usageUpdatedAt: Double, now: Date = Date()) {
        guard status != .running else { return }
        let newest = max(usageUpdatedAt, lastSuccess?.timeIntervalSince1970 ?? 0)
        if now.timeIntervalSince1970 - newest < interval { return }
        if let last = lastAttempt {
            let wait: TimeInterval = { if case .idle = status { return interval } else { return failureBackoff } }()
            if now.timeIntervalSince(last) < wait { return }
        }
        run()
    }

    func run() {
        guard status != .running else { return }
        status = .running
        lastAttempt = Date()
        onFinish?()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.fetch(timeout: self?.timeout ?? 45)
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let usage):
                    Self.write(usage)
                    self.lastSuccess = Date()
                    self.status = .idle
                case .failure(let err):
                    self.status = err
                }
                self.onFinish?()
            }
        }
    }

    // MARK: running the CLI

    private enum ProbeResult { case success(Usage), failure(Status) }

    private static func fetch(timeout: TimeInterval) -> ProbeResult {
        guard let claude = findClaude() else { return .failure(.cliNotFound) }
        try? FileManager.default.createDirectory(atPath: probeDir, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = [
            "-p", "--no-session-persistence", "--strict-mcp-config",
            "--settings", #"{"remoteControlAtStartup":false,"disableAllHooks":true}"#,
            "/usage",
        ]
        p.currentDirectoryURL = URL(fileURLWithPath: probeDir)
        let env = ProcessInfo.processInfo.environment
        let binDir = (claude as NSString).deletingLastPathComponent
        p.environment = [
            "HOME": Paths.home,
            "USER": env["USER"] ?? NSUserName(),
            "PATH": "\(binDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "TERM": "dumb",
            "LANG": "en_US.UTF-8",
            "DISABLE_AUTOUPDATER": "1",
        ]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice

        do { try p.run() } catch { return .failure(.failed("Could not start claude: \(error.localizedDescription)")) }

        // Read concurrently so a full pipe can't stall the child; enforce the timeout.
        var data = Data()
        let reader = DispatchQueue(label: "usage-probe-read")
        let done = DispatchSemaphore(value: 0)
        reader.async { data = out.fileHandleForReading.readDataToEndOfFile(); done.signal() }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = done.wait(timeout: .now() + 2)
            return .failure(.failed("claude /usage timed out."))
        }
        p.waitUntilExit()
        cleanupProjectFolder()

        let text = String(data: data, encoding: .utf8) ?? ""
        guard let usage = parse(text, now: Date()) else {
            let first = text.split(separator: "\n").first.map(String.init) ?? "no output"
            return .failure(.failed("Couldn't read claude /usage output: \(first.prefix(120))"))
        }
        return .success(usage)
    }

    /// Writes the same usage.json the status-line wrapper writes, so UsageStore reads either source.
    private static func write(_ u: Usage) {
        func w(_ x: UsageWindow?) -> Any? {
            x.map { ["used_percentage": $0.usedPercentage, "resets_at": $0.resetsAt] }
        }
        var o: [String: Any] = ["ts": Int(u.updatedAt), "source": "cli"]
        if let five = w(u.fiveHour) { o["five_hour"] = five }
        if let seven = w(u.sevenDay) { o["seven_day"] = seven }
        guard let data = try? JSONSerialization.data(withJSONObject: o) else { return }
        try? FileManager.default.createDirectory(atPath: Paths.dataDir, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: Paths.usageFile), options: .atomic)
    }

    /// Even without persistence, Claude Code creates ~/.claude/projects/<probe dir>/memory (empty).
    /// Remove that folder only when it holds no files, so nothing of the user's is ever touched.
    private static func cleanupProjectFolder() {
        let fm = FileManager.default
        let projects = (Paths.home as NSString).appendingPathComponent(".claude/projects")
        guard let names = try? fm.contentsOfDirectory(atPath: projects) else { return }
        for name in names where name.hasSuffix("agent-dock-usage-probe") {
            let dir = (projects as NSString).appendingPathComponent(name)
            let files = fm.enumerator(atPath: dir)?.allObjects.compactMap { $0 as? String }.filter {
                var isDir: ObjCBool = false
                fm.fileExists(atPath: (dir as NSString).appendingPathComponent($0), isDirectory: &isDir)
                return !isDir.boolValue
            } ?? []
            if files.isEmpty { try? fm.removeItem(atPath: dir) }
        }
    }

    static func findClaude() -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let candidates = [home + "/.local/bin/claude", home + "/.claude/local/claude",
                          "/opt/homebrew/bin/claude", "/usr/local/bin/claude", home + "/.npm-global/bin/claude",
                          home + "/.volta/bin/claude", home + "/.bun/bin/claude"]
        if let hit = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) { return hit }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-ilc", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let path = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .split(separator: "\n").last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        return fm.isExecutableFile(atPath: path) ? path : nil
    }

    // MARK: parsing

    /// Parses lines like:
    ///   Current session: 3% used · 40m of 5h · resets Dec 15 at 7:10pm (Asia/Saigon)
    ///   Current week (all models): 66% used · day 7 of 7 · resets Dec 16 at 4am (Asia/Saigon)
    static func parse(_ text: String, now: Date) -> Usage? {
        var five: UsageWindow?, seven: UsageWindow?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if lower.hasPrefix("current session") {
                five = window(line, now: now)
            } else if lower.hasPrefix("current week (all models)") {
                seven = window(line, now: now)
            }
        }
        guard five != nil || seven != nil else { return nil }
        return Usage(fiveHour: five, sevenDay: seven, updatedAt: now.timeIntervalSince1970, source: "cli")
    }

    private static let percentRegex = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*%\s*used"#, options: .caseInsensitive)
    private static let resetRegex = try! NSRegularExpression(
        pattern: #"resets\s+(?:([A-Za-z]{3})[a-z]*\s+(\d{1,2})\s+at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s*(?:\(([^)]+)\))?"#,
        options: .caseInsensitive)

    private static func window(_ line: String, now: Date) -> UsageWindow? {
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let pm = percentRegex.firstMatch(in: line, range: full),
              let pct = Double(ns.substring(with: pm.range(at: 1))) else { return nil }
        var resets: Double = 0
        if let m = resetRegex.firstMatch(in: line, range: full) {
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            resets = resetDate(month: g(1), day: g(2).flatMap(Int.init), hour: Int(g(3) ?? "") ?? 0,
                               minute: Int(g(4) ?? "") ?? 0, ampm: g(5) ?? "am", zone: g(6), now: now)?
                .timeIntervalSince1970 ?? 0
        }
        return UsageWindow(usedPercentage: pct, resetsAt: resets)
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func resetDate(month: String?, day: Int?, hour: Int, minute: Int, ampm: String,
                          zone: String?, now: Date) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        var h = hour % 12
        if ampm.lowercased() == "pm" { h += 12 }
        var c = cal.dateComponents([.year, .month, .day], from: now)
        c.hour = h; c.minute = minute; c.second = 0
        if let mo = month.flatMap({ months.firstIndex(of: $0.lowercased()) }), let d = day {
            c.month = mo + 1; c.day = d
            guard var date = cal.date(from: c) else { return nil }
            // "Jan 2" seen in late December belongs to next year.
            if date < now.addingTimeInterval(-2 * 86400), let next = cal.date(byAdding: .year, value: 1, to: date) { date = next }
            return date
        }
        // Time only: the next occurrence of that time.
        guard var date = cal.date(from: c) else { return nil }
        if date < now, let next = cal.date(byAdding: .day, value: 1, to: date) { date = next }
        return date
    }
}
