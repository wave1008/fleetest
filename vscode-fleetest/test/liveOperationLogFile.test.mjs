// liveOperationLogFile.ts(操作記録の NDJSON ファイル)。契約は同ファイル冒頭・Swift 側の読み手と同期。

import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import {
  LIVE_OPLOG_MAX_LINES,
  LiveOperationLogFile,
  liveOplogDeviceKey,
  liveOplogFilePath,
} from "../src/liveOperationLogFile";

const ios = { platform: "ios", udid: "AB12-CD/34", serial: null };
const android = { platform: "android", udid: null, serial: "emulator-5554" };
const IOS_ID = "ios:iPhone 17";
const ANDROID_ID = "android:Pixel_A";
const row = (label, extra = {}) => ({ label, ok: true, error: null, app: null, step: null, ...extra });

function tempRoot(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "oplog-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test("ファイル名: id の [A-Za-z0-9._-] 以外は _ にする・鍵は ios:<udid> / android:<serial>", (t) => {
  const root = tempRoot(t);
  assert.equal(liveOplogFilePath(root, ios), path.join(root, ".fleetest", "live-oplog", "ios-AB12-CD_34.ndjson"));
  assert.equal(liveOplogFilePath(root, android), path.join(root, ".fleetest", "live-oplog", "android-emulator-5554.ndjson"));
  assert.equal(liveOplogDeviceKey(ios), "ios:AB12-CD/34");
  assert.equal(liveOplogDeviceKey(android), "android:emulator-5554");
});

test("udid / serial の無いデバイスは書かない", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  await file.append("ios:fallback", { platform: "ios", udid: null, serial: null }, row("a"));
  await file.append("android:x", { platform: "android", udid: null, serial: "" }, row("a"));
  assert.equal(fs.existsSync(path.join(root, ".fleetest")), false);
});

test("1行の形: device・platform・at・label・ok・error・app・step を古い順に追記する", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {}, () => new Date("2026-12-12T01:02:03.000Z"));
  const step = { kind: "tap", selector: "#login" };
  await file.append(ANDROID_ID, android, row("タップ: #login", { app: "com.example", step }));
  await file.append(ANDROID_ID, android, row("ホーム", { ok: false, error: "失敗" }));
  const lines = fs.readFileSync(liveOplogFilePath(root, android), "utf8").split("\n");
  assert.equal(lines.at(-1), "", "末尾は改行");
  const rows = lines.filter(Boolean).map((l) => JSON.parse(l));
  assert.deepEqual(rows[0], {
    device: "android:emulator-5554", platform: "android", at: "2026-12-12T01:02:03.000Z",
    label: "タップ: #login", ok: true, error: null, app: "com.example", step,
  });
  assert.deepEqual(Object.keys(rows[1]), ["device", "platform", "at", "label", "ok", "error", "app", "step"]);
  assert.equal(rows[1].ok, false);
  assert.equal(rows[1].error, "失敗");
  assert.equal(rows[1].step, null);
});

test("200行を超えたら古い行から捨てる・並行して足しても行が混ざらず順序が保たれる", async (t) => {
  const root = tempRoot(t);
  assert.equal(LIVE_OPLOG_MAX_LINES, 200);
  const file = new LiveOperationLogFile(root, () => {});
  const total = LIVE_OPLOG_MAX_LINES + 15;
  await Promise.all(Array.from({ length: total }, (_, i) => file.append(IOS_ID, ios, row(`op${i}`))));
  const rows = fs.readFileSync(liveOplogFilePath(root, ios), "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l));
  assert.equal(rows.length, LIVE_OPLOG_MAX_LINES);
  assert.equal(rows[0].label, "op15");
  assert.equal(rows.at(-1).label, `op${total - 1}`);
});

test("clear はそのデバイスのファイルだけ消す・無くても落ちない", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  await file.clear(IOS_ID);
  await file.append(IOS_ID, ios, row("a"));
  await file.append(ANDROID_ID, android, row("b"));
  await file.clear(IOS_ID);
  assert.equal(fs.existsSync(liveOplogFilePath(root, ios)), false);
  assert.equal(fs.existsSync(liveOplogFilePath(root, android)), true);
});

test("書けないときは例外を投げず onError へ流す", async (t) => {
  const root = tempRoot(t);
  fs.writeFileSync(path.join(root, ".fleetest"), "file"); // ディレクトリを作れない
  const errors = [];
  const file = new LiveOperationLogFile(root, (m) => errors.push(m));
  await file.append(IOS_ID, ios, row("a"));
  assert.equal(errors.length, 1);
  await file.append(IOS_ID, ios, row("b"));
  assert.equal(errors.length, 2, "1回の失敗で以後の書き込みを止めない");
});

test("前の実体が書いた行は、新しい実体の最初の1行で捨てる(画面の操作記録は開き直すと空から始まる)・同じ実体の中では足していく", async (t) => {
  const root = tempRoot(t);
  const before = new LiveOperationLogFile(root, () => {});
  await before.append(IOS_ID, ios, row("old"));
  const after = new LiveOperationLogFile(root, () => {});
  await after.append(IOS_ID, ios, row("new1"));
  await after.append(IOS_ID, ios, row("new2"));
  const labels = fs.readFileSync(liveOplogFilePath(root, ios), "utf8").trim().split("\n").map((l) => JSON.parse(l).label);
  assert.deepEqual(labels, ["new1", "new2"]);
});

const readLabels = (root, device) =>
  fs.readFileSync(liveOplogFilePath(root, device), "utf8").trim().split("\n").map((l) => JSON.parse(l).label);

test("同じ serial を別の画面のデバイスが使ったら(AVD の付け替え)、最初の1行で前のデバイスの行を捨てる", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  await file.append("android:Pixel_A", android, row("a1"));
  await file.append("android:Pixel_B", android, row("b1"));
  await file.append("android:Pixel_B", android, row("b2"));
  assert.deepEqual(readLabels(root, android), ["b1", "b2"]);
  assert.equal(file.keyFor("android:Pixel_A"), undefined, "前の持ち主の行はもうファイルに無い");
  assert.equal(file.keyFor("android:Pixel_B"), "android:emulator-5554");
});

test("clear は書いたときのファイルを消す(一覧から serial が消えた後でも)・書いていないデバイスは何もしない", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  await file.append(ANDROID_ID, android, row("a"));
  await file.clear("android:never-written");
  assert.equal(fs.existsSync(liveOplogFilePath(root, android)), true);
  await file.clear(ANDROID_ID); // 呼び手は serial を渡さない = 一覧の今の値に依らない
  assert.equal(fs.existsSync(liveOplogFilePath(root, android)), false);
  assert.equal(file.keyFor(ANDROID_ID), undefined);
});

test("resetAll は置き場の記録を全部消し、その後の行は新しいファイルとして書く", async (t) => {
  const root = tempRoot(t);
  const stale = path.join(root, ".fleetest", "live-oplog", "ios-OLD.ndjson");
  fs.mkdirSync(path.dirname(stale), { recursive: true });
  fs.writeFileSync(stale, "{}\n");
  const file = new LiveOperationLogFile(root, () => {});
  await file.append(IOS_ID, ios, row("before"));
  const reset = file.resetAll();
  const after = file.append(IOS_ID, ios, row("after")); // 消す処理が終わる前に足した行も消されない
  await Promise.all([reset, after]);
  assert.equal(fs.existsSync(stale), false);
  assert.deepEqual(readLabels(root, ios), ["after"]);
});

test("keyFor は書いた行のあるデバイスだけ鍵を返す(udid の無いデバイスは undefined = 依頼文を作れない)", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  await file.append("ios:fallback", { platform: "ios", udid: null, serial: null }, row("a"));
  assert.equal(file.keyFor("ios:fallback"), undefined);
  await file.append(IOS_ID, ios, row("a"));
  assert.equal(file.keyFor(IOS_ID), "ios:AB12-CD/34");
});

test("他の機械のデバイスは鍵とファイル名に機械を含める(Emulator の serial は機械ごとに重なる)", async (t) => {
  const root = tempRoot(t);
  const remote = { ...android, machine: "M1Ultra" };
  assert.equal(liveOplogDeviceKey(remote), "android:emulator-5554@M1Ultra");
  assert.equal(liveOplogFilePath(root, remote), path.join(root, ".fleetest", "live-oplog", "android-emulator-5554_M1Ultra.ndjson"));
  const file = new LiveOperationLogFile(root, () => {});
  await file.append(ANDROID_ID, android, row("local"));
  await file.append("android:M1Ultra/Pixel_A", remote, row("remote"));
  assert.deepEqual(readLabels(root, android), ["local"], "手元の記録は消えない");
  assert.deepEqual(readLabels(root, remote), ["remote"]);
});

test("resetAll はまだディスクに無い(最初の書き込みが列で待っている)ファイルも消す", async (t) => {
  const root = tempRoot(t);
  const file = new LiveOperationLogFile(root, () => {});
  const pending = file.append(IOS_ID, ios, row("pending")); // await せずに読み込みが来る
  await Promise.all([pending, file.resetAll()]);
  assert.equal(fs.existsSync(liveOplogFilePath(root, ios)), false);
});
