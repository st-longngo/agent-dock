import Foundation

/// Reads the current branch straight from .git/HEAD (no `git` process).
/// Handles subdirectories of a repo, worktrees (`.git` is a file), and detached HEADs.
enum GitBranch {
    static func branch(for cwd: String) -> String {
        guard !cwd.isEmpty, let head = headPath(cwd),
              let raw = try? String(contentsOfFile: head, encoding: .utf8) else { return "" }
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix("ref: ") {
            let ref = String(line.dropFirst(5))
            return ref.hasPrefix("refs/heads/") ? String(ref.dropFirst(11)) : ref
        }
        return String(line.prefix(7)) // detached: short SHA
    }

    private static func headPath(_ cwd: String) -> String? {
        let fm = FileManager.default
        var dir = cwd
        for _ in 0..<20 {
            let git = (dir as NSString).appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git, isDirectory: &isDir) {
                if isDir.boolValue { return (git as NSString).appendingPathComponent("HEAD") }
                // Worktree / submodule: ".git" is a file containing "gitdir: <path>".
                guard let text = try? String(contentsOfFile: git, encoding: .utf8),
                      let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir: ") }) else { return nil }
                var gitdir = String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces)
                if !gitdir.hasPrefix("/") { gitdir = (dir as NSString).appendingPathComponent(gitdir) }
                return (gitdir as NSString).appendingPathComponent("HEAD")
            }
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir || parent.isEmpty { return nil }
            dir = parent
        }
        return nil
    }
}
