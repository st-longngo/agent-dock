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

function writeAtomic(file, obj) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(obj));
  fs.renameSync(tmp, file);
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
  if (other) { try { fs.writeFileSync(appPathFile, other); } catch {} return false; }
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
  safeId, writeAtomic, readJSON, readStdin, resolveSessionPid, appRunning, launchApp, appRemoved,
};
