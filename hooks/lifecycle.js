#!/usr/bin/env node
// SessionStart / SessionEnd hooks. Usage: node lifecycle.js <start|end>

const fs = require("fs");
const path = require("path");
const c = require("./common");

const event = process.argv[2] || "";

c.readStdin().then((raw) => {
  let p = {};
  try { p = JSON.parse(raw || "{}"); } catch {}
  const sid = c.safeId(p.session_id);
  const statePath = path.join(c.stateDir, sid + ".json");
  fs.mkdirSync(c.stateDir, { recursive: true });

  if (event === "start" && c.appRemoved()) {
    // The app went to the Trash: take Agent Dock out of settings.json, as uninstall.js does.
    // State files go too; the scripts stay, since sessions already running still call them.
    try { require("./uninstall.js").uninstall(); } catch {}
    try { fs.rmSync(c.stateDir, { recursive: true, force: true }); } catch {}
    try { fs.rmSync(c.appPathFile, { force: true }); } catch {}
    process.exit(0);
  }

  if (event === "start") {
    // A new session is fresh consent: it voids an earlier explicit Quit.
    try { fs.rmSync(c.quitMarker, { force: true }); } catch {}
    // App not running → any leftover session files are stale (crash, reboot).
    if (!c.appRunning()) {
      try { for (const f of fs.readdirSync(c.stateDir)) fs.rmSync(path.join(c.stateDir, f), { force: true }); } catch {}
    }
    const cwd = p.cwd || "";
    try {
      // started:false keeps a merely-opened conversation out of the dropdown until it does something.
      c.writeAtomic(statePath, {
        state: "idle", label: "", tool: "",
        project: cwd ? path.basename(cwd) : "", cwd,
        sessionId: p.session_id || "", transcript: p.transcript_path || "",
        entrypoint: process.env.CLAUDE_CODE_ENTRYPOINT || "",
        term_program: process.env.TERM_PROGRAM || "",
        pid: c.resolveSessionPid(),
        started: false, startedAt: 0, ts: Math.floor(Date.now() / 1000),
      });
    } catch {}
    c.launchApp();
  } else if (event === "end") {
    try { fs.rmSync(statePath, { force: true }); } catch {}
  }
  process.exit(0);
});
