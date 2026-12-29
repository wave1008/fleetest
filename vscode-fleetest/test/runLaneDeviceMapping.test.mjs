// runLaneDeviceMapping.ts: 拡張が起こした run のレーン id(プロファイルの名前)を、決められるときだけモニターのタイルの id に揃える。
// 守るもの: 誤ったタイルへは寄せない(1台に決まらない・platform / machine / 接続が合わない・重なる・後から変える、をしない)
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { decideWorkerTileIds, rewriteRunEventLaneIds } from "../src/runLaneDeviceMapping";

const worker = (id, deviceKey, machine) => ({
  id, name: id.split(":")[1], platform: id.split(":")[0], detail: "",
  ...(deviceKey !== undefined ? { deviceKey } : {}), ...(machine !== undefined ? { machine } : {}),
});
const device = (id, extra) => ({ id, platform: id.split(":")[0], state: "connected", ...extra });
const decide = (workers, devices, decisions = new Map()) => {
  decideWorkerTileIds(workers, devices, decisions);
  return decisions;
};

test("手元の台で、deviceKey・platform が合う connected のタイルがちょうど1台のときだけ揃える(リモートの台は揃えない)", () => {
  const devices = [
    device("android:Pixel_10_Pro_Android_17_-03", { serial: "emulator-5558" }),
    device("ios:Twin", { udid: "emulator-5560" }),                              // platform 違い
    device("android:Stopped", { serial: "emulator-5562", state: "booted" }),    // 接続していない
    device("android:M1Max/Pixel_A", { serial: "emulator-5554", machine: "M1Max" }),
  ];
  const decisions = decide([
    worker("android:Pixel 10 Pro(Android 17)-03", "emulator-5558"),
    worker("android:P2", "emulator-5560"),
    worker("android:P3", "emulator-5562"),
    worker("android:P4"),                                   // 識別子が無い
    worker("android:M1Max/Pixel A", "emulator-5554", "M1Max"),  // リモートの台は揃えない
    worker("android:P5", "emulator-5554"),                  // 手元の同じ serial のタイルは無い
  ], devices);
  assert.deepEqual([...decisions], [
    ["android:Pixel 10 Pro(Android 17)-03", "android:Pixel_10_Pro_Android_17_-03"],
    ["android:P2", null], ["android:P3", null], ["android:P4", null],
    ["android:M1Max/Pixel A", null], ["android:P5", null],
  ]);
});

test("2台が同じ識別子を名乗るとき・揃え先が別のワーカーのレーンと重なるときは揃えない", () => {
  assert.equal(decide([worker("android:P", "emulator-5554")], [
    device("android:A", { serial: "emulator-5554" }), device("android:B", { serial: "emulator-5554" }),
  ]).get("android:P"), null);
  // ios:iPhone 17-01(識別子なし = 元の id のまま)と、揃え先が同じ id になるワーカー
  const decisions = decide([worker("ios:iPhone 17-01"), worker("ios:iPhone X", "U-1")],
    [device("ios:iPhone 17-01", { udid: "U-1" })]);
  assert.equal(decisions.get("ios:iPhone X"), null, "重なるなら揃えない");
});

// 同じ AVD を別の名前で書いた2つの登録(2枚のタイルが同じ serial を名乗る)。揃えずに名前のレーンに残すと、それは run が
// 使った登録のタイルの id そのもの = そのタイルに出る(CLI の run の RunLogTailer.destination と同じ結果)
test("同じ serial を名乗る2枚のうち run が使った登録のタイルには、揃えずにそのまま出る", () => {
  const decisions = decide([worker("android:Pixel 8", "emulator-5554")], [
    device("android:Pixel 8", { serial: "emulator-5554" }), device("android:Pixel_8", { serial: "emulator-5554" }),
  ]);
  assert.equal(decisions.get("android:Pixel 8"), null);
  const event = rewriteRunEventLaneIds({ kind: "scenarioStarted", worker: "android:Pixel 8" }, decisions);
  assert.equal(event.worker, "android:Pixel 8", "run が使った登録のタイルの id");
});

test("同じ周期の中で断ったワーカーは元の id のまま = その id へ別のワーカーを揃えない", () => {
  // A の候補(android:T1)は C の元の id と重なって断られ、A は android:X のまま。B の候補 android:X は A と重なる
  const decisions = decide(
    [worker("android:T1"), worker("android:X", "k1"), worker("android:Y", "k2")],
    [device("android:T1", { serial: "k1" }), device("android:X", { serial: "k2" })],
  );
  assert.equal(decisions.get("android:X"), null);
  assert.equal(decisions.get("android:Y"), null, "断った A の元の id へ B を寄せない");
});

test("後で外れた候補の元の id へ、先に見た候補を揃えない(重なりは動かなくなるまで外す)", () => {
  // A→T・C→U の候補。C は D(元の id android:U)と重なって外れ、元の android:T に残る = A→T も重なるので外す
  const decisions = decide(
    [worker("android:A", "k1"), worker("android:T", "k2"), worker("android:U")],
    [device("android:T", { serial: "k1" }), device("android:U", { serial: "k2" })],
  );
  assert.deepEqual([decisions.get("android:A"), decisions.get("android:T")], [null, null]);
  const lanes = ["android:A", "android:T", "android:U"].map((id) => decisions.get(id) ?? id);
  assert.equal(new Set(lanes).size, lanes.length, "どの2つのワーカーも同じレーンにならない");
});

test("最初の判断(揃えない、も含む)は送り直しの workersReady でも変えない", () => {
  const decisions = decide([worker("android:P", "emulator-5558")], []);  // まだ観測していない = 揃えない
  decide([worker("android:P", "emulator-5558")], [device("android:Tile", { serial: "emulator-5558" })], decisions);
  assert.equal(decisions.get("android:P"), null, "後から揃えるとレーンの id が途中で変わる");
});

test("workersReady の workers[].id と各イベントの worker を揃え、揃えないものはそのまま", () => {
  const decisions = new Map([["android:Pixel 10 Pro(Android 17)-03", "android:Pixel_10_Pro_Android_17_-03"], ["ios:X", null]]);
  const ready = rewriteRunEventLaneIds({ kind: "workersReady", workers: [worker("android:Pixel 10 Pro(Android 17)-03", "emulator-5558"), worker("ios:X")] }, decisions);
  assert.deepEqual(ready.workers.map((w) => w.id), ["android:Pixel_10_Pro_Android_17_-03", "ios:X"]);
  const started = rewriteRunEventLaneIds({ kind: "scenarioStarted", scenario: "S", worker: "android:Pixel 10 Pro(Android 17)-03" }, decisions);
  assert.equal(started.worker, "android:Pixel_10_Pro_Android_17_-03");
  const other = { kind: "scenarioStarted", scenario: "S", worker: "ios:X" };
  assert.equal(rewriteRunEventLaneIds(other, decisions), other);
});

// monitorPanel.ts の配線(webview へ出す前に揃える・workersReady で判断する・runStarted で捨てる)。
// monitorPanel は vscode に依存して単体で起こせないのでソースで押さえる
test("monitorPanel.ts は reduceLaneEvent の前にレーン id を揃え、判断は runStarted で捨てる", () => {
  const source = readFileSync(path.resolve("src/monitorPanel.ts"), "utf8");
  assert.match(source, /reduceLaneEvent\(\s*this\.laneState, rewriteRunEventLaneIds\(message\.event, this\.workerTileIds\), Date\.now\(\),?\s*\)/);
  assert.match(source, /decideWorkerTileIds\(message\.event\.workers, this\.processManager\.currentDevicesForLaneMapping, this\.workerTileIds\)/);
  assert.match(source, /case "runStarted":\s*\n\s*this\.workerTileIds\.clear\(\);/);
  // 一覧はモニターが止まる・起動し直すときに捨てる(止まっている間の古い一覧で、同じ serial の別の AVD を取り違えない)
  const manager = readFileSync(path.resolve("src/monitorProcessManager.ts"), "utf8");
  for (const fn of ["startMonitorProcess", "stopMonitorProcess"]) {
    const body = new RegExp(`\\n  ${fn}\\(\\): void \\{[\\s\\S]*?\\n  \\}`).exec(manager);
    assert.ok(body, `${fn} がある`);
    assert.match(body[0], /this\.devicesForLaneMapping = \[\];/, `${fn} で一覧を捨てる`);
  }
  // 埋めるのは今動いていて止めていないモニターの観測だけ・予期せず落ちたときも捨てる
  // 弾くのは stdout の入口の1箇所(止めたプロセスは stop の番号が進んでいる)。弾いた後の観測だけが代入へ届く
  const gate = /if \(value\.kind !== "monitorRunLog"\s*&& \(this\.monitorProcess !== proc \|\| spawnEpoch !== this\.monitorStopEpoch\)\) \{\s*return;\s*\}/.exec(manager);
  assert.ok(gate, "今のプロセスでない・止めたプロセスの観測は入口で捨てる");
  assert.ok(gate.index < manager.indexOf("this.devicesForLaneMapping = value.devices;"), "代入より前に捨てる");
  // 止めたと数えるのは stopMonitorProcess だけで、そこで番号を進める(入口の条件が「止めていない」を含む根拠)
  assert.equal((manager.match(/this\.stoppingMonitors\.add\(/g) ?? []).length, 1);
  assert.match(manager, /\n  stopMonitorProcess\(\): void \{\s*this\.monitorStopEpoch \+= 1;[\s\S]*?this\.stoppingMonitors\.add\(proc\);/);
  assert.match(manager, /this\.monitorProcess = undefined;\s*\n\s*\/\/[^\n]*\n\s*this\.devicesForLaneMapping = \[\];/);
  assert.equal((manager.match(/this\.devicesForLaneMapping = /g) ?? []).length, 4, "書くのは開始・停止・落ちた時・観測の4か所だけ");
});

// 1台のリモートへ出した run は workersReady に machine が付かない = deviceKey を残すと手元の同じ serial のタイルへ寄せる。
// 中継(Swift)が外すことをソースで押さえる(RemoteRelay.strippingWorkerDeviceKeys 自体は RemoteDispatchTests)
test("1台のリモートへ出した api run の中継は workersReady の deviceKey を外す", () => {
  const source = readFileSync(path.resolve("../Sources/fleetest/RemoteRunDispatcher.swift"), "utf8");
  assert.match(source, /ConsoleOut\.out\(mode == \.apiRun \? RemoteRelay\.strippingWorkerDeviceKeys\(rewritten\) : rewritten\)/);
});
