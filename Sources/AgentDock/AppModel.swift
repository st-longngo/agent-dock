import AppKit
import SwiftUI

/// Holds only the menu bar label image. Kept apart from AppModel so the 8 fps animation
/// re-renders just the label, not the dropdown panel (which SwiftUI keeps alive once opened).
final class LabelModel: ObservableObject {
    static let shared = LabelModel()
    @Published var image: NSImage = LabelRenderer.image(mode: .resting, frame: 0, segments: [])
}

/// Central state: polls the hook files, picks the session to surface, and renders the menu bar label.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var rows: [Session] = []
    @Published private(set) var lead: Session?
    @Published private(set) var usage: Usage?
    @Published private(set) var probeStatus: UsageProbe.Status = .idle
    @Published private(set) var installError: String?
    @Published private(set) var desktopRunning = false

    /// Menu bar status text and elapsed timer, shown or hidden together.
    @Published var showStatus: Bool { didSet { defaults.set(showStatus, forKey: "showStatus"); renderLabel() } }
    /// Menu bar icon color; follows the menu bar (black/white) by default.
    @Published var iconColor: IconColor { didSet { defaults.set(iconColor.rawValue, forKey: "iconColor"); renderLabel() } }
    /// Shows the "Your usage limits" section in the dropdown. Usage never appears in the menu bar.
    @Published var showUsage: Bool { didSet { defaults.set(showUsage, forKey: "showUsage"); poll() } }

    /// Idle rows quiet for longer than this are hidden from the dropdown (at least one row stays).
    /// Render-only: the session still counts and its file stays.
    @Published var hideIdleAfter: HideIdleAfter { didSet { defaults.set(hideIdleAfter.rawValue, forKey: "hideIdleAfter"); poll() } }

    private let defaults = UserDefaults.standard
    private let store = SessionStore()
    private let usageStore = UsageStore()
    private let probe = UsageProbe()
    private var lifecycle: Lifecycle?
    private var timer: Timer?
    private var tickCount = 0
    private var frame = 0
    private var lastLabelKey = ""
    private var publishedImageWidth: CGFloat = 0
    private static let debug = ProcessInfo.processInfo.environment["AGENT_DOCK_DEBUG"] == "1"

    private init() {
        // On by default: MenuBarFit trims the text, then the timer, when the notch leaves too little room.
        defaults.register(defaults: ["showStatus": true, "showUsage": true,
                                      "iconColor": IconColor.system.rawValue,
                                      "hideIdleAfter": HideIdleAfter.min15.rawValue])
        // One-time migration from the separate "Show timer" / "Show text" toggles: on if either was on.
        if defaults.object(forKey: "showStatus") == nil,
           defaults.object(forKey: "showTimer") != nil || defaults.object(forKey: "showText") != nil {
            defaults.set(defaults.bool(forKey: "showTimer") || defaults.bool(forKey: "showText"), forKey: "showStatus")
        }
        defaults.removeObject(forKey: "showTimer")
        defaults.removeObject(forKey: "showText")
        showStatus = defaults.bool(forKey: "showStatus")
        showUsage = defaults.bool(forKey: "showUsage")
        iconColor = IconColor(rawValue: defaults.string(forKey: "iconColor") ?? "") ?? .system
        hideIdleAfter = HideIdleAfter(rawValue: defaults.integer(forKey: "hideIdleAfter")) ?? .min15
        probe.onFinish = { [weak self] in
            guard let self else { return }
            if self.probeStatus != self.probe.status { self.probeStatus = self.probe.status }
            self.poll()
        }
    }

    func start() {
        guard timer == nil else { return }
        lifecycle = Lifecycle()
        HookInstaller.installIfNeeded { [weak self] err in self?.installError = err }
        poll()
        // 8 fps drives the animation; the files are polled every 3rd tick (~2.7 Hz).
        let t = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        tickCount &+= 1
        if tickCount % 3 == 0 { poll() }
        if lead?.eff.isWorking == true { frame &+= 1 }
        renderLabel()
    }

    private func poll() {
        let now = Date().timeIntervalSince1970
        store.reload(now: now)
        let all = Array(store.sessions.values)

        // Highest priority wins; within a tier, the most recently active session.
        let newLead = all.max { a, b in
            a.eff.priority == b.eff.priority ? a.ts < b.ts : a.eff.priority < b.eff.priority
        }
        if newLead != lead { lead = newLead }

        let newRows = visibleRows(all, now: now)
        if newRows != rows { rows = newRows }

        let newUsage = usageStore.load(now: now)
        if newUsage != usage { usage = newUsage }
        // Only spend a background `claude /usage` run when the usage section is shown.
        if showUsage { probe.runIfDue(usageUpdatedAt: usageStore.lastUpdatedAt) }

        lifecycle?.check(sessionFileCount: store.fileNames().count)
        if let running = lifecycle?.desktopRunning, running != desktopRunning { desktopRunning = running }
    }

    private func visibleRows(_ all: [Session], now: Double) -> [Session] {
        // Desktop conversations that were merely opened stay hidden until they do something.
        let started = all.filter { $0.started }
        let hideAfter = Double(hideIdleAfter.rawValue)
        var visible = started.filter { $0.eff != .idle || hideAfter == 0 || now - $0.ts <= hideAfter }
        if visible.isEmpty, let recent = started.max(by: { $0.ts < $1.ts }) { visible = [recent] }
        return visible.sorted {
            $0.eff.priority != $1.eff.priority ? $0.eff.priority > $1.eff.priority
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    // MARK: label

    private func renderLabel() {
        let now = Date().timeIntervalSince1970
        let mode: LabelRenderer.IconMode

        var text: LabelRenderer.Segment?
        var timer: LabelRenderer.Segment?
        switch lead?.eff {
        case .permission:
            mode = .permission
            if showStatus { text = .init(text: "Awaiting permission") }
        case .thinking?, .tool?:
            mode = .working
            if showStatus, let l = lead?.label, !l.isEmpty { text = .init(text: l) }
            if showStatus, let s = lead?.startedAt, s > 0 {
                timer = .init(text: Self.elapsed(Int(max(0, now - s))))
            }
        default:
            mode = .resting
        }

        // Richest first; drop the status text, then the timer, rather than let macOS hide the item.
        var candidates: [[LabelRenderer.Segment]] = [[text, timer].compactMap { $0 }]
        if text != nil, let timer { candidates.append([timer]) }
        if candidates.last?.isEmpty == false { candidates.append([]) }
        let window = MenuBarFit.statusWindow()
        let i = MenuBarFit.pick(candidateWidths: candidates.map { LabelRenderer.width(segments: $0) },
                                padding: measuredPadding(window), limit: MenuBarFit.limit(statusWindow: window))
        let segments = candidates[i]
        if Self.debug, candidates.count > 1 {
            let limit = MenuBarFit.limit(statusWindow: window).map { "\(Int($0))" } ?? "none"
            FileHandle.standardError.write(Data("fit: window=\(window != nil) limit=\(limit) padding=\(Int(measuredPadding(window))) widths=\(candidates.map { Int(LabelRenderer.width(segments: $0)) }) picked=\(i)\n".utf8))
        }

        let key = "\(mode)|\(iconColor)|\(mode == .working ? frame % LabelRenderer.framesPerTurn : 0)|\(segments)"
        guard key != lastLabelKey else { return }
        lastLabelKey = key
        let image = LabelRenderer.image(mode: mode, frame: frame, segments: segments, color: iconColor)
        publishedImageWidth = image.size.width
        LabelModel.shared.image = image
    }

    /// Status item width minus the image it shows (button insets), measured once an image is up.
    private func measuredPadding(_ window: NSWindow?) -> CGFloat {
        guard let w = window?.frame.width, publishedImageWidth > 0, w > publishedImageWidth else {
            return MenuBarFit.defaultPadding
        }
        return w - publishedImageWidth
    }

    /// "1m 1s" / "43s", Claude Code's elapsed-clock style.
    static func elapsed(_ secs: Int) -> String {
        let h = secs / 3600, m = (secs % 3600) / 60, s = secs % 60
        if h > 0 { return "\(h)h \(m)m" }
        return m > 0 ? "\(m)m \(s)s" : "\(s)s"
    }

    // MARK: actions

    /// Desktop session → bring the Claude app forward. CLI session → bring its terminal app forward
    /// (focusing the exact tab would need an Automation permission; out of scope for the MVP).
    func open(_ s: Session) {
        if s.isDesktop { openClaude(); return }
        let app: String
        switch s.termProgram {
        case "Apple_Terminal": app = "Terminal"
        case "iTerm.app": app = "iTerm"
        case "vscode": app = "Visual Studio Code"
        case "WarpTerminal": app = "Warp"
        case "": return
        default: app = s.termProgram // Ghostty, WezTerm, kitty, …
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", app]
        try? p.run()
    }

    func openClaude() {
        let ws = NSWorkspace.shared
        if let url = ws.urlForApplication(withBundleIdentifier: Lifecycle.desktopBundleID) {
            ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Manual refresh from the menu, regardless of the background schedule.
    func refreshUsage() { probe.run() }

    func quit() { Lifecycle.quitByUser() }
}

/// "Hide idle after" choices, in seconds (as claude-status-bar offers them). 0 = never hide.
enum HideIdleAfter: Int, CaseIterable, Identifiable {
    case min5 = 300, min15 = 900, min30 = 1800, hour1 = 3600, never = 0
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .min5: return "5 minutes"
        case .min15: return "15 minutes"
        case .min30: return "30 minutes"
        case .hour1: return "1 hour"
        case .never: return "Never"
        }
    }
}
