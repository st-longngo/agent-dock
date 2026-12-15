// Run: node --test tests/
// Every test runs the real scripts against a throwaway HOME, so ~/.claude is never touched.

const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const cp = require("child_process");

const HOOKS = path.join(__dirname, "..", "hooks");

function tmpHome() {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "agentdock-test-"));
  fs.mkdirSync(path.join(home, ".claude"), { recursive: true });
  return home;
}
const settingsPath = (home) => path.join(home, ".claude", "settings.json");
const dataDir = (home) => path.join(home, ".claude", "agent-dock");
const readSettings = (home) => JSON.parse(fs.readFileSync(settingsPath(home), "utf8"));
const writeSettings = (home, s) => fs.writeFileSync(settingsPath(home), JSON.stringify(s, null, 2));

function run(home, script, args = [], input = "") {
  const r = cp.spawnSync(process.execPath, [path.join(HOOKS, script), ...args], {
    input, encoding: "utf8",
    env: { ...process.env, HOME: home, AGENT_DOCK_NO_LAUNCH: "1", AGENT_DOCK_NO_SPOTLIGHT: "1" },
  });
  assert.strictEqual(r.status, 0, `${script} failed: ${r.stderr}`);
  return r;
}
// Scripts as installed (statusline.js must run from the data dir with common.js beside it).
function runInstalled(home, script, args = [], input = "") {
  const r = cp.spawnSync(process.execPath, [path.join(dataDir(home), script), ...args], {
    input, encoding: "utf8",
    env: { ...process.env, HOME: home, AGENT_DOCK_NO_LAUNCH: "1", AGENT_DOCK_NO_SPOTLIGHT: "1" },
  });
  assert.strictEqual(r.status, 0, `${script} failed: ${r.stderr}`);
  return r;
}
const ourCount = (s) => Object.values(s.hooks || {}).flat()
  .flatMap((e) => e.hooks).filter((h) => h.command.includes(".claude/agent-dock")).length;

test("install keeps foreign hooks, is idempotent, and uninstall removes only ours", () => {
  const home = tmpHome();
  const foreign = { hooks: [{ type: "command", command: "echo other" }] };
  writeSettings(home, { model: "opus", hooks: { Stop: [foreign] } });

  run(home, "install.js");
  run(home, "install.js");
  const s = readSettings(home);
  assert.strictEqual(s.model, "opus");
  assert.strictEqual(ourCount(s), 8, "8 hooks, not duplicated by a second install");
  assert.deepStrictEqual(s.hooks.Stop[0], foreign);
  assert.ok(fs.existsSync(settingsPath(home) + ".bak-agentdock"));
  for (const f of ["common.js", "update.js", "lifecycle.js", "statusline.js", "uninstall.js"]) {
    assert.ok(fs.existsSync(path.join(dataDir(home), f)), f);
  }

  run(home, "uninstall.js");
  const u = readSettings(home);
  assert.strictEqual(ourCount(u), 0);
  assert.deepStrictEqual(u.hooks, { Stop: [foreign] });
  assert.strictEqual(u.statusLine, undefined, "no original statusLine → key removed");
});

test("statusLine: original is saved, wrapped, survives reinstall, and is restored", () => {
  const home = tmpHome();
  const original = { type: "command", command: "echo ORIG-$(cat | wc -c | tr -d ' ')", padding: 1 };
  writeSettings(home, { statusLine: original });

  run(home, "install.js");
  run(home, "install.js"); // must not overwrite the saved original with our own wrapper
  const s = readSettings(home);
  assert.ok(s.statusLine.command.includes("statusline.js"));
  assert.strictEqual(s.statusLine.padding, 1);
  const cfg = JSON.parse(fs.readFileSync(path.join(dataDir(home), "config.json"), "utf8"));
  assert.deepStrictEqual(cfg.originalStatusLine, original);

  run(home, "uninstall.js");
  assert.deepStrictEqual(readSettings(home).statusLine, original);
});

test("statusline.js saves rate_limits and passes stdin/stdout through the original", () => {
  const home = tmpHome();
  writeSettings(home, { statusLine: { type: "command", command: "echo ORIG-$(cat | wc -c | tr -d ' ')" } });
  run(home, "install.js");

  const payload = JSON.stringify({
    session_id: "abc", rate_limits: {
      five_hour: { used_percentage: 23.5, resets_at: 1738425600 },
      seven_day: { used_percentage: 41.2, resets_at: 1738857600 },
    },
  });
  const r = runInstalled(home, "statusline.js", [], payload);
  assert.strictEqual(r.stdout.trim(), `ORIG-${Buffer.byteLength(payload)}`);
  const usage = JSON.parse(fs.readFileSync(path.join(dataDir(home), "usage.json"), "utf8"));
  assert.deepStrictEqual(usage.five_hour, { used_percentage: 23.5, resets_at: 1738425600 });
  assert.deepStrictEqual(usage.seven_day, { used_percentage: 41.2, resets_at: 1738857600 });

  const seen = () => JSON.parse(fs.readFileSync(path.join(dataDir(home), "statusline-seen.json"), "utf8"));
  assert.strictEqual(seen().hasRateLimits, true);

  // No rate_limits (API-key user): usage.json untouched, output still passed through.
  fs.rmSync(path.join(dataDir(home), "usage.json"));
  runInstalled(home, "statusline.js", [], JSON.stringify({ session_id: "abc" }));
  assert.ok(!fs.existsSync(path.join(dataDir(home), "usage.json")));
  assert.strictEqual(seen().hasRateLimits, false, "the run is still recorded");
});

test("statusline.js exits 0 when the original command fails or none exists", () => {
  const home = tmpHome();
  writeSettings(home, { statusLine: { type: "command", command: "exit 3" } });
  run(home, "install.js");
  runInstalled(home, "statusline.js", [], "{}");

  const home2 = tmpHome();
  run(home2, "install.js");
  assert.strictEqual(runInstalled(home2, "statusline.js", [], "{}").stdout, "");
});

test("update.js / lifecycle.js drive the per-session state file", () => {
  const home = tmpHome();
  const ev = (script, arg, extra = {}) => run(home, script, [arg],
    JSON.stringify({ session_id: "s1", cwd: "/tmp/myrepo", transcript_path: "/tmp/t.jsonl", ...extra }));
  const state = () => JSON.parse(fs.readFileSync(path.join(dataDir(home), "state.d", "s1.json"), "utf8"));

  ev("lifecycle.js", "start");
  assert.strictEqual(state().state, "idle");
  assert.strictEqual(state().started, false);
  assert.strictEqual(state().project, "myrepo");
  assert.ok(state().pid > 0);

  ev("update.js", "prompt");
  assert.strictEqual(state().state, "thinking");
  assert.ok(state().startedAt > 0);
  assert.strictEqual(state().started, true);

  ev("update.js", "pre", { tool_name: "Bash" });
  assert.strictEqual(state().label, "Running command");

  ev("update.js", "notify", { message: "Claude is waiting for your input", notification_type: "idle_prompt" });
  assert.strictEqual(state().state, "tool", "idle notification is ignored");

  ev("update.js", "permreq", { tool_name: "Bash" });
  assert.strictEqual(state().state, "permission");

  ev("update.js", "stop");
  assert.strictEqual(state().state, "done");
  assert.strictEqual(state().startedAt, 0);

  ev("lifecycle.js", "end");
  assert.ok(!fs.existsSync(path.join(dataDir(home), "state.d", "s1.json")));
});

// SessionStart as Claude Code runs it after install: the copy in the data dir.
function startSession(home) {
  runInstalled(home, "lifecycle.js", ["start"], JSON.stringify({ session_id: "s1", cwd: "/tmp/myrepo" }));
}
function installWithApp(home, appPath) {
  const original = { type: "command", command: "echo ORIG" };
  writeSettings(home, { statusLine: original, hooks: { Stop: [{ hooks: [{ type: "command", command: "echo other" }] }] } });
  run(home, "install.js");
  fs.writeFileSync(path.join(dataDir(home), "app-path"), appPath);
  return original;
}

test("SessionStart takes Agent Dock out of settings.json once the app is in the Trash", () => {
  const home = tmpHome();
  const trashed = path.join(home, ".Trash", "Agent Dock.app");
  fs.mkdirSync(trashed, { recursive: true });
  const original = installWithApp(home, trashed);

  startSession(home);
  const s = readSettings(home);
  assert.strictEqual(ourCount(s), 0);
  assert.deepStrictEqual(s.statusLine, original, "original statusLine restored");
  assert.strictEqual(s.hooks.Stop[0].hooks[0].command, "echo other", "foreign hooks kept");
  assert.ok(!fs.existsSync(path.join(dataDir(home), "state.d", "s1.json")), "no session recorded");
  assert.ok(!fs.existsSync(path.join(dataDir(home), "app-path")));
});

test("SessionStart also cleans up when the Trash was already emptied", () => {
  const home = tmpHome();
  installWithApp(home, path.join(home, "Applications", "Agent Dock.app")); // never created
  startSession(home);
  assert.strictEqual(ourCount(readSettings(home)), 0);
});

test("SessionStart keeps the hooks while the app is in place, or its location is unknown", () => {
  const home = tmpHome();
  const app = path.join(home, "Applications", "Agent Dock.app");
  fs.mkdirSync(app, { recursive: true });
  installWithApp(home, app);
  startSession(home);
  assert.strictEqual(ourCount(readSettings(home)), 8);
  assert.ok(fs.existsSync(path.join(dataDir(home), "state.d", "s1.json")));

  const home2 = tmpHome(); // installed by an older version: no app-path recorded
  run(home2, "install.js");
  startSession(home2);
  assert.strictEqual(ourCount(readSettings(home2)), 8);
});

// --- Privacy and safe writes -------------------------------------------------------------

const modeOf = (p) => fs.statSync(p).mode & 0o777;
const leftoverTmp = (dir) => fs.readdirSync(dir).filter((f) => f.endsWith(".tmp"));

test("data folder, scripts, state and usage files are private to the user", () => {
  const home = tmpHome();
  writeSettings(home, { statusLine: { type: "command", command: "echo orig" } });
  run(home, "install.js");
  const dir = dataDir(home);
  assert.strictEqual(modeOf(dir), 0o700);
  assert.strictEqual(modeOf(path.join(dir, "update.js")), 0o700);
  assert.strictEqual(modeOf(path.join(dir, "config.json")), 0o600, "holds the original statusLine command");
  assert.strictEqual(modeOf(settingsPath(home) + ".bak-agentdock"), 0o600);

  run(home, "lifecycle.js", ["start"], JSON.stringify({ session_id: "p1", cwd: "/tmp/x" }));
  assert.strictEqual(modeOf(path.join(dir, "state.d")), 0o700);
  assert.strictEqual(modeOf(path.join(dir, "state.d", "p1.json")), 0o600);

  runInstalled(home, "statusline.js", [], JSON.stringify({
    rate_limits: { five_hour: { used_percentage: 5, resets_at: 1 } },
  }));
  assert.strictEqual(modeOf(path.join(dir, "usage.json")), 0o600);
  assert.deepStrictEqual(leftoverTmp(dir), []);
});

test("reinstall tightens files left readable by an earlier version", () => {
  const home = tmpHome();
  run(home, "install.js");
  const dir = dataDir(home);
  fs.mkdirSync(path.join(dir, "state.d"), { recursive: true });
  const old = path.join(dir, "state.d", "old.json");
  fs.writeFileSync(old, "{}");
  fs.chmodSync(old, 0o644);
  fs.chmodSync(path.join(dir, "state.d"), 0o755);
  fs.chmodSync(dir, 0o755);

  run(home, "install.js");
  assert.strictEqual(modeOf(dir), 0o700);
  assert.strictEqual(modeOf(path.join(dir, "state.d")), 0o700);
  assert.strictEqual(modeOf(old), 0o600);
});

test("settings.json keeps its mode, stays a symlink, and is never left half-written", () => {
  const home = tmpHome();
  fs.writeFileSync(settingsPath(home), JSON.stringify({ model: "opus" }));
  fs.chmodSync(settingsPath(home), 0o640);
  run(home, "install.js");
  assert.strictEqual(modeOf(settingsPath(home)), 0o640);
  assert.deepStrictEqual(leftoverTmp(path.join(home, ".claude")), []);

  // Dotfiles setups symlink settings.json: the link must survive and its target get the hooks.
  const home2 = tmpHome();
  const real = path.join(home2, "dotfiles-settings.json");
  fs.writeFileSync(real, JSON.stringify({ model: "opus" }));
  fs.symlinkSync(real, settingsPath(home2));
  run(home2, "install.js");
  assert.ok(fs.lstatSync(settingsPath(home2)).isSymbolicLink(), "symlink kept");
  assert.strictEqual(ourCount(JSON.parse(fs.readFileSync(real, "utf8"))), 8);
  run(home2, "uninstall.js");
  assert.ok(fs.lstatSync(settingsPath(home2)).isSymbolicLink(), "symlink kept on uninstall");
  assert.strictEqual(ourCount(JSON.parse(fs.readFileSync(real, "utf8"))), 0);
});
