#!/usr/bin/env node
// Installs agent-dock into ~/.claude/settings.json:
//  - merges its hooks (never touching anyone else's), re-runnable without duplicating;
//  - wraps the statusLine so the app can read 5h/7d usage limits, remembering the
//    user's original statusLine in ~/.claude/agent-dock/config.json so it keeps working;
//  - backs settings.json up once, to settings.json.bak-agentdock.

const fs = require("fs");
const os = require("os");
const path = require("path");
const c = require("./common");

const home = os.homedir();
const dataDir = path.join(home, ".claude", "agent-dock");
const settingsPath = path.join(home, ".claude", "settings.json");
const configPath = path.join(dataDir, "config.json");
// uninstall.js is copied too: lifecycle.js runs it once the app has been moved to the Trash.
const SCRIPTS = ["common.js", "update.js", "lifecycle.js", "statusline.js", "uninstall.js"];
const appPathFile = path.join(dataDir, "app-path");

const shellQuote = (v) => `'${v.replace(/'/g, `'\\''`)}'`;
const MARKER = dataDir; // every command we add points inside this dir
const isOurs = (command) =>
  typeof command === "string" && (command.includes(MARKER) || command.includes(shellQuote(MARKER).slice(0, -1)));
// Resolve node at run time via stable locations, so a Homebrew/nvm upgrade never breaks the hooks.
const nodeCmd = (script, arg) =>
  `PATH="/opt/homebrew/bin:/usr/local/bin\${PATH:+:$PATH}" node ${shellQuote(path.join(dataDir, script))}${arg ? " " + arg : ""}`;

function readJSON(file, fallback) {
  if (!fs.existsSync(file)) return fallback;
  return JSON.parse(fs.readFileSync(file, "utf8")); // throw on corrupt settings: never clobber them
}

function install() {
  c.ensureDir(dataDir);
  for (const f of SCRIPTS) {
    fs.copyFileSync(path.join(__dirname, f), path.join(dataDir, f));
    fs.chmodSync(path.join(dataDir, f), c.SCRIPT_MODE);
  }
  // Run from inside the bundle (…/Agent Dock.app/Contents/Resources/hooks): record where the app
  // lives, so SessionStart can tell when it goes to the Trash. The app rewrites this on each launch.
  const bundle = __dirname.match(/^(.+\.app)\/Contents\/Resources\/hooks$/);
  if (bundle) c.writeTextAtomic(appPathFile, bundle[1], c.FILE_MODE);

  let settings;
  try {
    settings = readJSON(settingsPath, {});
  } catch (e) {
    console.error(`agent-dock: ${settingsPath} is not valid JSON; not touching it.`, e.message);
    process.exit(1);
  }
  if (fs.existsSync(settingsPath)) {
    const bak = settingsPath + ".bak-agentdock";
    if (!fs.existsSync(bak)) { fs.copyFileSync(settingsPath, bak); fs.chmodSync(bak, c.FILE_MODE); }
  }
  settings.hooks = settings.hooks || {};

  const stripOurs = (arr) =>
    (arr || [])
      .map((e) => ({ ...e, hooks: (e.hooks || []).filter((h) => !isOurs(h.command)) }))
      .filter((e) => (e.hooks || []).length > 0);
  const add = (evt, command, matched) => {
    settings.hooks[evt] = stripOurs(settings.hooks[evt]);
    settings.hooks[evt].push(matched ? { matcher: "*", hooks: [{ type: "command", command }] }
                                     : { hooks: [{ type: "command", command }] });
  };

  add("UserPromptSubmit", nodeCmd("update.js", "prompt"));
  add("PreToolUse", nodeCmd("update.js", "pre"), true);
  add("PostToolUse", nodeCmd("update.js", "post"), true);
  add("Notification", nodeCmd("update.js", "notify"));
  add("PermissionRequest", nodeCmd("update.js", "permreq"), true);
  add("Stop", nodeCmd("update.js", "stop"));
  add("SessionStart", nodeCmd("lifecycle.js", "start"));
  add("SessionEnd", nodeCmd("lifecycle.js", "end"));

  // statusLine wrap. If it's already ours, keep the saved original; otherwise save whatever
  // the user has now (possibly nothing) before taking over.
  const current = settings.statusLine;
  if (!(current && isOurs(current.command))) {
    const config = (() => { try { return readJSON(configPath, {}); } catch { return {}; } })();
    config.originalStatusLine = current || null;
    c.writeTextAtomic(configPath, JSON.stringify(config, null, 2) + "\n", c.FILE_MODE);
  }
  // Keep the user's padding / refreshInterval; only the command becomes ours.
  settings.statusLine = { ...(current || {}), type: "command", command: nodeCmd("statusline.js") };

  c.writeTextAtomic(settingsPath, JSON.stringify(settings, null, 2) + "\n"); // keeps its mode and symlink
  c.lockDown(dataDir); // earlier versions left these files readable by other accounts
  console.log("agent-dock: installed hooks and statusLine into", settingsPath);
}

install();
