// `.git` の無い fleetest の複製(アーカイブの展開・コピー)が受け手のリポジトリの中にあるとき、update.sh は受け手のリポジトリに触らない。
// `git -C <複製>` は親へ遡って受け手のリポジトリを見つけるので、`.git` を見ずに撃つと「分岐したクローンの復旧」が
// 受け手の未コミットの編集とコミットを消す(実際に再現した)。

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";

const UPDATE_SH = path.join(process.cwd(), "..", "Scripts/update.sh");
// 開発者の設定・git フックが渡す GIT_DIR に結果を左右させない
const ENV = { ...process.env, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_NOSYSTEM: "1" };
for (const key of ["FLEETEST_REF", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"]) delete ENV[key];

function git(cwd, ...args) {
  const r = spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", ...args], { cwd, env: ENV, encoding: "utf8" });
  assert.equal(r.status, 0, `git ${args.join(" ")}: ${r.stderr}`);
  return r.stdout.trim();
}

/** 上流と分岐した repo/(work/ と fleetest/ を含む)。withGit なら fleetest/ 自身が分岐したクローン(陽性対照) */
function run(t, withGit) {
  const base = realpathSync(mkdtempSync(path.join(tmpdir(), "ft-update-nongit-")));
  t.after(() => rmSync(base, { recursive: true, force: true }));
  const repo = path.join(base, "repo");
  const tool = path.join(repo, "fleetest");
  const work = path.join(repo, "work");
  mkdirSync(path.join(tool, "Sources/FTScenarioRunner"), { recursive: true });
  mkdirSync(path.join(tool, "Scripts"));
  mkdirSync(work);
  writeFileSync(path.join(tool, "Sources/FTScenarioRunner/main.swift"), "\n");
  writeFileSync(path.join(tool, "Scripts/install.sh"), "echo delegated\nexit 1\n");
  writeFileSync(path.join(work, "Package.swift"), '.package(path: "../fleetest"),\n');
  const owner = withGit ? tool : repo;
  git(owner, "init", "-q", "-b", "main");
  git(owner, "add", "-A");
  git(owner, "commit", "-q", "-m", "base");
  const upstream = path.join(base, "up.git");
  git(base, "clone", "-q", "--bare", owner, upstream);
  git(owner, "remote", "add", "origin", upstream);
  git(owner, "commit", "-q", "--allow-empty", "-m", "upstream");
  git(owner, "push", "-q", "origin", "main");
  git(owner, "reset", "-q", "--hard", "HEAD~1");
  git(owner, "commit", "-q", "--allow-empty", "-m", "mine");
  writeFileSync(path.join(tool, "untracked.txt"), "x\n");
  writeFileSync(path.join(work, "Package.swift"), '.package(path: "../fleetest"),\n// edited\n');
  const r = spawnSync("bash", [UPDATE_SH, "--force"], { cwd: work, env: ENV, encoding: "utf8" });
  assert.match(r.stdout, /^delegated$/m, r.stdout + r.stderr);
  return { out: r.stdout, head: git(owner, "log", "-1", "--format=%s"), edited: readFileSync(path.join(work, "Package.swift"), "utf8").includes("edited"),
    untracked: existsSync(path.join(tool, "untracked.txt")) };
}

test("update.sh: .git の無い複製では、それを含む受け手のリポジトリを巻き戻さない", (t) => {
  const r = run(t, false);
  assert.doesNotMatch(r.out, /Realign/);
  assert.deepEqual([r.head, r.edited, r.untracked], ["mine", true, true], r.out);
});

test("update.sh: 本物のクローンが分岐していれば従来どおり上流へ寄せる(陽性対照)", (t) => {
  const r = run(t, true);
  assert.match(r.out, /Realigned the clone/);
  assert.deepEqual([r.head, r.edited, r.untracked], ["upstream", true, false], r.out);
});
