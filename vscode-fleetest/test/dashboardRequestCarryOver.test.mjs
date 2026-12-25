// ダッシュボードの詳細・推移の取得中に来た依頼を捨てない(捨てると、後から開いた側の「読み込み中」が残る)。
// 応答の無い依頼が残らないことを、取得をわざと待たせて見る。

import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { after, test } from "node:test";
import { MonitorDashboardController } from "../src/monitorDashboardController.ts";

const workspaceRoot = fs.mkdtempSync(path.join(os.tmpdir(), "ft-dashboard-"));
fs.mkdirSync(path.join(workspaceRoot, "TestProjects", "P", "scenarios"), { recursive: true });
after(() => fs.rmSync(workspaceRoot, { recursive: true, force: true }));

function makeController() {
  const posted = [];
  const pending = [];
  const controller = new MonitorDashboardController({
    workspaceRoot,
    getConfig: () => ({ project: "P" }),
    post: (message) => posted.push(message),
    refreshStorage: () => {},
    sinceStore: { get: () => undefined, set: () => {} },
  });
  controller.runOneShotTracked = (args) => new Promise((resolve) => pending.push({ args, resolve }));
  const settle = async () => {
    for (let i = 0; i < 5; i += 1) await new Promise((resolve) => setImmediate(resolve));
  };
  const answer = async () => {
    pending.shift().resolve({ json: null, stderrTail: "boom", exitCode: 1 });
    await settle();
  };
  return { controller, posted, pending, answer, settle };
}

test("詳細: 取得中に別の実行を開いたら、最新の1件を続けて取る", async () => {
  const { controller, posted, pending, answer, settle } = makeController();
  void controller.handleRunDetail("A");
  void controller.handleRunDetail("B");
  void controller.handleRunDetail("C", ["C1"]);
  await settle();
  assert.equal(pending.length, 1, "同時には1件だけ");
  await answer();
  assert.equal(pending.length, 1, "持ち越した依頼を取り始める");
  assert.ok(pending[0].args.includes("C1"), "最新の依頼の構成 run を使う");
  await answer();
  assert.deepEqual(posted.map((m) => m.runID), ["A", "C"]);
  assert.equal(pending.length, 0);
});

test("推移: 取得中に別のシナリオを開いたら、最新の1件を続けて取る", async () => {
  const { controller, posted, pending, answer, settle } = makeController();
  void controller.handleTrend("A");
  void controller.handleTrend("B");
  await settle();
  await answer();
  await answer();
  assert.deepEqual(posted.map((m) => m.scenarioID), ["A", "B"]);
  assert.equal(pending.length, 0);
});

test("パネルを閉じたら、持ち越した依頼を取り始めない", async () => {
  const { controller, pending, answer, settle } = makeController();
  void controller.handleRunDetail("A");
  void controller.handleRunDetail("B");
  void controller.handleTrend("A");
  void controller.handleTrend("B");
  void controller.refresh();
  void controller.refresh();
  await settle();
  controller.dispose();
  await answer();
  await answer();
  await answer();
  assert.equal(pending.length, 0);
});
