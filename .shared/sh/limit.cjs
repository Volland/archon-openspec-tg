#!/usr/bin/env node
// node limit.cjs <seconds> <command> [args...]
//
// Runs a command with a time limit. The command gets its own process group, so on a
// timeout everything it started (a test runner's workers, a dev server) is stopped too:
// SIGTERM to the group, SIGKILL five seconds later. Exits with the command's own code,
// or 124 after a timeout, like coreutils timeout, which stock macOS does not ship.
// When this process is itself stopped (Archon ending a node), it stops the group first.
'use strict';
const { spawn } = require('child_process');

const [secs, cmd, ...args] = process.argv.slice(2);
const limit = Number(secs);
if (!cmd || !(limit > 0)) {
  console.error('usage: limit.cjs <seconds> <command> [args...]');
  process.exit(2);
}

const child = spawn(cmd, args, { stdio: 'inherit', detached: true });
let timedOut = false;

const stopGroup = (signal) => {
  try { process.kill(-child.pid, signal); } catch { /* already gone */ }
};
const stop = () => {
  stopGroup('SIGTERM');
  setTimeout(() => stopGroup('SIGKILL'), 5000).unref();
};

const timer = setTimeout(() => { timedOut = true; stop(); }, limit * 1000);

for (const sig of ['SIGTERM', 'SIGINT', 'SIGHUP']) {
  process.on(sig, () => { stop(); setTimeout(() => process.exit(143), 5500); });
}

child.on('error', (err) => {
  clearTimeout(timer);
  console.error(`${cmd}: ${err.message}`);
  process.exit(127);
});

child.on('exit', (code, signal) => {
  clearTimeout(timer);
  if (timedOut) {
    stopGroup('SIGKILL');  // anything the command left behind in its group
    console.error(`timed out after ${limit}s; stopped with everything it started`);
    process.exit(124);
  }
  process.exit(code ?? 128 + (require('os').constants.signals[signal] || 0));
});
