// monitorProfilesWriteTarget.test.mjs
// フォーム由来の書き込みは「編集を始めたプロジェクト」が今のプロジェクトと違えば書かない。
// 依頼の時点で書き先を解決し直すと、切り替え先の同名のプロファイルを前のプロジェクトの値で上書きする。

import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { MonitorProfilesController } from "../src/monitorProfilesController";

function makeController(t) {
  const workspaceRoot = fs.mkdtempSync(path.join(os.tmpdir(), "fleetest-write-target-test-"));
  t.after(() => fs.rmSync(workspaceRoot, { recursive: true, force: true }));
  const files = {};
  for (const [kind, name, body] of [["runs", "ios", { app: "b-app", devices: [] }], ["apps", "app", { platform: "ios" }]]) {
    const dir = path.join(workspaceRoot, "TestProjects", "B", "profiles", kind);
    fs.mkdirSync(dir, { recursive: true });
    files[kind] = path.join(dir, `${name}.json`);
    fs.writeFileSync(files[kind], JSON.stringify(body), "utf8");
  }
  const posts = [];
  const controller = Object.create(MonitorProfilesController.prototype);
  controller.runFormWrites = new Map();
  controller.deps = {
    workspaceRoot,
    getConfig: () => ({ binaryPath: "fleetest", project: "B", profile: "" }),
    outputChannel: { appendLine() {} },
    post: (message) => posts.push(message),
  };
  return { controller, files, posts };
}

test("別のプロジェクトの一覧から選んだデバイスの除去は、確認を出さずに断る", async (t) => {
  const { controller, files } = makeController(t);
  fs.writeFileSync(files.runs, JSON.stringify({ app: "b-app", devices: [{ platform: "ios", name: "n" }] }), "utf8");
  const before = fs.readFileSync(files.runs, "utf8");
  // テストの vscode の代役は window を持たない = 最初に触った API の名前で、どちらの道へ入ったかが分かる
  await assert.rejects(controller.handleRunProfileDeviceRemove("A", [{ platform: "ios", name: "n" }]), /showErrorMessage/);
  await assert.rejects(controller.handleRunProfileDeviceRemove("B", [{ platform: "ios", name: "n" }]), /showWarningMessage/);
  assert.equal(fs.readFileSync(files.runs, "utf8"), before);
});

test("別のプロジェクトで始めた編集は、実行プロファイル・アプリプロファイル・デバイス追加のどれも書かない", (t) => {
  const { controller, files, posts } = makeController(t);
  const before = [files.runs, files.apps].map((f) => fs.readFileSync(f, "utf8"));

  controller.handleRunProfileSave({ type: "runProfileSave", project: "A", profile: "ios", fields: {} });
  controller.handleAppProfileSave({ type: "appProfileSave", project: "A", profile: "app", fields: {} });
  controller.handleRunProfileDevicesSync({
    type: "runProfileDevicesSync", project: "A", profile: "ios",
    add: [{ platform: "ios", name: "n" }], source: { kind: "local" },
  });

  assert.deepEqual([files.runs, files.apps].map((f) => fs.readFileSync(f, "utf8")), before);
  assert.deepEqual(posts.map((m) => [m.type, m.ok]), [
    ["runProfileSaveResult", false],
    ["appProfileSaveResult", false],
    ["runProfileDevicesSyncResult", false],
  ]);
  assert.match(posts[0].error, /プロジェクトが切り替わった/);
});
