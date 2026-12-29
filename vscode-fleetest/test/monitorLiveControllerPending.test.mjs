// MonitorLiveController の「待っていた操作」と応答の配り先。コンストラクタは通さない(Object.create + 偽の依存)。

import assert from "node:assert/strict";
import test from "node:test";
import { MonitorLiveController } from "../src/monitorLiveController";

const TAP = (width, height) => ({ type: "tapPoint", clickX: 1, clickY: 1, displayWidth: width, displayHeight: height });

function make(overrides = {}) {
  const posted = [];
  const fired = [];
  const ctrl = Object.create(MonitorLiveController.prototype);
  Object.assign(ctrl, {
    deps: { post: (m) => posted.push(m.message), outputChannel: { appendLine() {} } },
    selectedDeviceId: "d",
    busy: false,
    busyObserving: false,
    idleWaiters: [],
    closeEpoch: 0,
    serveStopEpoch: 0,
    lastScreen: { width: 400, height: 800 },
    runGridAction: (a) => fired.push(a.type),
    refreshSnapshot: async () => {},
  }, overrides);
  return { ctrl, posted, fired };
}

test("パネルを閉じたら、観測の終わりを待っていた操作は撃たない", async () => {
  const { ctrl, fired } = make({ busy: true, busyObserving: true });
  const waiting = ctrl.handleGridAction("d", TAP(200, 400));
  const homeWaiting = ctrl.handleGridAction("d", { type: "home" });
  ctrl.stopProcesses();
  ctrl.setBusy(false);
  await Promise.all([waiting, homeWaiting]);
  assert.deepEqual(fired, []);
});

test("閉じなければ、観測の終わりを待って撃つ", async () => {
  const { ctrl, fired } = make({ busy: true, busyObserving: true });
  const waiting = ctrl.handleGridAction("d", { type: "home" });
  ctrl.setBusy(false);
  await waiting;
  assert.deepEqual(fired, ["home"]);
});

test("操作の最中に届いた操作は待たずに断る", async () => {
  const { ctrl, posted, fired } = make({ busy: true, busyObserving: false });
  await ctrl.handleGridAction("d", TAP(200, 400));
  assert.equal(posted.at(-1).type, "gridActionError");
  assert.deepEqual(fired, []);
});

test("絵と画面サイズの向きが違えば観測し直してから撃つ。合わないままなら撃たない", async () => {
  let refreshed = 0;
  const rotated = make();
  rotated.ctrl.refreshSnapshot = async () => { refreshed += 1; rotated.ctrl.lastScreen = { width: 800, height: 400 }; };
  await rotated.ctrl.handleGridAction("d", TAP(400, 200));
  assert.equal(refreshed, 1);
  assert.deepEqual(rotated.fired, ["tapPoint"]);

  const stuck = make();
  await stuck.ctrl.handleGridAction("d", TAP(400, 200));
  assert.deepEqual(stuck.fired, []);
  assert.equal(stuck.posted.at(-1).type, "gridActionError");
});

test("別の serve の出力は、いまの応答待ちを終わらせない", () => {
  const current = {};
  const old = {};
  const outcomes = [];
  const { ctrl } = make();
  ctrl.pendingServeRequest = { proc: current, resolve: (o) => outcomes.push(o), timeout: undefined, action: undefined };
  const event = { kind: "snapshot", ok: false, error: "x", bridgeStarting: false };
  ctrl.handleServeEvent(event, old);
  assert.equal(outcomes.length, 0);
  ctrl.handleServeEvent(event, current);
  assert.equal(outcomes.length, 1);
});

test("時間切れで止めている最中の serve へは書かず、「届いたか分からない」にもしない", async () => {
  const written = [];
  const proc = { exitCode: null, signalCode: null, stdin: { writable: false, write: (s) => written.push(s) } };
  const { ctrl } = make({ serveProcess: proc, serveRestartPending: false, wedgedServes: new WeakSet([proc]) });
  const { action } = await ctrl.sendServeCommandNow({ cmd: "home" });
  assert.deepEqual(written, []);
  assert.equal(action.ok, false);
  assert.equal(action.deliveryUnknown, false);
});
