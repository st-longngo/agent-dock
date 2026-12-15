#!/usr/bin/env node
// Status hooks. Usage: node update.js <prompt|pre|post|notify|permreq|stop>
// Maps one Claude Code hook event to this session's file: ~/.claude/agent-dock/state.d/<session_id>.json

const fs = require("fs");
const path = require("path");
const c = require("./common");

const TOOL_LABELS = {
  Bash: "Running command", Edit: "Editing", Write: "Writing", MultiEdit: "Editing",
  NotebookEdit: "Editing", Read: "Reading", Grep: "Searching", Glob: "Searching",
  WebFetch: "Browsing web", WebSearch: "Searching web", Task: "Delegating", Agent: "Delegating",
  TodoWrite: "Planning",
};

const event = process.argv[2] || "";

c.readStdin().then((raw) => {
  let p = {};
  try { p = JSON.parse(raw || "{}"); } catch {}

  if (process.env.AGENT_DOCK_DEBUG === "1") {
    try {
      c.ensureDir(c.dataDir);
      fs.appendFileSync(path.join(c.dataDir, "hooks.log"),
        `${new Date().toISOString()} [${event}] tool=${p.tool_name || "-"} type=${p.notification_type || "-"} keys=${Object.keys(p).join(",")}\n`, { mode: c.FILE_MODE });
    } catch {}
  }

  const sid = c.safeId(p.session_id);
  const statePath = path.join(c.stateDir, sid + ".json");
  const prev = c.readJSON(statePath, {});
  const ts = Math.floor(Date.now() / 1000);
  let state, label, startedAt = prev.startedAt || 0;

  switch (event) {
    case "prompt":
      state = "thinking"; label = "Thinking…"; startedAt = ts; break;
    case "pre":
      state = "tool"; label = TOOL_LABELS[p.tool_name] || "Using tool";
      if (!startedAt) startedAt = ts;
      break;
    case "post":
      state = "thinking"; label = "Thinking…";
      if (!startedAt) startedAt = ts;
      break;
    case "notify": {
      // Only permission prompts matter; the idle "waiting for your input" notification is ignored.
      const m = String(p.message || "").toLowerCase();
      const isPerm = p.notification_type === "permission_prompt" ||
        m.includes("permission") || m.includes("approve") || m.includes("allow");
      if (!isPerm) return process.exit(0);
      state = "permission"; label = "Awaiting permission"; startedAt = 0;
      break;
    }
    case "permreq":
      state = "permission"; label = "Awaiting permission"; startedAt = 0; break;
    case "stop":
      state = "done"; label = "Done"; startedAt = 0; break;
    default:
      return process.exit(0);
  }

  const cwd = p.cwd || prev.cwd || "";
  const out = {
    state, label,
    tool: p.tool_name || "",
    project: cwd ? path.basename(cwd) : prev.project || "",
    cwd,
    sessionId: p.session_id || prev.sessionId || "",
    transcript: p.transcript_path || prev.transcript || "",
    entrypoint: process.env.CLAUDE_CODE_ENTRYPOINT || prev.entrypoint || "",
    term_program: process.env.TERM_PROGRAM || prev.term_program || "",
    pid: prev.pid > 0 ? prev.pid : c.resolveSessionPid(),
    started: true, // any real activity makes the session visible in the dropdown
    startedAt,
    ts,
  };
  try { c.writeAtomic(statePath, out); } catch {}

  // Self-heal: live session but no app (crashed, or installed mid-session) → relaunch it,
  // unless the user explicitly quit from the menu.
  if (!fs.existsSync(c.quitMarker) && !c.appRunning()) c.launchApp();
  process.exit(0);
});
