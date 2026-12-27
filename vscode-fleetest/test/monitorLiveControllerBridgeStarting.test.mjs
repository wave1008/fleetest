// monitorLiveController.ts の bridgeStarting(LiveBridgeAutoStarter が自動起動を進行中かどうか。
// 契約: Sources/fleetest/ApiLiveCommand.swift 冒頭)配線のソース走査。
// MonitorLiveController は vscode.ExtensionContext 等が要りスタブでは作れないため、
// monitorLiveControllerTracePoints.test.mjs と同じ方針で走査して守る:
//   ①applySnapshotResult は bridgeStarting 中の失敗を postActionError(エラー表示)へ回さないこと
//   ②runAction の action 失敗は bridgeStarting 中だけ中立の案内(live.bridgeStartingActionNotice)を
//     neutral:true で出し、撃ち直さないこと
//   ③postActionError(neutral) が neutral のときも connectionBannerShown を立てること
//     (serve 復帰[handleConnectionOk]で自動的に消えるようにするため)

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));

function codeOnly(source) {
  return source
    .split("\n")
    .filter((line) => !line.trim().startsWith("//") && !line.trim().startsWith("*") && !line.trim().startsWith("/*"))
    .join("\n");
}

function controllerSource() {
  return codeOnly(fs.readFileSync(path.join(root, "src/monitorLiveController.ts"), "utf8"));
}

function methodBody(source, methodStartNeedle, nextMethodNeedle) {
  const start = source.indexOf(methodStartNeedle);
  assert.notEqual(start, -1, `${methodStartNeedle} が見つからない`);
  const end = source.indexOf(nextMethodNeedle, start);
  assert.notEqual(end, -1, `${nextMethodNeedle} が見つからない(終端の切り出しに失敗)`);
  return source.slice(start, end);
}

test("applySnapshotResult: bridgeStarting 中の失敗は postActionError へ回さない", () => {
  const body = methodBody(
    controllerSource(),
    "private applySnapshotResult(result: LiveSnapshot | LiveErrorResult): void {",
    "private async fetchSnapshot(): Promise<void> {",
  );
  const notOkRange = body.indexOf("if (!result.ok) {");
  assert.notEqual(notOkRange, -1, "!result.ok の分岐が見当たらない");
  const notOkBody = body.slice(notOkRange, body.indexOf("this.handleConnectionOk();"));
  assert.match(notOkBody, /if \(result\.bridgeStarting\) \{\s*\n\s*return;/,
    "起動中の失敗はここで return し、postActionError を撃たないこと");
});

test("runAction: action の失敗は bridgeStarting のときだけ中立の案内(neutral:true)を出す", () => {
  const body = methodBody(
    controllerSource(),
    "private async runAction(",
    "private async runTapAtPoint(",
  );
  assert.match(
    body,
    /const neutralNotice = action\.bridgeStarting && !action\.deliveryUnknown;\s*\n(?:[^\n]*\n){0,3}\s*if \(neutralNotice\) \{\s*\n\s*this\.postActionError\(t\("live\.bridgeStartingActionNotice"\), true\)/,
    "action.bridgeStarting のときは live.bridgeStartingActionNotice を neutral:true で出すこと",
  );
  assert.match(body, /\} else \{\s*\n\s*this\.postActionError\(shownError\);/,
    "操作記録に行の立たない失敗は理由(マスクした入力は固定の文言 = shownError)を出すこと");
  // 操作記録に行が立つ失敗は、理由を行の DSL 列へ渡し(入力欄の下には出さない = ユーザー決定)、前の文言は消す
  assert.match(body, /\} else if \(options\?\.logLabel && !action\.deliveryUnknown\) \{\s*\n\s*this\.postActionError\(t\("live\.actionFailedSeeOplog"\)\);/,
    "行が立つ失敗は入力欄の下に1行の知らせだけを出すこと。届いたか分からない失敗は除く(案内の全文を出す)");
  assert.match(body, /const reason = neutralNotice \? undefined : shownError;\s*\n\s*this\.postOperationLog\(label, false, displayedDsl\(action\), loggedDeviceId, reason\);/,
    "行が立つ失敗は理由(shownError)を操作記録の行へ渡すこと");
});

test("postActionError: neutral のときも connectionBannerShown を立てる(serve 復帰で自動的に消えるように)", () => {
  const body = methodBody(
    controllerSource(),
    "private postActionError(message: string, neutral = false): void {",
    "private handleConnectionOk(",
  );
  assert.match(body, /this\.connectionBannerShown = neutral \|\| isConnectionClassMessage\(message\)/,
    "neutral のときも connectionBannerShown を立てること");
  assert.match(body, /neutral \? \{ neutral: true \} : \{\}/,
    "neutral:true は webview へ送る actionError メッセージにも載せること");
});

test("届いたか分からない操作の案内は、続く観測の失敗のバナーで上書きしない", () => {
  const src = controllerSource();
  const snap = methodBody(src, "private applySnapshotResult(", "private async fetchSnapshot(");
  assert.match(snap, /if \(!this\.deliveryUnknownBannerShown\) \{\s*\n\s*this\.postActionError\(result\.error\);/,
    "観測の失敗は deliveryUnknown の案内が出ている間は postActionError しないこと");
  const run = methodBody(src, "private async runAction(", "private async runTapAtPoint(");
  assert.match(run, /this\.deliveryUnknownBannerShown = action\.deliveryUnknown;/, "操作の失敗で印を立てる/解くこと");
  assert.match(run, /this\.connectionBannerShown = false;\s*\n\s*this\.deliveryUnknownBannerShown = false;/, "操作の成功で印を解くこと");
});

test("failPendingServeRequest: 時間切れ・自分で止めたのでない終了は「届いたか分からない」(案内付き)、自分で止めたときは言わない。結果が届いていればそれを使う", () => {
  const source = controllerSource();
  const body = methodBody(source, "private failPendingServeRequest(message: string, deliveryUnknown: boolean): void {", "private enqueueServeSend<");
  assert.match(body, /const action = pending\.action \?\? \(pending\.expectsAction/, "届いた actionResult を捨てない");
  assert.match(body, /error: deliveryUnknown \? message \+ t\("live\.deliveryUnknownHint"\) : message, bridgeStarting: false,\s*deliveryUnknown,/,
    "届いたか分からないときだけ案内を付ける(それ以外は接続系の文言のまま = 復帰で消える)");
  assert.match(source, /this\.failPendingServeRequest\(serveTimeoutMessage\(\), true\);/, "時間切れは届いたか分からない");
  assert.match(source, /this\.failPendingServeRequest\(serveClosedMessage\(\), !selfInitiated && !endedByItself\);/,
    "終了は、自分で止めたとき・断って自分で終わったとき以外すべて(応答前の終了も、命令を読んだ後に落ちたのと見分けられない)");
  assert.equal((source.match(/this\.failPendingServeRequest\(/g) ?? []).length, 2, "呼び手は時間切れと終了の2つ");
});
