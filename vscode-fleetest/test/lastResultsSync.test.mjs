// lastResultsSync.test.mjs
// diffLastResults / absorbIntoSnapshot(vscode 非依存の純粋関数)と、registerLastResultsSync の
// 監視先の張り替え(reconfigure)の回帰テスト。後者は controller を最小 duck type(items.forEach)で
// 渡し、合成 run を作らない経路(ツリーに leaf が無い = onResultsApplied だけ呼ばれる)で観測する。

import assert from "node:assert/strict";
import * as esbuild from "esbuild";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createRequire } from "node:module";
import { test } from "node:test";
import { absorbIntoSnapshot, diffLastResults, registerLastResultsSync } from "../src/lastResultsSync";

test("diffLastResults: previous が空なら current の全件を報告する", () => {
  const current = new Map([
    ["A.s1", "passed"],
    ["A.s2", "failed"],
  ]);
  const changed = diffLastResults(current, new Map());
  assert.deepEqual(
    changed.sort((a, b) => a.id.localeCompare(b.id)),
    [
      { id: "A.s1", state: "passed" },
      { id: "A.s2", state: "failed" },
    ],
  );
});

test("diffLastResults: current と previous が同一なら空", () => {
  const snapshot = new Map([["A.s1", "passed"]]);
  assert.deepEqual(diffLastResults(snapshot, new Map(snapshot)), []);
});

test("diffLastResults: 状態が変わった id のみ報告する", () => {
  const previous = new Map([
    ["A.s1", "passed"],
    ["A.s2", "failed"],
  ]);
  const current = new Map([
    ["A.s1", "passed"],
    ["A.s2", "passed"],
  ]);
  assert.deepEqual(diffLastResults(current, previous), [{ id: "A.s2", state: "passed" }]);
});

test("diffLastResults: previous にあり current に無い id は報告しない", () => {
  const previous = new Map([
    ["A.s1", "passed"],
    ["A.s2", "failed"],
  ]);
  const current = new Map([["A.s1", "passed"]]);
  assert.deepEqual(diffLastResults(current, previous), []);
});

test("absorb: GUI 実行分だけ進め、次 diff の合成 run 対象から外す", () => {
  const snapshot = new Map([["A.s1", "failed"]]);
  const current = new Map([
    ["A.s1", "passed"], // GUI 実行で failed → passed
    ["B.s1", "failed"], // ターミナル実行分(absorb 対象外)
  ]);
  absorbIntoSnapshot(snapshot, current, ["A.s1"]);
  assert.deepEqual(diffLastResults(current, snapshot), [{ id: "B.s1", state: "failed" }]);
});

test("absorb: NFD の id でも NFC のストアキーへ揃う(lookupKey 正規化)", () => {
  const nfc = "デ".normalize("NFC");
  const nfd = nfc.normalize("NFD");
  const snapshot = new Map();
  const current = new Map([[nfc, "passed"]]);
  absorbIntoSnapshot(snapshot, current, [nfd]);
  assert.deepEqual(diffLastResults(current, snapshot), []);
});

test("absorb: current に無い id(dry-run 等の未記録)は snapshot から消す", () => {
  const snapshot = new Map([["A.s1", "failed"]]);
  const current = new Map();
  absorbIntoSnapshot(snapshot, current, ["A.s1"]);
  assert.equal(snapshot.size, 0);
});

// ---- reconfigure ----
// fs.watch は登録時に解決した project のディレクトリで固定なので、fleetest.project を切り替えても
// 新プロジェクトでの CLI 実行がツリーへ届かなかった。反映は DEBOUNCE_MS(1 秒)の後。

const DEBOUNCE_WAIT_MS = 1500;

/** 反映されるまで書き直す。fs.watch は登録の直後の変更を落とす(macOS・40並列の実測 57/160 回。1秒後なら 0/160)ので、
 * 1回書いて待つだけだと並列実行中に赤になる。同じ値の書き直しは差分にならず反映は増えない。尽きたら呼び手の assert が落ちる */
async function writeUntil(write, condition, attempts = 5) {
  for (let i = 0; i < attempts && !condition(); i++) {
    write();
    const deadline = Date.now() + 3000; // DEBOUNCE_MS より長く(短いと書き直しが反映を先送りし続ける)
    while (!condition() && Date.now() < deadline) await new Promise((r) => setTimeout(r, 25));
  }
}
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function makeWorkspace(projects) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "fleetest-lrs-reconf-"));
  for (const project of projects) {
    fs.mkdirSync(path.join(root, ".fleetest", "last-results", project), { recursive: true });
    // resolveProjectName は候補(TestProjects/ 配下の実ディレクトリ)に無い設定値を採用しない。
    fs.mkdirSync(path.join(root, "TestProjects", project), { recursive: true });
  }
  return root;
}

// last-results/<project>/ の直下はプロファイルごとのサブディレクトリ(lastResults.ts の
// readAllResults 参照)。この統合テストは実ファイルシステム + fs.watch を使うので、新レイアウトの
// パスへ書く
function writeResult(root, project, profile, scenarioId, state) {
  const dir = path.join(root, ".fleetest", "last-results", project, profile);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, scenarioId), state);
}

test("reconfigure: プロジェクト切替後は新プロジェクトの last-results への書き込みが反映される", async () => {
  const root = makeWorkspace(["ProjA", "ProjB"]);
  const config = { project: "ProjA" };
  let applied = 0;
  const sync = registerLastResultsSync({
    controller: { items: { forEach: () => {}, size: 0 } },
    workspaceRoot: root,
    getConfig: () => config,
    isGuiRunActive: () => false,
    outputChannel: { appendLine: () => {} },
    onResultsApplied: () => { applied += 1; },
  });
  try {
    // last-results/<project>/ の直下はプロファイルごとのサブディレクトリ
    await writeUntil(() => writeResult(root, "ProjA", "ios-inapp-boost", "Login.S0010", "passed"), () => applied >= 1);
    await sleep(DEBOUNCE_WAIT_MS); // 遅れて分かれた通知を切替の前に出し切る(旧監視が残る不具合を、切替後の反映と数え違えない)
    assert.equal(applied, 1, "切替前: ProjA への書き込みが反映される(実験系の陽性対照)");

    config.project = "ProjB";
    sync.reconfigure();
    await writeUntil(() => writeResult(root, "ProjB", "ios-inapp-boost", "Login.S0010", "failed"), () => applied >= 2);
    assert.equal(applied, 2, "切替後: ProjB への書き込みが反映されない(監視先が旧プロジェクトのまま)");
  } finally {
    sync.dispose();
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("reconfigure: スナップショットを捨てるので、同じ id・同じ状態でも新プロジェクトの値として反映される", async () => {
  // 5 SUT はシナリオ ID を共有する。旧プロジェクトのスナップショットと差分を取ると、新プロジェクトで
  // 同じ状態の id が「変化なし」として落ちる。
  const root = makeWorkspace(["ProjA", "ProjB"]);
  const config = { project: "ProjA" };
  let applied = 0;
  const sync = registerLastResultsSync({
    controller: { items: { forEach: () => {}, size: 0 } },
    workspaceRoot: root,
    getConfig: () => config,
    isGuiRunActive: () => false,
    outputChannel: { appendLine: () => {} },
    onResultsApplied: () => { applied += 1; },
  });
  try {
    await writeUntil(() => writeResult(root, "ProjA", "ios-inapp-boost", "Login.S0010", "passed"), () => applied >= 1);
    await sleep(DEBOUNCE_WAIT_MS); // 遅れて分かれた通知を切替の前に出し切る(旧監視が残る不具合を、切替後の反映と数え違えない)
    assert.equal(applied, 1);

    config.project = "ProjB";
    sync.reconfigure();
    await writeUntil(() => writeResult(root, "ProjB", "ios-inapp-boost", "Login.S0010", "passed"), () => applied >= 2);
    assert.equal(applied, 2);
  } finally {
    sync.dispose();
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("dispose 後は書き込みが反映されない(watch と timer が閉じている)", async () => {
  const root = makeWorkspace(["ProjA"]);
  let applied = 0;
  const sync = registerLastResultsSync({
    controller: { items: { forEach: () => {}, size: 0 } },
    workspaceRoot: root,
    getConfig: () => ({ project: "ProjA" }),
    isGuiRunActive: () => false,
    outputChannel: { appendLine: () => {} },
    onResultsApplied: () => { applied += 1; },
  });
  sync.dispose();
  try {
    writeResult(root, "ProjA", "ios-inapp-boost", "Login.S0010", "passed");
    await sleep(DEBOUNCE_WAIT_MS);
    assert.equal(applied, 0);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

// 合成 run を作る経路は `new vscode.TestRunRequest()` を通る。ビルドの vscode スタブは
// コンストラクタを持たないので、TestRunRequest だけを持つ代役で束ね直す
async function registerWithTestRunRequest() {
  const out = await esbuild.build({
    entryPoints: [path.resolve("src/lastResultsSync.ts")],
    bundle: true,
    platform: "node",
    format: "cjs",
    write: false,
    plugins: [{
      name: "vscode-test-run-request",
      setup(build) {
        build.onResolve({ filter: /^vscode$/ }, () => ({ path: "vscode", namespace: "stub" }));
        build.onLoad({ filter: /.*/, namespace: "stub" }, () => ({
          contents: "exports.TestRunRequest = class {}; exports.TestMessage = class {};",
          loader: "js",
        }));
      },
    }],
  });
  const module = { exports: {} };
  const require = createRequire(path.resolve("package.json"));
  new Function("module", "exports", "require", out.outputFiles[0].text)(module, module.exports, require);
  return module.exports.registerLastResultsSync;
}

test("反映先のアイテムが無かった結果は、ツリーを作り直した後の reapply で反映する", async () => {
  const root = makeWorkspace(["ProjA"]);
  writeResult(root, "ProjA", "ios-inapp-boost", "Login.S0010", "passed");
  const leaves = [];
  const passed = [];
  let applied = 0;
  const register = await registerWithTestRunRequest();
  const sync = register({
    controller: {
      items: { forEach: (f) => leaves.forEach(f) },
      createTestRun: () => ({ passed: (item) => passed.push(item.id), failed() {}, end() {} }),
    },
    workspaceRoot: root,
    getConfig: () => ({ project: "ProjA" }),
    isGuiRunActive: () => false,
    outputChannel: { appendLine: () => {} },
    onResultsApplied: () => { applied += 1; },
  });
  try {
    sync.reapply();
    await sleep(DEBOUNCE_WAIT_MS);
    assert.equal(applied, 1, "前提: ストアは読まれた");
    assert.deepEqual(passed, []);

    leaves.push({ id: "Login.S0010", children: { forEach: () => {} } });
    sync.reapply();
    await sleep(DEBOUNCE_WAIT_MS);
    assert.deepEqual(passed, ["Login.S0010"]);
    assert.equal(applied, 1, "ストアは変わっていないので通知は重ねない");

    sync.reapply();
    await sleep(DEBOUNCE_WAIT_MS);
    assert.deepEqual(passed, ["Login.S0010"], "反映済みは合成 run を作り直さない");
  } finally {
    sync.dispose();
    fs.rmSync(root, { recursive: true, force: true });
  }
});
