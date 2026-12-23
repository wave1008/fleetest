// 作業フォルダがリンクで、リンクの隣と実体の隣に別々のクローンがあるとき、4つのスクリプトが**実体の隣**を選ぶ。
// SwiftPM・`[ -d link/../x ]`・`fleetest init` は実体の親を見るのに、シェルの素の `cd link/../x` はリンクの親を見る。
// 混ぜると違うクローンを選び、install.sh / update.sh はそこで reset --hard + clean -fd を撃つ(実際に再現した)。
// 対の実装: src/binaryPathResolve.ts の resolveFromWorkspace(binaryPathResolve.test.mjs)。

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const SCRIPTS = path.join(process.cwd(), "..", "Scripts");

// 開発者の設定(署名の強制・FLEETEST_REF・git フックが渡す GIT_DIR)に結果を左右させない
const ENV = { ...process.env, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_NOSYSTEM: "1" };
for (const key of ["FLEETEST_REF", "FLEETEST_REPO_URL", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"]) delete ENV[key];

function git(cwd, ...args) {
  const r = spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", ...args], { cwd, env: ENV, encoding: "utf8" });
  assert.equal(r.status, 0, `git ${args.join(" ")}: ${r.stderr}`);
  return r.stdout.trim();
}

/** real/ と link/ に別々のクローン(上流に新しいリリース 1.0.0・手元は未コミットのファイルを持つ)。link/work → real/work */
function fixture(t) {
  const base = realpathSync(mkdtempSync(path.join(tmpdir(), "ft-toolroot-link-")));
  t.after(() => rmSync(base, { recursive: true, force: true }));
  for (const side of ["real", "link"]) {
    const clone = path.join(base, side, "fleetest");
    mkdirSync(path.join(clone, "Sources/FTScenarioRunner"), { recursive: true });
    mkdirSync(path.join(clone, "Scripts"));
    writeFileSync(path.join(clone, "Package.swift"), "// stub clone\n");
    writeFileSync(path.join(clone, "Sources/FTScenarioRunner/main.swift"), "\n");
    // update.sh の委譲先。どちらのクローンのものが呼ばれたかだけを残して止まる
    writeFileSync(path.join(clone, "Scripts/install.sh"), `echo "delegated=${side}"\nexit 1\n`);
    git(clone, "init", "-q", "-b", "main");
    git(clone, "add", "-A");
    git(clone, "commit", "-q", "-m", "base");
    git(clone, "tag", "-a", "1.0.0", "-m", "1.0.0");
    const upstream = path.join(base, `${side}.git`);
    git(base, "clone", "-q", "--bare", clone, upstream);
    git(clone, "tag", "-d", "1.0.0");
    git(clone, "remote", "add", "origin", upstream);
    writeFileSync(path.join(clone, "mine.txt"), "uncommitted\n");
  }
  const work = path.join(base, "real/work");
  mkdirSync(work);
  writeFileSync(path.join(work, "Package.swift"), '// === fleetest projects begin\n.package(path: "../fleetest"),\n');
  const linked = path.join(base, "link/work");
  symlinkSync(work, linked);
  for (const side of ["real", "link"]) {
    mkdirSync(path.join(base, side, "other"));
    copyFileSync(path.join(work, "Package.swift"), path.join(base, side, "other/Package.swift"));
  }
  return { base, linked, real: path.join(base, "real", "fleetest"), wrong: path.join(base, "link", "fleetest") };
}

/** 端末でリンクの作業フォルダへ `cd` してから実行した形($PWD がリンクのパスのまま) */
function runIn(dir, script, ...args) {
  return spawnSync("bash", ["-c", 'cd "$1" && shift && exec bash "$@"', "_", dir, script, ...args], { env: ENV, encoding: "utf8" });
}

for (const script of ["preflight.sh", "update-check.sh"]) {
  test(`${script}: リンクの作業フォルダでも実体の隣のクローンを返す`, (t) => {
    const f = fixture(t);
    const r = runIn(f.linked, path.join(SCRIPTS, script));
    assert.equal(r.stdout.match(/^tool_root=(.*)$/m)?.[1], f.real, r.stdout + r.stderr);
  });
}

test("install.sh: リンクの隣にある無関係のクローンに触らない(変更の破棄・リリースへの移動は実体の隣だけ)", (t) => {
  const f = fixture(t);
  // クローンの外に置いた控え = Package.swift の宣言から TOOL_ROOT を決める経路
  const loose = path.join(f.base, "install.sh");
  copyFileSync(path.join(SCRIPTS, "install.sh"), loose);
  const r = runIn(f.linked, loose, "--align-release-only");
  assert.match(r.stdout, /^release_tag=1\.0\.0$/m, r.stdout + r.stderr);
  assert.ok(existsSync(path.join(f.wrong, "mine.txt")), "無関係のクローンの未コミットのファイルを消した");
  assert.ok(!existsSync(path.join(f.real, "mine.txt")), "宣言されたクローンを更新していない");
});

test("install.sh: リンクの作業フォルダから `bash ../fleetest/Scripts/install.sh` で起こしても、起こした側のクローンを使う", (t) => {
  // SKILL.md の標準の起こし方。ファイルを開くのは実体の親(OS)、置き場所の逆算はシェルの cd なので、ここも割れうる
  const f = fixture(t);
  copyFileSync(path.join(SCRIPTS, "install.sh"), path.join(f.real, "Scripts/install.sh"));
  const r = runIn(f.linked, "../fleetest/Scripts/install.sh", "--align-release-only");
  assert.match(r.stdout, /^release_tag=1\.0\.0$/m, r.stdout + r.stderr);
  assert.ok(existsSync(path.join(f.wrong, "mine.txt")), "無関係のクローンの未コミットのファイルを消した");
  assert.ok(!existsSync(path.join(f.real, "mine.txt")), "起こした側のクローンを更新していない");
});

test("update.sh: リンクの作業フォルダでも実体の隣のクローンの install.sh に委譲する", (t) => {
  const f = fixture(t);
  const r = runIn(f.linked, path.join(SCRIPTS, "update.sh"), "--no-pull");
  assert.match(r.stdout, /^delegated=real$/m, r.stdout + r.stderr);
  // 宣言の途中にリンクがある形(手書き)。存在の確認(OS)と同じ場所を選ぶ
  mkdirSync(path.join(f.base, "real/sub"));
  symlinkSync(path.join(f.base, "real/sub"), path.join(f.base, "link/lnk"));
  writeFileSync(path.join(f.base, "link/other/Package.swift"), '.package(path: "../lnk/../fleetest"),\n');
  const m = runIn(path.join(f.base, "link/other"), path.join(SCRIPTS, "update.sh"), "--no-pull");
  assert.match(m.stdout, /^delegated=real$/m, m.stdout + m.stderr);
});

test("preflight.sh / update.sh: `--work-dir ../other` は実体の親の作業フォルダとその隣のクローンを選ぶ", (t) => {
  const f = fixture(t);
  const p = runIn(f.linked, path.join(SCRIPTS, "preflight.sh"), "--work-dir", "../other");
  assert.equal(p.stdout.match(/^work_dir=(.*)$/m)?.[1], path.join(f.base, "real/other"), p.stdout + p.stderr);
  const u = runIn(f.linked, path.join(SCRIPTS, "update.sh"), "--no-pull", "--work-dir", "../other");
  assert.match(u.stdout, /^delegated=real$/m, u.stdout + u.stderr);
});

test("update.sh / update-check.sh: `--tool-root ../fleetest` は実体の隣のクローンを選ぶ", (t) => {
  const f = fixture(t);
  const u = runIn(f.linked, path.join(SCRIPTS, "update.sh"), "--no-pull", "--tool-root", "../fleetest");
  assert.match(u.stdout, /^delegated=real$/m, u.stdout + u.stderr);
  const c = runIn(f.linked, path.join(SCRIPTS, "update-check.sh"), "--tool-root", "../fleetest");
  assert.equal(c.stdout.match(/^tool_root=(.*)$/m)?.[1], f.real, c.stdout + c.stderr);
});

test("update.sh: リンク経由のパスで起こしても、クローンが動いたら新しい版でやり直す", (t) => {
  const f = fixture(t);
  copyFileSync(path.join(SCRIPTS, "update.sh"), path.join(f.real, "Scripts/update.sh"));
  writeFileSync(path.join(f.real, "Scripts/install.sh"),
    `git -C "${f.real}" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m moved\n[ -z "$FT_UPDATE_REEXEC" ] || exit 1\n`);
  const alias = path.join(f.base, "alias");
  symlinkSync(f.real, alias);
  const r = runIn(f.linked, path.join(alias, "Scripts/update.sh"), "--no-pull");
  assert.match(r.stdout, /restarting with the updated update\.sh/, r.stdout + r.stderr);
});

test("mcp-server.sh / install-local.sh: 自分の置き場所を実体で求める", () => {
  for (const file of ["mcp-server.sh", "../vscode-fleetest/scripts/install-local.sh"]) {
    assert.match(readFileSync(path.join(SCRIPTS, file), "utf8"), /="\$\(cd -P "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)/, file);
  }
});
