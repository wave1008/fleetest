// Scripts/mutation-check.sh がリモートの作業場を掃除するスクリプト(`remote_purge_script`)の契約。
// 作業場を作れない・入れないときに、ホームの .fleetest / results / node_modules を消さないこと。
// ssh の先と同じ zsh で、HOME を一時フォルダにして実際に動かす。

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const SCRIPT = path.join(process.cwd(), "..", "Scripts/mutation-check.sh");
const WORKSPACE = "fleetest-runner/mutwt/wt0";
const NAMED = ["results", "reports", "node_modules", ".fleetest"];

function purgeScript() {
  const def = readFileSync(SCRIPT, "utf8").match(/^def remote_purge_script\(path\):\n(?:(?: .*)?\n)+/m);
  assert.ok(def, "mutation-check.sh に remote_purge_script が無い");
  const res = spawnSync("python3", ["-c", `${def[0]}\nprint(remote_purge_script("${WORKSPACE}"))`], { encoding: "utf8" });
  assert.equal(res.status, 0, res.stderr);
  return res.stdout.trim();
}

function withHome(body) {
  const home = mkdtempSync(path.join(tmpdir(), "ft-mut-purge-"));
  const put = (rel) => {
    mkdirSync(path.dirname(path.join(home, rel)), { recursive: true });
    writeFileSync(path.join(home, rel), "x");
  };
  const run = (stdin) => spawnSync("zsh", ["-f", "-c", purgeScript()], {
    cwd: home, env: { PATH: "/usr/bin:/bin", HOME: home }, input: stdin, encoding: "utf8",
  });
  try {
    for (const name of NAMED) { put(`${name}/keep`); put(`other/${name}/keep`); }
    put("dist/keep");
    body({ home, put, run, has: (rel) => existsSync(path.join(home, rel)) });
    for (const name of NAMED) {
      assert.ok(existsSync(path.join(home, name, "keep")), `ホームの ${name} が消えた`);
      assert.ok(existsSync(path.join(home, "other", name, "keep")), `ホームの other/${name} が消えた`);
    }
    assert.ok(existsSync(path.join(home, "dist/keep")), "ホームの dist が消えた");
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
}

test("作業場を作れなければ、何も消さずに失敗で終わる", () => {
  withHome(({ put, run }) => {
    put("fleetest-runner"); // 同名のファイル = mkdir -p が失敗する
    assert.notEqual(run("dist\n").status, 0);
  });
  withHome(({ home, run }) => {
    symlinkSync("/nonexistent-volume/runner", path.join(home, "fleetest-runner"));
    assert.notEqual(run("dist\n").status, 0);
  });
});

test("作業場の中だけを消し、.build は残す", () => {
  withHome(({ put, run, has }) => {
    for (const rel of ["dist/a b", ".build/results/keep", "Sources/keep", ...NAMED.map((n) => `sub/${n}/x`)]) put(`${WORKSPACE}/${rel}`);
    const res = run("dist\n\n");
    assert.equal(res.status, 0, res.stderr);
    assert.ok(!has(`${WORKSPACE}/dist`), "一覧で渡した物が残った");
    for (const name of NAMED) assert.ok(!has(`${WORKSPACE}/sub/${name}`), `${name} が残った`);
    assert.ok(has(`${WORKSPACE}/.build/results/keep`), ".build の中を消した");
    assert.ok(has(`${WORKSPACE}/Sources/keep`));
  });
});

test("置き場が symlink でも、その先の作業場を掃除する", () => {
  withHome(({ home, put, run, has }) => {
    put(`volume/${WORKSPACE.split("/").slice(1).join("/")}/results/x`);
    symlinkSync(path.join(home, "volume"), path.join(home, "fleetest-runner"));
    assert.equal(run("").status, 0);
    assert.ok(!has(`${WORKSPACE}/results`));
  });
});

test("掃除は remote_purge_script を通す", () => {
  const source = readFileSync(SCRIPT, "utf8");
  assert.match(source, /ssh_cmd\(host, remote_purge_script\(path\)\)/);
  assert.equal(source.match(/-exec rm -rf/g).length, 1, "リモートで消すスクリプトは1つだけ");
});
