#!/usr/bin/env node
// statusLine wrapper. Claude Code pipes its status JSON here; we save `rate_limits`
// (5-hour / 7-day usage) for the menu bar app, then run the user's original statusLine
// command with the same stdin and print its output, so their status line is unchanged.

const cp = require("child_process");
const c = require("./common");

c.readStdin(2000).then((raw) => {
  let p = null;
  try { p = JSON.parse(raw || "null"); } catch {}

  // Save first: Claude Code cancels an in-flight statusline run when a newer update arrives.
  const rl = p && p.rate_limits;
  try {
    c.writeAtomic(c.statuslineSeenPath, {
      ts: Math.floor(Date.now() / 1000),
      hasRateLimits: !!(rl && typeof rl === "object"),
    });
  } catch {}
  if (rl && typeof rl === "object") {
    const pick = (w) => (w && typeof w.used_percentage === "number"
      ? { used_percentage: w.used_percentage, resets_at: Number(w.resets_at) || 0 } : undefined);
    const usage = { ts: Math.floor(Date.now() / 1000) };
    const five = pick(rl.five_hour), seven = pick(rl.seven_day);
    if (five) usage.five_hour = five;
    if (seven) usage.seven_day = seven;
    try { c.writeAtomic(c.usagePath, usage); } catch {}
  }

  const original = (c.readJSON(c.configPath, {}) || {}).originalStatusLine;
  const command = original && original.type === "command" && original.command;
  if (!command) return process.exit(0);

  const r = cp.spawnSync("/bin/sh", ["-c", command], {
    input: raw, encoding: "utf8", env: process.env, timeout: 10000, maxBuffer: 1 << 20,
  });
  if (r.stdout) process.stdout.write(r.stdout);
  process.exit(0);
});
