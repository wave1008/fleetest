// 「GPU で再起動」(restart-devices)の拒否・失敗を画面に出す(ログだけにしない)。
import assert from "node:assert/strict";
import fs from "node:fs"; import os from "node:os"; import path from "node:path";
import { test } from "node:test";
import { MonitorDeviceOps } from "../src/monitorDeviceOps";

async function restart(script) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "ft-restartfail-"));
  const binaryPath = path.join(dir, "fleetest");
  fs.writeFileSync(binaryPath, `#!/bin/sh\n${script}\n`);
  fs.chmodSync(binaryPath, 0o755);
  const posts = [];
  const ops = new MonitorDeviceOps({ workspaceRoot: "/tmp",
    getConfig: () => ({ binaryPath, project: "P", profile: "" }),
    outputChannel: { appendLine() {} }, post: (m) => posts.push(m), writeMonitorControl: () => {},
    notifyProjectDeviceCatalogChanged: () => {}, stopDeviceStreams: () => {}, stopAllStreams: () => {} });
  ops.restartWithGpu("Pixel-01");
  const t0 = Date.now();
  while (!posts.some((m) => m.type === "deviceOpFailed") && Date.now() - t0 < 5000) {
    await new Promise((r) => setTimeout(r, 10));
  }
  await new Promise((r) => setTimeout(r, 200)); // close まで待って重複が無いことを見る
  fs.rmSync(dir, { recursive: true, force: true });
  return posts.filter((m) => m.type === "deviceOpFailed");
}

test("finished の ok:false はその台の失敗として1回だけ出す", async () => {
  const failed = await restart(`echo '{"kind":"finished","ok":false,"error":"in use by a run"}'\nexit 1`);
  assert.deepEqual(failed, [{ type: "deviceOpFailed", name: "Pixel-01", message: "in use by a run" }]);
});

test("finished を出さずに落ちたら stderr の理由を出す", async () => {
  const failed = await restart(`echo 'Error: unknown profile' >&2\nexit 64`);
  assert.equal(failed.length, 1);
  assert.match(failed[0].message, /unknown profile/);
});
