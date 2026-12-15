import Foundation

/// Runs the bundled install.js on first launch and whenever the app version changes,
/// so updating the app refreshes its hooks with nothing to run by hand.
enum HookInstaller {
    static let installedVersionKey = "installedVersion"

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    /// hooks/ inside the app bundle's Resources, or AGENT_DOCK_HOOKS_DIR when running unbundled.
    static var hooksDir: String? {
        if let d = ProcessInfo.processInfo.environment["AGENT_DOCK_HOOKS_DIR"] { return d }
        return Bundle.main.resourceURL?.appendingPathComponent("hooks").path
    }

    /// Where this app bundle lives, for the SessionStart hook: once the bundle is in the Trash or
    /// gone, the hook removes Agent Dock from settings.json. Rewritten on every launch, so moving
    /// the app (e.g. from Downloads to Applications) is picked up.
    static func recordAppPath() {
        let bundle = Bundle.main.bundlePath
        guard bundle.hasSuffix(".app") else { return }  // unbundled debug run: nothing to watch
        try? FileManager.default.createDirectory(atPath: Paths.dataDir, withIntermediateDirectories: true)
        try? bundle.write(toFile: Paths.appPathFile, atomically: true, encoding: .utf8)
    }

    /// Whether ~/.claude/settings.json still has a command pointing into our data dir.
    static func hooksPresent() -> Bool {
        let settings = (Paths.home as NSString).appendingPathComponent(".claude/settings.json")
        guard let text = try? String(contentsOfFile: settings, encoding: .utf8) else { return false }
        return text.contains(Paths.dataDir)
    }

    /// Returns an error message to show in the menu, or nil on success / nothing to do.
    static func installIfNeeded(completion: @escaping (String?) -> Void) {
        let env = ProcessInfo.processInfo.environment
        if env["AGENT_DOCK_SKIP_INSTALL"] == "1" { return completion(nil) }
        let defaults = UserDefaults.standard
        recordAppPath()
        // Reinstall when the version changed, or when our hooks are gone from settings.json
        // (uninstall.js was run, or the hooks removed themselves after the app went to the Trash).
        if defaults.string(forKey: installedVersionKey) == appVersion, appVersion != "dev", hooksPresent() {
            return completion(nil)
        }
        guard let dir = hooksDir, FileManager.default.fileExists(atPath: dir + "/install.js") else {
            return completion("Hook scripts not found in the app bundle.")
        }

        DispatchQueue.global(qos: .utility).async {
            let result: String?
            if let node = findNode() {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: node)
                p.arguments = [dir + "/install.js"]
                var e = env
                e["HOME"] = Paths.home
                p.environment = e
                let err = Pipe()
                p.standardError = err
                p.standardOutput = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    if p.terminationStatus == 0 {
                        result = nil
                    } else {
                        let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        result = "Hook install failed: " + msg.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } catch {
                    result = "Hook install failed: \(error.localizedDescription)"
                }
            } else {
                result = "Node.js not found. Install Node, then reopen the app."
            }
            DispatchQueue.main.async {
                if result == nil { defaults.set(appVersion, forKey: installedVersionKey) }
                completion(result)
            }
        }
    }

    /// Apps launched from Finder get a minimal PATH, so look in the usual places,
    /// then fall back to asking the user's login shell.
    static func findNode() -> String? {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var candidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", home + "/.volta/bin/node"]
        for base in [home + "/.nvm/versions/node", home + "/.local/share/fnm/node-versions"] {
            let versions = ((try? fm.contentsOfDirectory(atPath: base)) ?? []).sorted().reversed()
            for v in versions {
                candidates.append("\(base)/\(v)/bin/node")
                candidates.append("\(base)/\(v)/installation/bin/node")
            }
        }
        if let hit = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) { return hit }

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-ilc", "command -v node"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let path = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .split(separator: "\n").last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        return fm.isExecutableFile(atPath: path) ? path : nil
    }
}
