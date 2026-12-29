// Scripts/mutation-check.sh の砦。リポジトリの外を指す変異を断る判定と、打ち切り・中断の止め方を、本物の節を切り出して実行する。

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const SOURCE = readFileSync(path.join(process.cwd(), "..", "Scripts/mutation-check.sh"), "utf8");

function python(script) {
  const res = spawnSync("python3", ["-c", script], { encoding: "utf8", timeout: 60_000 });
  assert.equal(res.status, 0, res.stderr);
  return res.stdout.trim();
}

test("リポジトリの外を指す file を全部挙げる", () => {
  const def = SOURCE.match(/^def bad_mutation_files\(mutations, repo\):\n(?:(?: .*)?\n)+/m);
  assert.ok(def, "bad_mutation_files が無い");
  const repo = mkdtempSync(path.join(tmpdir(), "ft-mut-files-"));
  try {
    symlinkSync("/etc", path.join(repo, "link"));
    const files = ["Sources/a.swift", "./Sources/b.swift", "/etc/hosts", "../x", "Sources/../../y", "..", "link/hosts"];
    const out = python(`import os, json\n${def[0]}\nprint(json.dumps(bad_mutation_files([{"file": f} for f in ${JSON.stringify(files)}], ${JSON.stringify(repo)})))`);
    assert.deepEqual(JSON.parse(out), ["/etc/hosts", "../x", "Sources/../../y", "..", "link/hosts"]);
  } finally {
    rmSync(repo, { recursive: true, force: true });
  }
});

test("作業を始める前に断る", () => {
  const guard = SOURCE.indexOf("outside = bad_mutation_files(mutations, repo)");
  assert.ok(guard > 0 && guard < SOURCE.indexOf('["git", "worktree", "add"'));
});

test("上限を超えた実行は子孫ごと止めて TimedOut。中断の後は撃たない", () => {
  const block = SOURCE.match(/^# ---- 打ち切りと中断 ----\n[\s\S]*?^# ---- \/打ち切りと中断 ----\n/m);
  assert.ok(block, "打ち切りと中断の節が無い");
  const out = python(`
import os, signal, subprocess, sys, threading, time
${block[0]}
read, write = os.pipe()
started = time.monotonic()
try:
    run_limited(["sh", "-c", "sleep 30 & echo $!; wait"], stop_local, 1.0, stdout=write)
    print("finished")
except TimedOut:
    print("timedout")
child = int(os.read(read, 100).split()[0])
time.sleep(0.5)
state = subprocess.run(["ps", "-o", "stat=", "-p", str(child)], capture_output=True, text=True).stdout.strip()
print("dead" if state == "" or state.startswith("Z") else "alive " + state)
stopping.set()
try:
    run_limited(["true"], stop_local, None)
    print("ran")
except Stopped:
    print("refused")
print("quick" if time.monotonic() - started < 20 else "slow")
`);
  assert.deepEqual(out.split("\n"), ["timedout", "dead", "refused", "quick"]);
});
