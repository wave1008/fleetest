// runLaneDeviceMapping.ts: 拡張が起こした run のレーン id(プロファイルの名前)をモニターのタイルの id に揃える。
// Android のタイルは AVD 名でプロファイルの名前とずれ、名前のままだとレーンがタイルの無い id になり、実行ログ・実行中の印が
// そのデバイスに出なかった。
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { resolveWorkerTileIds, rewriteRunEventLaneIds } from "../src/runLaneDeviceMapping";

const worker = (id, deviceKey, machine) => ({
  id, name: id.split(":")[1], platform: id.split(":")[0], detail: "",
  ...(deviceKey !== undefined ? { deviceKey } : {}), ...(machine !== undefined ? { machine } : {}),
});
const device = (id, extra) => ({ id, ...extra });

test("deviceKey(serial / UDID)と machine でタイルを1台に決められたワーカーだけ、タイルの id に揃える", () => {
  const devices = [
    device("android:Pixel_10_Pro_Android_17_-03", { serial: "emulator-5558" }),
    device("ios:iPhone 18 Pro-01", { udid: "U-1" }),
    device("android:M1Max/Pixel_A", { serial: "emulator-5554", machine: "M1Max" }),
  ];
  const ids = resolveWorkerTileIds([
    worker("android:Pixel 10 Pro(Android 17)-03", "emulator-5558"),
    worker("ios:iPhone 18 Pro-01", "U-1"),                                // 既に同じ id = 載せない
    worker("android:Pixel 10 Pro(Android 17)-04"),                         // 識別子が無い
    worker("android:M1Max/Pixel A", "emulator-5554", "M1Max"),            // 機械も一致
    worker("android:Pixel B", "emulator-5554"),                            // 手元に同じ serial のタイルは無い(M1Max のもの)
  ], devices);
  assert.deepEqual([...ids], [
    ["android:Pixel 10 Pro(Android 17)-03", "android:Pixel_10_Pro_Android_17_-03"],
    ["android:M1Max/Pixel A", "android:M1Max/Pixel_A"],
  ]);
});

test("2台以上のタイルが同じ識別子を名乗るときは揃えない(誤ったタイルへ寄せない)", () => {
  const ids = resolveWorkerTileIds([worker("android:P", "emulator-5554")], [
    device("android:A", { serial: "emulator-5554" }), device("android:B", { serial: "emulator-5554" }),
  ]);
  assert.equal(ids.size, 0);
});

test("workersReady の workers[].id と各イベントの worker を置き換え、対応の無いものはそのまま", () => {
  const map = new Map([["android:Pixel 10 Pro(Android 17)-03", "android:Pixel_10_Pro_Android_17_-03"]]);
  const ready = rewriteRunEventLaneIds({ kind: "workersReady", workers: [worker("android:Pixel 10 Pro(Android 17)-03", "emulator-5558"), worker("ios:X")] }, map);
  assert.deepEqual(ready.workers.map((w) => w.id), ["android:Pixel_10_Pro_Android_17_-03", "ios:X"]);
  const started = rewriteRunEventLaneIds({ kind: "scenarioStarted", scenario: "S", worker: "android:Pixel 10 Pro(Android 17)-03" }, map);
  assert.equal(started.worker, "android:Pixel_10_Pro_Android_17_-03");
  const other = { kind: "scenarioStarted", scenario: "S", worker: "ios:X" };
  assert.equal(rewriteRunEventLaneIds(other, map), other);
});

// monitorPanel.ts の配線(webview へ出す前に揃える・workersReady で決めて run の間は変えない・runStarted で捨てる)。
// monitorPanel は vscode に依存して単体で起こせないのでソースで押さえる
test("monitorPanel.ts は reduceLaneEvent の前にレーン id を揃え、対応は runStarted で捨てる", () => {
  const source = readFileSync(path.resolve("src/monitorPanel.ts"), "utf8");
  assert.match(source, /reduceLaneEvent\(\s*this\.laneState, rewriteRunEventLaneIds\(message\.event, this\.workerTileIds\), Date\.now\(\),?\s*\)/);
  assert.match(source, /resolveWorkerTileIds\(message\.event\.workers, this\.latestMonitorDevices\)/);
  assert.match(source, /if \(!this\.workerTileIds\.has\(workerId\)\)/, "一度決めた対応は変えない");
  assert.match(source, /case "runStarted":\s*\n\s*this\.workerTileIds\.clear\(\);/);
  assert.match(source, /notifyMonitorDevices: \(devices\) => \{\s*\n\s*this\.latestMonitorDevices = devices;/);
});
