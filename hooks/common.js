// Shared helpers for agent-dock's Claude Code hook scripts.
// Everything lives under ~/.claude/agent-dock/ (HOME can be overridden for tests).

const fs = require("fs");
const os = require("os");
const path = require("path");
const cp = require("child_process");

const BUNDLE_ID = "com.local.agentdock";
const EXEC_NAME = "AgentDock";

const dataDir = path.join(os.homedir(), ".claude", "agent-dock");
const stateDir = path.join(dataDir, "state.d");
const quitMarker = path.join(dataDir, "quit-intent");
const usagePath = path.join(dataDir, "usage.json");
// Written on every statusline run, with or without rate_limits, so the app can tell
// "status line never ran" (e.g. only Desktop sessions) from "ran but no limits reported".
const statuslineSeenPath = path.join(dataDir, "statusline-seen.json");
const configPath = path.join(dataDir, "config.json");
// The app bundle's path, written by the app on every launch (and by install.js).
const appPathFile = path.join(dataDir, "app-path");

const safeId = (s) => String(s || "").replace(/[^A-Za-z0-9_.-]/g, "").slice(0, 64) || "unknown";

// Agent Dock's files are private to the user: other accounts on the Mac must not read session
// folders, transcript paths, usage, or the saved statusLine command (which may hold a secret).
// Hooks run with Claude Code's umask (usually 022), so modes are set explicitly.
const DIR_MODE = 0o700;
const FILE_MODE = 0o600;
const SCRIPT_MODE = 0o700;

function ensureDir(dir) {
  fs.mkdirSync(dir, { recursive: true, mode: DIR_MODE });
}

// Write a file atomically: a temp file beside it, then rename. Readers (Claude Code reading
// settings.json included) never see half a file, even if the machine dies mid-write.
// A symlinked file (dotfiles) is followed, so the link survives and its target is updated.
// `mode` defaults to the file's current mode, else private.
function writeTextAtomic(file, text, mode) {
  let target = file;
  try { target = fs.realpathSync(file); } catch {}
  let m = mode;
  if (m === undefined) {
    try { m = fs.statSync(target).mode & 0o777; } catch { m = FILE_MODE; }
  }
  fs.mkdirSync(path.dirname(target), { recursive: true, mode: DIR_MODE });
  const tmp = `${target}.${process.pid}.tmp`;
  try {
    fs.writeFileSync(tmp, text, { mode: m });
    fs.chmodSync(tmp, m); // the create mode is masked by the umask; set it exactly
    fs.renameSync(tmp, target);
  } catch (e) {
    try { fs.rmSync(tmp, { force: true }); } catch {}
    throw e;
  }
}

function writeAtomic(file, obj) {
  writeTextAtomic(file, JSON.stringify(obj), FILE_MODE);
}

// Make an existing data folder private (installs made before files were). Scripts keep
// their execute bit; symlinks are left alone.
function lockDown(dir) {
  let entries = [];
  try { fs.chmodSync(dir, DIR_MODE); entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const e of entries) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) lockDown(p);
    else if (e.isFile()) { try { fs.chmodSync(p, e.name.endsWith(".js") ? SCRIPT_MODE : FILE_MODE); } catch {} }
  }
}

function readJSON(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, "utf8")); } catch { return fallback; }
}

// Read all of stdin, but never hang the session: resolve after `ms` regardless.
function readStdin(ms = 1000) {
  return new Promise((resolve) => {
    let raw = "", done = false;
    const finish = () => { if (!done) { done = true; resolve(raw); } };
    process.stdin.setEncoding("utf8");
    process.stdin.on("data", (d) => (raw += d));
    process.stdin.on("end", finish);
    process.stdin.on("error", finish);
    setTimeout(finish, ms).unref();
  });
}

// The hook is spawned by `claude`, usually through a shell (`sh -c "PATH=… node …"`).
// Walk past any shell parents so the pid we record is the long-lived claude process,
// which the app probes with kill(pid, 0) to tell when the session is gone.
const SHELLS = new Set(["sh", "bash", "zsh", "dash", "fish", "env"]);
function resolveSessionPid() {
  let pid = process.ppid;
  for (let i = 0; i < 3 && pid > 1; i++) {
    let out = "";
    try { out = cp.execFileSync("/bin/ps", ["-o", "ppid=,comm=", "-p", String(pid)], { encoding: "utf8" }).trim(); } catch { break; }
    const m = out.match(/^(\d+)\s+(.+)$/);
    if (!m) break;
    const name = path.basename(m[2]).replace(/^-/, "");
    if (!SHELLS.has(name)) break;
    pid = Number(m[1]);
  }
  return pid;
}

function appRunning() {
  try { cp.execFileSync("/usr/bin/pgrep", ["-x", EXEC_NAME], { stdio: "ignore" }); return true; } catch { return false; }
}

function launchApp() {
  if (process.env.AGENT_DOCK_NO_LAUNCH === "1") return; // tests
  try { cp.spawn("/usr/bin/open", ["-g", "-b", BUNDLE_ID], { stdio: "ignore", detached: true }).unref(); } catch {}
}

// Dragging the app to the Trash runs no code of ours, so SessionStart checks instead.
// True only when the recorded bundle is in the Trash or gone AND no other copy exists
// (a moved app is re-pointed, not uninstalled). No record (older install) → never guess.
const inTrash = (p) => p.startsWith(path.join(os.homedir(), ".Trash") + "/") || p.includes("/.Trashes/");
function appRemoved() {
  let recorded = "";
  try { recorded = fs.readFileSync(appPathFile, "utf8").trim(); } catch { return false; }
  if (!recorded) return false;
  if (!inTrash(recorded) && fs.existsSync(recorded)) return false;
  const other = findAppCopy();
  if (other) { try { writeTextAtomic(appPathFile, other, FILE_MODE); } catch {} return false; }
  return true;
}

// Another copy of the app outside the Trash and mounted volumes (an installer DMG), via Spotlight.
function findAppCopy() {
  if (process.env.AGENT_DOCK_NO_SPOTLIGHT === "1") return ""; // tests: the dev machine's own copies
  let out = "";
  try {
    out = cp.execFileSync("/usr/bin/mdfind", [`kMDItemCFBundleIdentifier == '${BUNDLE_ID}'`],
      { encoding: "utf8", timeout: 3000, stdio: ["ignore", "pipe", "ignore"] });
  } catch { return ""; }
  return out.split("\n").map((p) => p.trim())
    .find((p) => p.endsWith(".app") && !inTrash(p) && !p.startsWith("/Volumes/") && fs.existsSync(p)) || "";
}

module.exports = {
  BUNDLE_ID, EXEC_NAME, dataDir, stateDir, quitMarker, usagePath, statuslineSeenPath, configPath, appPathFile,
  DIR_MODE, FILE_MODE, SCRIPT_MODE, ensureDir, writeTextAtomic, lockDown,
  safeId, writeAtomic, readJSON, readStdin, resolveSessionPid, appRunning, launchApp, appRemoved,
};
