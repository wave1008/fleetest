// デバイス切り替え(serve の再バインド)中に届いたコマンドを、新しい常駐プロセスが立つまで
// 待たせることのソース走査。
//
// 待たないと、利用者が**たった今選んだデバイス**に対して「ライブ操作の常駐プロセスが起動して
// いません。デバイスを選び直してください」が数秒だけ出て、その後そのまま画面が出る。旧 serve は
// SIGTERM を無視するので停止に最大2秒掛かり、デバイスを選んだ直後の snapshot は必ずこの窓に入る。
// 案内どおり選び直しても同じ再バインドなので同じ文言が出る = 対処のしようが無い誤報だった。
//
// MonitorLiveController は vscode.ExtensionContext 等が要りスタブでは作れないため、
// liveSnapshotCacheRebind.test.mjs と同じく host 側の配線を走査で守る。

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));

/** コメント行を落とす(理由書きに関数名が出るので、素で走査すると実装を消しても緑になる) */
function codeOnly(source) {
  return source
    .split("\n")
    .filter((line) => !line.trim().startsWith("//") && !line.trim().startsWith("*") && !line.trim().startsWith("/*"))
    .join("\n");
}

function controllerSource() {
  return codeOnly(fs.readFileSync(path.join(root, "src/monitorLiveController.ts"), "utf8"));
}

function body(source, marker) {
  const start = source.indexOf(marker);
  assert.notEqual(start, -1, `${marker} が見つからない`);
  const end = source.indexOf("\n  }", start);
  assert.notEqual(end, -1, `${marker} の本体末尾が見つからない`);
  return source.slice(start, end);
}

test("serve へ送る経路は再バインドの完了を待ってから不在を判定する", () => {
  const source = controllerSource();
  const fn = body(source, "private async sendServeCommandNow(");
  assert.match(
    fn,
    /await this\.awaitServeRebind\(\)[\s\S]*serveProcess/,
    "sendServeCommandNow は serveProcess を見る前に再バインドを待つこと",
  );
});

test("待つのは再バインド中だけ・上限を置く", () => {
  const source = controllerSource();
  const fn = body(source, "private awaitServeRebind(): Promise<void> {");
  assert.match(
    fn,
    /if \(!this\.serveRestartPending\) \{\s*return Promise\.resolve\(\);/,
    "再バインド中でなければ待たないこと(本当に居ないときは従来どおり即座に断る)",
  );
  assert.match(fn, /setTimeout\(wake, SERVE_REBIND_WAIT_MS\)/, "待ちに上限を置くこと");
  assert.match(fn, /this\.serveReadyWaiters\.push\(wake\)/, "再バインド完了で起こされること");
});

test("再バインドは起動の成否に関わらず待ち手を解放する", () => {
  const source = controllerSource();
  const fn = body(source, "private startServeAfterRefresh(): void {");
  assert.match(
    fn,
    /startServeProcess\(target\);\s*\}\s*this\.wakeServeReadyWaiters\(\);/,
    "起動の終端で待ち手を起こすこと(起動しなかった回を待たせ続けない)",
  );
});

// 旧 serve が無いとき startLatest は同期で走る。timer をその後ろで const 宣言すると
// 「Cannot access 'timer' before initialization」で投げ、serveRestartPending が true のまま残る
// (tsc は関数越しの TDZ を検出しない)。
test("再バインドの timer は同期で走る startLatest より前に宣言する", () => {
  const source = controllerSource();
  const fn = body(source, "private rebindServeProcess(");
  const declared = fn.search(/\b(let|const|var) timer\b/);
  const firstUse = fn.indexOf("clearTimeout(timer)");
  assert.notEqual(declared, -1, "timer の宣言が見つからない");
  assert.notEqual(firstUse, -1, "clearTimeout(timer) が見つからない");
  assert.ok(declared < firstUse, "timer は startLatest の定義より前に宣言すること");
});

// 控えた serial・port のまま起こすと、入れ替わった Emulator を操作する(Android の serve は台の本人確認を持たない)
test("serve の起動は再バインドも自動再起動も、宛先を取り直してから", () => {
  const source = controllerSource();
  assert.equal((source.match(/this\.startServeProcess\(/g) ?? []).length, 1, "起動の口は startServeAfterRefresh だけ");
  const start = body(source, "private startServeAfterRefresh(): void {");
  assert.match(start, /refreshServeTarget\(\)[\s\S]*this\.startServeProcess\(target\)/);
  assert.match(start, /if \(usable && /, "取り直せなかった回は起こさない");
  assert.match(body(source, "private rebindServeProcess("), /this\.startServeAfterRefresh\(\)/);
  assert.match(body(source, "private scheduleServeRestart(delayMs: number): void {"), /this\.startServeAfterRefresh\(/);
  assert.ok(!body(source, "private async sendServeCommandNow(").includes("startServeAfterRefresh("),
    "取り直しは呼び手の ensureServeProcess が済ませている(ここでも撃つと1操作で2回待つ)");
  const refresh = body(source, "private async refreshServeTarget(): Promise<boolean> {");
  assert.match(refresh, /await this\.queryLocalDevices\(\)[\s\S]*serveTargetFromList\(listed, id\)/);
});

test("取り直しの途中でパネルを開き直した再バインドも、起動する側に数える", () => {
  const source = controllerSource();
  assert.match(body(source, "private rebindServeProcess("),
    /this\.serveWantedEpoch = this\.serveStopEpoch;\s*if \(this\.serveRestartPending\) \{\s*return;/,
    "起動中で戻る前に進める(後ろだと、開き直した最初の操作が「起動していません」で失敗する)");
  assert.match(body(source, "private startServeAfterRefresh(): void {"),
    /usable && target && this\.serveWantedEpoch === this\.serveStopEpoch/, "閉じたパネルの裏では起こさない");
});

test("自動再起動: 起動する側に数え、生きている serve があれば起こさない。自分で終わった回は待たない", () => {
  const source = controllerSource();
  const restart = body(source, "private scheduleServeRestart(delayMs: number): void {");
  assert.match(restart, /&& !this\.serveProcess && !this\.serveRestartPending\) \{\s*this\.serveWantedEpoch = this\.serveStopEpoch;/);
  assert.match(restart, /\}, delayMs\);/);
  assert.match(source, /const endedByItself = code === 0 && !this\.wedgedServes\.has\(proc\);/);
  assert.match(source, /scheduleServeRestart\(endedByItself \? 0 : SERVE_RESTART_DELAY_MS\)/);
  assert.match(body(source, "private restartWedgedServe("), /this\.wedgedServes\.add\(proc\);/);
});

test("他の機械で別の台に替わった宛先へは、同じ serial のまま起こし直さない", () => {
  const source = controllerSource();
  assert.match(source, /if \(endedByItself && device\.machine !== undefined && [^)]*\) \{\s*this\.swappedRemote = \{ id: this\.selectedDeviceId, serial: device\.serial \};/);
  const refresh = body(source, "private async refreshServeTarget(): Promise<boolean> {");
  assert.match(refresh, /this\.swappedRemote\.serial === cached\.serial\) \{\s*return this\.failServeTarget\(/);
  assert.match(body(source, "private ensureServeProcess("), /if \(switched\) \{[^}]*this\.swappedRemote = undefined;/);
});

test("宛先が取れない理由: 二重の操作を勧めない・同じ取り直しを2回待たせない・起こし直しで忘れる・操作の失敗にも出す", () => {
  const source = controllerSource();
  assert.match(body(source, "private failServeTarget("), /if \(!this\.deliveryUnknownBannerShown\) \{\s*this\.postActionError\(message\);/);
  assert.match(source, /!\(switching && this\.serveTargetError !== undefined\)/);
  assert.match(body(source, "private rebindServeProcess("), /this\.serveTargetError = undefined;/);
  const refreshFirst = (source.match(/t\("live\.refreshFirst"\)/g) ?? []).length;
  assert.ok(refreshFirst > 0);
  assert.equal((source.match(/this\.serveTargetError \?\? t\("live\.refreshFirst"\)/g) ?? []).length, refreshFirst);
  assert.match(body(source, "private applySnapshotResult("), /this\.postActionError\(result\.error\);\s*this\.connectionBannerShown = true;/,
    "観測の失敗の理由は次に観測できたら消す");
});
