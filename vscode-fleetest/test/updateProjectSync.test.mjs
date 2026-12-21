// update.sh の「受け手側の反映(project sync)」の節だけを切り出し、偽の fleetest で両側を実際に走らせる。
// WORK_DIR に Package.swift が無い(MCP だけの導入)ときは撃たずに skipped と言い、ある時は撃つ。
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const UPDATE_SH = path.join(process.cwd(), "..", "Scripts/update.sh");

function syncSection() {
  const src = readFileSync(UPDATE_SH, "utf8");
  const start = src.indexOf("# ---- 3. 受け手側の反映(project sync)");
  const end = src.indexOf("# ---- What's new");
  assert.ok(start > 0 && end > start, "Scripts/update.sh の project sync の節(「# ---- 3. 受け手側の反映(project sync)」〜「# ---- What's new」)が見つからない。見出しを変えたらこのテストの切り出しも直す");
  return src.slice(start, end);
}

function run(withPackage) {
  const base = mkdtempSync(path.join(tmpdir(), "ft-update-sync-"));
  const tool = path.join(base, "fleetest");
  const work = path.join(base, "work");
  const marker = path.join(base, "sync-called");
  mkdirSync(path.join(tool, ".build/debug"), { recursive: true });
  mkdirSync(work);
  if (withPackage) writeFileSync(path.join(work, "Package.swift"), "// fixture\n");
  const ft = path.join(tool, ".build/debug/fleetest");
  writeFileSync(ft, `#!/bin/bash\necho "$@" > "${marker}"\necho synced\n`);
  chmodSync(ft, 0o755);
  const script = `TOOL_ROOT="${tool}"\nWORK_DIR="${work}"\ndyld_failure_line() { return 1; }\n${syncSection()}`;
  const r = spawnSync("bash", ["-c", script], { encoding: "utf8" });
  const called = existsSync(marker) ? readFileSync(marker, "utf8").trim() : null;
  rmSync(base, { recursive: true, force: true });
  return { r, called };
}

test("update.sh: WORK_DIR に Package.swift が無い(MCP だけの導入)なら project sync を撃たず skipped と言う", () => {
  const { r, called } = run(false);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(called, null, "Package.swift の無い作業フォルダで fleetest project sync を撃っている(毎回の更新で要らない警告になる)");
  assert.match(r.stdout, /project sync skipped: no Package\.swift/);
  assert.doesNotMatch(r.stdout, /project sync failed/);
});

test("update.sh: WORK_DIR に Package.swift があれば project sync を撃つ", () => {
  const { r, called } = run(true);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(called, "project sync", "Package.swift のある作業フォルダで fleetest project sync を撃っていない(受け手の Package.swift のシナリオのパスが直らない)");
  assert.match(r.stdout, /==> fleetest project sync/);
});
