// Scripts/mcp-bench.sh を並列に起こしても、出力先と作成フローの作業場所を取り合わないこと。

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const SOURCE = readFileSync(path.join(process.cwd(), "..", "Scripts/mcp-bench.sh"), "utf8");

test("作業場所のロックは、生きている相手がいれば断り、残骸なら取り直す", () => {
  const def = SOURCE.match(/^acquire_lock\(\) \{\n[\s\S]*?^\}\n/m);
  assert.ok(def, "acquire_lock が無い");
  const dir = mkdtempSync(path.join(tmpdir(), "ft-bench-lock-"));
  const lock = path.join(dir, "in-use");
  const take = () => spawnSync("bash", ["-c", `set -euo pipefail\ndie() { echo "$*" >&2; exit 1; }\n${def[0]}acquire_lock "$1"`, "-", lock], { encoding: "utf8" });
  const owner = (pid) => {
    rmSync(lock, { recursive: true, force: true });
    mkdirSync(lock);
    if (pid !== null) writeFileSync(path.join(lock, "pid"), `${pid}\n`);
  };
  try {
    assert.equal(take().status, 0);
    assert.ok(existsSync(path.join(lock, "pid")));
    owner(process.pid);
    assert.notEqual(take().status, 0);
    owner(null);
    assert.notEqual(take().status, 0);
    owner(spawnSync("true").pid);
    assert.equal(take().status, 0);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("作成フローの run はロックを取ってから作業場所へ触る", () => {
  const taken = SOURCE.indexOf('acquire_lock "$PKG_LOCK"');
  assert.ok(taken > 0 && taken < SOURCE.indexOf("\n  prune_orphan_pkgs"));
  assert.ok(taken < SOURCE.indexOf('fleetest" init --fleetest-path'));
});

test("出力先と、スキルを写す作業場所は run ごとに分かれる", () => {
  assert.match(SOURCE, /OUT="\$ROOT\/\.fleetest\/bench\/\$STAMP-\$\$"/);
  assert.match(SOURCE, /\$\{DEVICE:\+-/);
});
