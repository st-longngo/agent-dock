#!/usr/bin/env node
// Removes only agent-dock's hooks from ~/.claude/settings.json and restores the
// user's original statusLine (or removes the key if there was none). Quits the app.
// Also required by lifecycle.js, which runs uninstall() once the app was moved to the Trash.

const fs = require("fs");
const os = require("os");
const path = require("path");
const cp = require("child_process");
const { writeTextAtomic } = require("./common");

const home = os.homedir();
const dataDir = path.join(home, ".claude", "agent-dock");
const settingsPath = path.join(home, ".claude", "settings.json");
const configPath = path.join(dataDir, "config.json");
const shellQuote = (v) => `'${v.replace(/'/g, `'\\''`)}'`;
const isOurs = (command) =>
  typeof command === "string" && (command.includes(dataDir) || command.includes(shellQuote(dataDir).slice(0, -1)));

// Returns false when there was no settings.json to clean.
function uninstall() {
  if (process.env.AGENT_DOCK_NO_LAUNCH !== "1") {  // tests: never touch a real running app
    try { cp.execFileSync("/usr/bin/pkill", ["-x", "AgentDock"], { stdio: "ignore" }); } catch {}
  }
  if (!fs.existsSync(settingsPath)) return false;

  const settings = JSON.parse(fs.readFileSync(settingsPath, "utf8"));
  for (const evt of Object.keys(settings.hooks || {})) {
    settings.hooks[evt] = (settings.hooks[evt] || [])
      .map((e) => ({ ...e, hooks: (e.hooks || []).filter((h) => !isOurs(h.command)) }))
      .filter((e) => (e.hooks || []).length > 0);
    if (settings.hooks[evt].length === 0) delete settings.hooks[evt];
  }
  if (settings.hooks && Object.keys(settings.hooks).length === 0) delete settings.hooks;

  if (settings.statusLine && isOurs(settings.statusLine.command)) {
    let original = null;
    try { original = JSON.parse(fs.readFileSync(configPath, "utf8")).originalStatusLine || null; } catch {}
    if (original) settings.statusLine = original;
    else delete settings.statusLine;
  }

  writeTextAtomic(settingsPath, JSON.stringify(settings, null, 2) + "\n"); // keeps its mode and symlink
  return true;
}

module.exports = { uninstall };

if (require.main === module) {
  if (uninstall()) console.log("agent-dock: removed hooks and restored statusLine in", settingsPath);
  else console.log("agent-dock: no settings.json; nothing to do.");
}
