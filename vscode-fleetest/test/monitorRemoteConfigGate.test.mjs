// remoteConfig を受け取る前の webview の表は空。その setRemoteConfig を同期すると登録済みの機械が全部消える。
import assert from "node:assert/strict";
import { test } from "node:test";
import { MonitorPanelController } from "../src/monitorPanel";

test("setRemoteConfig: この webview へ remoteConfig を送るまで受け付けない", async () => {
  const synced = [];
  const controller = Object.create(MonitorPanelController.prototype);
  controller.remoteHostsSyncChain = Promise.resolve();
  controller.syncRemoteHostsFromWebview = async (hosts) => { synced.push(hosts); };
  const message = { type: "setRemoteConfig", hosts: [] };

  controller.remoteConfigSentToWebview = false;
  controller.handleWebviewMessage(message);
  await controller.remoteHostsSyncChain;
  assert.equal(synced.length, 0);

  controller.remoteConfigSentToWebview = true;
  controller.handleWebviewMessage(message);
  await controller.remoteHostsSyncChain;
  assert.equal(synced.length, 1);
});

test("setRemoteConfig: 後ろに同期が待っている間は remoteConfig を返さない", async () => {
  const posts = [];
  const controller = Object.create(MonitorPanelController.prototype);
  controller.remoteHostsSyncChain = Promise.resolve();
  controller.queuedRemoteHostsSyncs = 0;
  controller.remoteConfigSentToWebview = true;
  controller.lastKnownRemoteHosts = [];
  controller.workspaceRoot = "/tmp";
  controller.outputChannel = { appendLine() {} };
  controller.getConfig = () => ({ binaryPath: "/nonexistent" });
  controller.processManager = { setMachineOrder() {} };
  controller.post = (message) => posts.push(message);
  const message = { type: "setRemoteConfig", hosts: [] };
  controller.handleWebviewMessage(message);
  controller.handleWebviewMessage(message);
  await controller.remoteHostsSyncChain;
  assert.equal(posts.filter((m) => m.type === "remoteConfig").length, 1);
  assert.equal(controller.queuedRemoteHostsSyncs, 0);
});
