// run ボード(デバイスモニターの実行状況表示。DS-18)の DOM テスト。
// 実 HTML+実バンドルを jsdom で動かす方式は webviewSelectOnlyDevice.test.mjs と同じ
// (型検査の効かない postMessage 境界を実データで縛る)。

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { before, test } from "node:test";
import * as esbuild from "esbuild";
import { JSDOM } from "jsdom";

const require2 = createRequire(import.meta.url);

let panelHtml;
let webviewBundle;

before(async () => {
  const htmlBuild = await esbuild.build({
    entryPoints: [path.resolve("src/monitorHtml.ts")],
    bundle: true,
    platform: "node",
    format: "cjs",
    target: "node18",
    write: false,
    external: ["vscode"],
    logLevel: "silent",
  });
  const vscodeStub = { Uri: { joinPath: (_base, ...segs) => ({ path: `/${segs.join("/")}` }) } };
  const patchedRequire = (id) => (id === "vscode" ? vscodeStub : require2(id));
  const mod = { exports: {} };
  new Function("module", "exports", "require", htmlBuild.outputFiles[0].text)(mod, mod.exports, patchedRequire);
  const webviewStub = { asWebviewUri: (uri) => `https://localhost${uri.path}`, cspSource: "https://localhost" };
  panelHtml = mod.exports.renderHtml(webviewStub, { path: "" });

  const mainBuild = await esbuild.build({
    entryPoints: [path.resolve("src/webview/monitor/main.js")],
    bundle: true,
    platform: "browser",
    format: "iife",
    target: "es2022",
    write: false,
    logLevel: "silent",
  });
  webviewBundle = mainBuild.outputFiles[0].text;
});

/** window.close() を忘れると main.js/runBoard.js の setInterval が残ってプロセスが終わらない */
function createWebview() {
  const dom = new JSDOM(panelHtml, { runScripts: "outside-only", pretendToBeVisual: true, url: "https://localhost/" });
  const { window } = dom;
  const sent = [];
  let state;
  window.acquireVsCodeApi = () => ({
    postMessage: (message) => sent.push(message),
    setState: (next) => { state = next; },
    getState: () => state,
  });
  window.HTMLElement.prototype.scrollIntoView = () => {};
  // jsdom は canvas を持たない(getContext が null)。タコメーターの描画経路を通すため、何もしない 2D を返す
  window.HTMLCanvasElement.prototype.getContext = () => new Proxy({}, {
    get: (target, key) => key in target ? target[key]
      : key === "measureText" ? (text) => ({ width: 8 * String(text).length }) : () => {},
    set: (target, key, value) => {
      target[key] = value;
      if (key === "fillStyle") { (window.canvasFills ??= []).push(value); } // 描いた色(テーマの追従のテスト)
      return true;
    },
  });
  window.eval(webviewBundle);
  return { window, document: window.document, sent, getState: () => state };
}

function post(window, data) {
  window.dispatchEvent(new window.MessageEvent("message", { data }));
}

function click(window, el) {
  el.dispatchEvent(new window.MouseEvent("click", { bubbles: true, cancelable: true }));
}

/** 手元の1台。lane.key(udid)と揃えてある(runBoard.js の deviceIdForLane が突き合わせる)。 */
function sendLocalDevice(window) {
  post(window, {
    type: "devices",
    devices: [{ id: "ios:iPhone 17-01", name: "iPhone 17-01", platform: "ios", state: "connected",
                kind: "virtual", udid: "UDID-1", recording: false }],
  });
}

function monitorRunsMessage(overrides) {
  return {
    type: "monitorRuns", jobs: [],
    observed: true, services: [],
    runs: [{
      pid: 41233, runID: "run-1", mine: true, phase: "running", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
      project: "ec-mobile", profile: "ios-smoke",
      elapsedSeconds: 261, total: 12, done: 7, failed: 2, frozenDevices: 0, blankDevices: 0, textlessDevices: 0,
      lanes: [{ key: "UDID-1", name: "iPhone 17-01", platform: "ios", scenario: "05_検索",
                scenarioElapsedSeconds: 72 }],
    }],
    ...overrides,
  };
}

// **1行 = 1機械**(ユーザー決定 2026-09-30)。行の鍵は run の行が "run\0…"・run の無い機械が "idle\0…"。
const boardRows = (document) => [...document.querySelectorAll("#run-board-rows > .run-board-row")];
const idleRows = (document) => boardRows(document).filter((el) => el.dataset.rowKey.startsWith("idle\u0000"));
const runRows = (document) => boardRows(document).filter((el) => el.dataset.rowKey.startsWith("run\u0000"));
const badgeOf = (el) => el.querySelector(".run-board-row-summary .run-board-machine-badge").textContent;

// 「不明」と「空き」は混ぜない —— 記号だけだと ○ と ? の区別が形頼みなので語でも言い切る。
/** run の無い機械の行を「機械名 + 状態」で読む。 */
const machineRows = (document) => idleRows(document).map((el) =>
  badgeOf(el) + el.querySelector(".run-board-idle-machine-status").textContent);

/** その行のツリーに並ぶデバイスの名前。 */
const laneNames = (el) => [...el.querySelectorAll(".run-board-lane-name")].map((n) => n.textContent);

// 複数対象の run の対象と対象の間(親が次の run を用意している最中)を「空き」と言わない
test("準備中の段階: 機械の行に「空き」の代わりに段階とプロジェクト・プロファイルを出す。段階が無い機械は「空き」のまま", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1Ultra"] });
  const stage = (machine, name) => ({ machine, stage: name, project: "E2E-RN", profile: "ios-inapp-boost" });
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  post(window, monitorRunsMessage({ machine: "M1Max", runs: [], jobs: [] }));
  post(window, monitorRunsMessage({ machine: "M1Ultra", runs: [], jobs: [] }));
  assert.deepEqual(machineRows(document), ["local空き", "M1Max空き", "M1Ultra空き"], "段階が無ければ空き");
  post(window, monitorRunsMessage({ runs: [], jobs: [{ ...jobFixture(), preparing: [
    stage("M1Max", "sendingScenarios"), stage("M1Ultra", "waitingForRunner"), stage("local", "from-the-future")] }] }));
  assert.deepEqual(machineRows(document), [
    "local空き",
    "M1Maxシナリオを送信中(E2E-RN / ios-inapp-boost)",
    "M1Ultraランナーの順番待ち(E2E-RN / ios-inapp-boost)",
  ], "未知の段階は空きへ倒す");
  const status = idleRows(document)[1].querySelector(".run-board-idle-machine-status");
  assert.equal(status.className.includes("run-board-machine-state-idle"), true, "警告色にしない(グレーの空きと同じクラス)");
  // 段階が消えたら空きへ戻る
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  assert.deepEqual(machineRows(document), ["local空き", "M1Max空き", "M1Ultra空き"]);
});

// グラフの行の集合(hostMetricsMachines)から外れた機械(再起動中など)は実行状況からも外す。run のある機械は残す
test("機械の行はグラフの行の集合に揃え(外れた機械は出さない)、run のある機械は残し、並びは設定タブの順", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "remoteConfig", machineColors: [],
                 hosts: [{ machine: "M1Ultra", enabled: true }, { machine: "M1Max", enabled: true }, { machine: "M4Max", enabled: true }] });
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M4Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, monitorRunsMessage({ machine: "M1Ultra" }));
  post(window, monitorRunsMessage({ machine: "M4Max", runs: [], jobs: [] }));
  assert.deepEqual(boardRows(document).map(badgeOf), ["local", "M1Ultra", "M1Max", "M4Max"], "設定タブの順(グラフに居ない M1Ultra も run があるので出す)");
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—"], "グラフから外れた M4Max は出さない");
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M4Max"] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—", "M4Max空き"], "グラフに戻れば行も戻る");
});

test("グラフの行に居ない機械でも、ジョブが準備中の段階を知らせていれば行を出す(段階が消えたら外す)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: [] });
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  post(window, monitorRunsMessage({ machine: "M4Max", runs: [], jobs: [] }));
  assert.deepEqual(machineRows(document), ["local空き"], "グラフに居なければ段階が無い間は出さない");
  post(window, monitorRunsMessage({ runs: [], jobs: [{ ...jobFixture(), preparing: [
    { machine: "M4Max", stage: "sendingScenarios", project: "E2E-RN", profile: "ios-inapp-boost" }] }] }));
  assert.deepEqual(machineRows(document), ["local空き", "M4Maxシナリオを送信中(E2E-RN / ios-inapp-boost)"]);
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  assert.deepEqual(machineRows(document), ["local空き"]);
});

test("観測できなくなった機械(—)も、グラフの行から外れたら実行状況から外す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: false, services: [], runs: [] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—"]);
  post(window, { type: "hostMetricsMachines", machines: [] });
  assert.deepEqual(machineRows(document), ["local空き"]);
});

test("1行 = 1機械。run のある機械は同じ行に範囲と進捗、無い機械はバッジと状態だけ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1Ultra"] });
  post(window, { type: "profileInfo", project: "sut-ec-mobile", projects: ["sut-ec-mobile"],
                 profiles: ["local+remote"], current: "local+remote" });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });   // 手元 = 観測できて 0 本
  post(window, monitorRunsMessage({ machine: "M1Max" }));            // 実行中 → run の行になる
  // M1Ultra へは1行も送らない = 一度も聞いていない
  assert.deepEqual(boardRows(document).map(badgeOf), ["local", "M1Max", "M1Ultra"], "機械の順に1行ずつ");
  assert.deepEqual(machineRows(document), ["local空き", "M1Ultra—"], "空きは語・不明は「—」");
  const [runRow] = runRows(document);
  assert.equal(runRow.querySelector(".run-board-scope").textContent, "ec-mobile / ios-smoke",
    "run の範囲はマシン名の横に出す");
  assert.match(runRow.querySelector(".run-board-counts").textContent, /7\/12/, "進捗も同じ行");
  assert.equal(idleRows(document)[0].querySelector(".run-board-scope").textContent, "",
    "run の無い機械はバッジだけ(範囲は出さない)");
  const unknown = [...document.querySelectorAll(".run-board-machine-state-unknown")][0];
  assert.equal(unknown.getAttribute("data-hover-tip"), "実行状況を観測できていません", "ダッシュの意味はツールチップで言う");
  assert.equal(document.getElementById("run-board-machines"), null, "ヘッダの要約は置かない");
});

// 機械分担の run は機械ごとに行が分かれ、それぞれが自分の進捗を出す
test("機械分担の run は機械ごとの行になる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  const base = monitorRunsMessage().runs[0];
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [],
                 runs: [{ ...base, runGroup: "g-1", total: 10, done: 3, failed: 0 }] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [],
                 runs: [{ ...base, pid: 99, runID: "run-2", runGroup: "g-1", total: 8, done: 5, failed: 0 }] });
  assert.deepEqual(runRows(document).map((el) =>
    `${badgeOf(el)}:${el.querySelector(".run-board-counts").textContent}`), ["local:3/10", "M1Max:5/8"]);
});

// 供給(デバイスの用意)の間も run は走っているので、ボードに行を出す —— 出さないと
// 「テスト実行中なのに空き」に見える(2026-09-20 の実害。リモートでは供給が 15〜20 秒)。
test("準備中の run は本数でなく「準備中」を出し、進捗バーは隠す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "preparing", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 12, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  // **run の行に限って見る** —— run の無い機械の行も同じ作り(.run-board-row)なので、素の
  // querySelector では local の行を掴む
  const [runRow] = runRows(document);
  assert.equal(runRow.querySelector(".run-board-counts").textContent, "デバイスの準備を開始します");
  assert.equal(runRow.querySelector(".run-board-progress").style.display, "none");
  // その機械は「空き」の一覧から外れる
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  const idle = machineRows(document);
  assert.deepEqual(idle, ["local—"], "準備中でも M1Max は使用中(空きに出さない)");
});

// 準備中の端末ごとの供給の段階(台帳の supply。DS-18.1)。1つだけ出す(台数は出さない)
test("準備中の run は供給の段階を1つ出す(ランナーのビルドが最優先・端末はいちばん進んでいる段階)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const supply = [
    { name: "iPhone 17-01", platform: "ios", step: "booting" },
    { name: "iPhone 17-02", platform: "ios", step: "booting" },
    { name: "iPhone 17-03", platform: "ios", step: "bridge" },
  ];
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "preparing", requeued: 0, laneDropouts: 0, actions: 0, supply,
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 12, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  const [runRow] = runRows(document);
  assert.equal(runRow.querySelector(".run-board-counts").textContent,
    "ブリッジを起動中");
  assert.equal(runRow.querySelector(".run-board-progress").style.display, "none");

  // ランナーのビルド(端末に属さない行)→ 段階が進んで ready が増える
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "preparing", requeued: 0, laneDropouts: 0, actions: 0,
    supply: [{ name: "", platform: "ios", step: "runnerBuild" },
             { name: "iPhone 17-01", platform: "ios", step: "ready" },
             { name: "iPhone 17-02", platform: "ios", step: "installing" }],
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 20, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent,
    "ランナーをビルド中");
});

// シナリオのビルド中・Vision のコンパイル中は、供給の段階があってもその文言だけ
test("ビルド中・コンパイル中は供給の段階を添えない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  for (const [phase, expected] of [["building", "シナリオをビルド中"], ["compiling", "Vision コンパイル中"]]) {
    post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
      pid: 41233, runID: "run-1", mine: true, phase, requeued: 0, laneDropouts: 0, actions: 0,
      supply: [{ name: "iPhone 17-01", platform: "ios", step: "booting" }],
      project: "E2E-iOS", profile: "ios-inapp-boost",
      elapsedSeconds: 12, total: 0, done: 0, failed: 0, lanes: [],
    }] });
    assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent, expected, phase);
  }
});

// 供給の行が全部 ready で、まだ準備中 = 実行が始まる直前
test("供給の段階がすべて ready の準備中は「テストを開始しています」", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "preparing", requeued: 0, laneDropouts: 0, actions: 0,
    supply: [{ name: "iPhone 17-01", platform: "ios", step: "ready" }],
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 12, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent,
    "テストを開始しています");
});

// ブリッジがそろった後、シミュレータの設定を書き込んでいる間(まだ準備中)
test("設定を書き込んでいる端末が残る準備中は「デバイスを設定しています」", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "preparing", requeued: 0, laneDropouts: 0, actions: 0,
    supply: [{ name: "iPhone 17-01", platform: "ios", step: "ready" },
             { name: "iPhone 17-02", platform: "ios", step: "configuring" }],
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 12, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent,
    "デバイスを設定しています");
});

// 混在 run: 最初の Android レーンが合流して phase は running だが iOS の供給が続いている
test("running でも供給が続いていれば、進捗はそのままに準備中の文言を添える", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ runs: [{
    ...monitorRunsMessage().runs[0],
    supply: [{ name: "Pixel 9-01", platform: "android", step: "ready" },
             { name: "iPhone 17-01", platform: "ios", step: "bridge" }],
  }] }));
  const counts = runRows(document)[0].querySelector(".run-board-counts");
  assert.equal(counts.firstChild.textContent, "7/12");
  assert.equal(counts.querySelector(".run-board-counts-failed").textContent, "❌2");
  assert.equal(counts.querySelector(".run-board-counts-state"), null, "0 の種類は出さない");
  assert.equal(counts.querySelector(".run-board-counts-supply").textContent,
    "ブリッジを起動中");
  assert.notEqual(runRows(document)[0].querySelector(".run-board-progress").style.display, "none",
    "進捗バーは隠さない");
  // 供給が終われば添えた文言は消える
  post(window, monitorRunsMessage({ runs: [{
    ...monitorRunsMessage().runs[0],
    supply: [{ name: "Pixel 9-01", platform: "android", step: "ready" },
             { name: "iPhone 17-01", platform: "ios", step: "ready" }],
  }] }));
  assert.equal(runRows(document)[0].querySelector(".run-board-counts-supply"), null);
});

// 最初のシナリオの前の compile-ocr の待ち(RunProgressState.ocrCompileWaitBegan)。進捗も残りもまだ意味を持たない
test("Vision のコンパイル待ちの run は「Vision コンパイル中」を出し、進捗バーは隠す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "compiling", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 30, total: 4, done: 0, failed: 0, lanes: [],
  }] });
  const [runRow] = runRows(document);
  assert.equal(runRow.querySelector(".run-board-counts").textContent, "Vision コンパイル中");
  assert.equal(runRow.querySelector(".run-board-progress").style.display, "none");
});

test("動画の切り出し中は本数の右に「動画を編集中 n/m」を出し、本数と進捗バーはそのまま", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "running", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "E2E-iOS", profile: "ios-inapp-boost", elapsedSeconds: 171, total: 48, done: 48, failed: 0, lanes: [],
    videoClips: { done: 12, total: 48 },
  }] });
  const [runRow] = runRows(document);
  assert.equal(runRow.querySelector(".run-board-counts").textContent, "48/48");
  assert.notEqual(runRow.querySelector(".run-board-progress").style.display, "none");
  // 経過は左右の列の間の独立した列・切り出しの進みは本数の右(経過の幅を変えない)
  assert.match(runRow.querySelector(".run-board-time").textContent, /^2:5\d$/);
  const time = runRow.querySelector(".run-board-col-time");
  assert.ok(time.previousElementSibling.classList.contains("run-board-col-left"), "経過の列はツリーの列の右");
  assert.ok(time.nextElementSibling.classList.contains("run-board-col-right"), "経過の列はステータスの列の左");
  assert.equal(runRow.querySelector(".run-board-col-right .run-board-time"), null, "経過はステータスの列に入れない");
  assert.equal(runRow.querySelector(".run-board-remaining").textContent, "動画を編集中 12/48");
  assert.notEqual(runRow.querySelector(".run-board-remaining").style.display, "none");
});

test("再実行 ⟳n とレーン離脱には説明のツールチップが付き、0 に戻れば外れる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const run = (requeued, laneDropouts) => ({
    pid: 41233, runID: "run-1", mine: true, phase: "running", requeued, laneDropouts, actions: 0, supply: [],
    project: "E2E-iOS", profile: "ios-inapp-boost", elapsedSeconds: 30, total: 4, done: 1, failed: 0, lanes: [],
  });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [run(1, 2)] });
  let notesEl = runRows(document)[0].querySelector(".run-board-notes");
  assert.equal(notesEl.textContent, "⟳1  レーン離脱 2");
  const tip = notesEl.getAttribute("data-hover-tip");
  assert.match(tip, /^再実行 1 件: /);
  assert.match(tip, /\nデバイスが途中で実行から外れた回数/);

  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [run(0, 0)] });
  notesEl = runRows(document)[0].querySelector(".run-board-notes");
  assert.equal(notesEl.getAttribute("data-hover-tip"), null);
});

test("失敗があるときだけ ❌失敗数 を足し、無ければ本数だけ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const base = { pid: 41233, runID: "run-1", mine: true, phase: "running", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "E2E-iOS", profile: "ios-inapp-boost", elapsedSeconds: 30, lanes: [] };
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [{ ...base, total: 54, done: 54, failed: 2 }] });
  assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent, "54/54❌2");
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [{ ...base, total: 54, done: 10, failed: 0 }] });
  assert.equal(runRows(document)[0].querySelector(".run-board-counts").textContent, "10/54");
});

test("進捗バーに塗り幅を設定する", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage());   // 7/12
  assert.equal(document.querySelector(".run-board-progress-bar").style.width, `${(7 / 12) * 100}%`);
});

// 塗りは <span> なので、display: block を外すと inline に戻って width が1ピクセルも効かない
// (枠だけ出て塗りが見えない = 2026-09-20 の実害)。**jsdom は CSS を読み込まない**ので
// getComputedStyle では捕まえられず、宣言そのものをテキストで押さえる。
test("進捗バーの塗りは display: block を持つ(span の inline では width が効かない)", () => {
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  const start = css.indexOf(".run-board-progress-bar {");
  assert.notEqual(start, -1, ".run-board-progress-bar の宣言が見つからない");
  const declarations = css.slice(start, css.indexOf("}", start));
  assert.match(declarations, /display:\s*block/);
});

// 走っていない機械の行は run 行と混ぜて機械の順に並べるので、列は min-width で揃える。
// 行の高さは固定する —— 和文の「空き」と記号の「—」は既定の行高が違い、揃えないと上下に揺れる。
// **jsdom は CSS を読み込まない**ので宣言そのものをテキストで押さえる(進捗バーと同じ理由)。
// 中身で行の高さが変わると、レーンが増減したように見える(2026-09-20 の実害:
// 「0:08(中央 0:08)」が3行に折れた)。**jsdom は CSS を読まない**のでテキストで押さえる。
test("レーン行は高さを固定し、経過は折り返さない", () => {
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  const lane = css.slice(css.indexOf(".run-board-lane {"));
  assert.match(lane.slice(0, lane.indexOf("}")), /line-height:\s*18px/);
  const elapsed = css.slice(css.indexOf(".run-board-lane-elapsed {"));
  const decl = elapsed.slice(0, elapsed.indexOf("}"));
  assert.match(decl, /white-space:\s*nowrap/, "折り返すと行が伸びる");
  assert.doesNotMatch(decl, /\n\s*width:/, "固定幅だと中央値つきの表示が入らない");
});

// run の無い機械の行も run の行と**同じ作り**(.run-board-row)を使うので、行の高さも
// インデントも共有の宣言が効く。
test("run の無い機械の行も run の行と同じ作りで、デバイスは機械の1段下に並ぶ", () => {
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  const summary = css.slice(css.indexOf("\n.run-board-row-summary {"));   // 行頭で探す(子孫セレクタに当てない)
  assert.match(summary.slice(0, summary.indexOf("}")), /line-height:\s*20px/,
    "語と — で行の高さが変わらないよう固定する(run の行と共有)");
  assert.equal(css.includes(".run-board-idle-machine {"), false, "専用の行の作りは残さない");
  assert.equal(css.includes(".run-board-row-scope"), false, "根の行は置かない");
  // 2段(機械 → デバイス)。デバイスの名前は機械の行のバッジと同じ位置から始まる
  const lane = css.slice(css.indexOf(".run-board-lane > .run-board-col-left {"));
  assert.match(lane.slice(0, lane.indexOf("}")), /padding-left:\s*40px/);
});

// 機械の並びは常に同じ(local → 登録簿の順)。run が始まると行の種類は変わるが**位置は動かない**
// —— 動くと目が追えない(2026-09-20 の指摘: M1Max の run が local の上に来ていた)。
test("並びは常に機械の順で、run が始まっても位置が動かない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1Ultra"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });                 // local = 空き
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Ultra", observed: true, services: [], runs: [] });
  const label = () => boardRows(document).map((el) =>
    `${badgeOf(el)}:${el.dataset.rowKey.startsWith("run") ? "run" : "空き"}`);
  assert.deepEqual(label(), ["local:空き", "M1Max:空き", "M1Ultra:空き"]);

  post(window, monitorRunsMessage({ machine: "M1Max" }));   // 真ん中の機械で run が始まる
  assert.deepEqual(label(), ["local:空き", "M1Max:run", "M1Ultra:空き"],
    "run の始まった機械は同じ位置のまま run の行になる");
});

test("ヘッダ行はどこを押しても開閉する(三角だけが当たり判定ではない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const header = document.getElementById("run-board-header");
  const toggle = document.getElementById("run-board-toggle");
  assert.equal(toggle.dataset.expanded, "true");
  click(window, document.getElementById("run-board-title"));   // タイトルを押す
  assert.equal(toggle.dataset.expanded, "false", "ヘッダのどの子を押しても畳む");
  click(window, header);
  assert.equal(toggle.dataset.expanded, "true");
});

test("run 0本でもヘッダは残り、件数は出さない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  assert.equal(document.getElementById("run-board-title").textContent, "実行状況");
});

test("monitorRuns を受けると行が増える。行クリックでラインビューの台を選択する", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendLocalDevice(window);
  post(window, monitorRunsMessage());

  assert.equal(document.getElementById("run-board-title").textContent, "実行状況", "件数は出さない");
  const summary = document.querySelector(".run-board-row-summary");
  assert.ok(summary, "run 1件ぶんの行ができる");
  assert.match(summary.querySelector(".run-board-scope").textContent, /ec-mobile \/ ios-smoke/);
  assert.match(summary.querySelector(".run-board-counts").textContent, /7\/12/);

  click(window, summary);
  assert.equal(document.querySelectorAll("#grid .tile.selected").length, 1,
    "run の行クリックで、その run が使っている台をラインビューで選択する");
});

// 「開ける行だ」と分かることが目的なので、状態は文字ではなく aria-expanded / data-expanded で持つ
// (字を差し替える形は細くて気づかれなかった)。CSS はこの data 属性で三角を回す。
test("展開トグルは状態を属性で持ち、文字は回るだけ(開けると分かる形)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage());
  const chevron = document.querySelector(".run-board-chevron");
  assert.equal(chevron.textContent, "▶");
  assert.equal(chevron.getAttribute("aria-expanded"), "false", "run のある行も既定は閉じた状態");
  assert.equal(chevron.dataset.expanded, "false");
  assert.match(chevron.getAttribute("aria-label"), /開く/);
  assert.equal(chevron.title, "", "ツールチップは出さない(名前は aria-label だけ)");
  assert.equal(chevron.dataset.hoverTip, undefined);
  click(window, chevron);
  assert.equal(chevron.textContent, "▶", "文字は展開しても差し替えない");
  assert.equal(chevron.getAttribute("aria-expanded"), "true");
  assert.equal(chevron.dataset.expanded, "true", "向きは CSS の回転で表すので data 属性が要る");
  assert.match(chevron.getAttribute("aria-label"), /閉じる/);
  assert.equal(chevron.title, "");
});

test("ヘッダの開閉も文字は回るだけ(行の chevron と同じ規律)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const toggle = document.getElementById("run-board-toggle");
  assert.equal(toggle.textContent, "▶");
  assert.equal(toggle.dataset.expanded, "true", "初期は開いている");
  click(window, toggle);
  assert.equal(toggle.textContent, "▶", "文字は差し替えない");
  assert.equal(toggle.dataset.expanded, "false");
  assert.equal(toggle.getAttribute("aria-expanded"), "false");
});

// デバイスの行の左にはデバイスのアイコンを置き、**色はプラットフォームのバッジと同じ**にする
// (ユーザー決定 2026-09-22)。platform を持たないデバイスには色を付けない(知らないものを
// iOS にも Android にも見せない)
test("台の行にはプラットフォームの色のデバイスアイコンが付く", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, {
    type: "devices",
    devices: [
      { id: "ios:iPhone 17-01", name: "iPhone 17-01", platform: "ios", state: "connected",
        kind: "virtual", udid: "UDID-1", recording: false },
      { id: "android:Pixel-01", name: "Pixel-01", platform: "android", state: "connected",
        kind: "virtual", serial: "SER-1", recording: false },
    ],
  });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  const icons = [...document.querySelectorAll(".run-board-lane")].map((el) => {
    const icon = el.querySelector(".run-board-lane-icon");
    return `${el.querySelector(".run-board-lane-name").textContent}:${icon.getAttribute("class")}`;
  });
  assert.deepEqual(icons, [
    "iPhone 17-01:run-board-lane-icon run-board-lane-icon-ios",
    "Pixel-01:run-board-lane-icon run-board-lane-icon-android",
  ]);
  // アイコンは名前の**左**(左カラムの先頭)に置く
  const first = document.querySelector(".run-board-lane .run-board-col-left");
  assert.equal(first.firstChild.getAttribute("class").includes("run-board-lane-icon"), true);
  // 色はバッジと同じ値(jsdom は CSS を読まないので宣言で押さえる)
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  for (const [platform, color] of [["ios", "#29b6f6"], ["android", "#3ddc84"]]) {
    const icon = css.slice(css.indexOf(`.run-board-lane-icon-${platform} {`));
    const badge = css.slice(css.indexOf(`.platform-badge-${platform}.selected {`));
    assert.match(icon.slice(0, icon.indexOf("}")), new RegExp(`color:\\s*${color}`), platform);
    assert.match(badge.slice(0, badge.indexOf("}")), new RegExp(`--platform-badge-bg:\\s*${color}`), platform);
  }
});

// デバイスの行は**押しても何も起きない**(ユーザー決定 2026-09-22)—— 実行状況を読む場所であって、
// ラインビューの選択を動かす口ではない
test("台の行を押してもラインビューの選択は動かない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, {
    type: "devices",
    devices: [
      { id: "ios:iPhone 17-01", name: "iPhone 17-01", platform: "ios", state: "connected",
        kind: "virtual", udid: "UDID-1", recording: false },
      { id: "ios:iPhone 17-02", name: "iPhone 17-02", platform: "ios", state: "connected",
        kind: "virtual", udid: "UDID-2", recording: false },
    ],
  });
  post(window, monitorRunsMessage());
  const laneEl = document.querySelector(".run-board-lane");
  assert.ok(laneEl, "展開するとレーン行が見える");
  const selected = () => [...document.querySelectorAll("#grid .tile.selected")]
    .map((el) => el.querySelector(".tile-name").textContent.trim());
  const before = selected();
  click(window, laneEl);
  assert.deepEqual(selected(), before, "押す前と同じ(選択を動かさない)");
  // CSS でも押せる面に見せない(jsdom は CSS を読まないので宣言そのものをテキストで押さえる)
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  const lane = css.slice(css.indexOf(".run-board-lane {"));
  assert.doesNotMatch(lane.slice(0, lane.indexOf("}")), /cursor:\s*pointer/);
  assert.equal(css.includes(".run-board-lane:hover {"), false, "hover の地色も付けない");
});

test("observed:false は run を消さず「不明」に倒す(run の行から外れる)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ machine: "M1Max" }));
  assert.equal(runRows(document).length, 1);
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: false, services: [], runs: [] });
  assert.equal(runRows(document).length, 0,
    "観測できなくなった機械の run は run の行に出さない(不明を実行中に混ぜない)");
});

test("runBoardReset は控えを丸ごと畳む(モニター再起動と同じ寿命)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage());
  assert.equal(runRows(document).length, 1);
  post(window, { type: "runBoardReset" });
  assert.equal(runRows(document).length, 0);
});

test("runBoardCollapsed は開閉トグルの状態を復元し、再送はしない", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  const board = document.getElementById("run-board");
  assert.equal(board.dataset.collapsed, "false");
  post(window, { type: "runBoardCollapsed", value: true });
  assert.equal(board.dataset.collapsed, "true");
  assert.equal(sent.filter((m) => m.type === "setRunBoardCollapsed").length, 0,
    "host からの復元値の反映では setRunBoardCollapsed を送り返さない");

  click(window, document.getElementById("run-board-toggle"));
  assert.equal(board.dataset.collapsed, "false", "ボタン操作でトグルする");
  assert.deepStrictEqual(
    JSON.parse(JSON.stringify(sent.filter((m) => m.type === "setRunBoardCollapsed"))),
    [{ type: "setRunBoardCollapsed", value: false }],
    "利用者の操作は host へ伝えて永続化させる",
  );
});

test("待機中のレーン(scenario 省略)は「⏹ 待機」と経過「—」を出す(レーンごとの残り本数は持たない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({
    runs: [{
      ...monitorRunsMessage().runs[0],
      lanes: [{ key: "UDID-1", name: "iPhone 17-03", platform: "ios" }],
    }],
  }));
  const laneEl = document.querySelector(".run-board-lane");
  assert.match(laneEl.querySelector(".run-board-lane-scenario").textContent, /待機/);
  assert.equal(laneEl.querySelector(".run-board-lane-elapsed").textContent, "—");
});

test("他人の run(mine:false)は issuer を出す。自分の run では出さない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({
    runs: [{ ...monitorRunsMessage().runs[0], mine: false, issuer: "alice@air" }],
  }));
  const issuerEl = document.querySelector(".run-board-issuer");
  assert.notEqual(issuerEl.style.display, "none");
  assert.match(issuerEl.textContent, /alice@air/);

  post(window, { type: "runBoardReset" });
  post(window, monitorRunsMessage());
  const issuerElAfter = document.querySelector(".run-board-issuer");
  assert.equal(issuerElAfter.style.display, "none", "自分の run では issuer 行を出さない");
});

// ---- デバイスのツリー(ユーザー決定 2026-09-22: 実行状態に関わらず出す) ----

/** 機械ごとのデバイス。machine 省略 = 手元(MonitorDevice の規約)。 */
function sendDevices(window, devices) {
  post(window, {
    type: "devices",
    devices: devices.map((d) => ({
      id: `ios:${d.name}`, name: d.name, platform: "ios", state: "connected",
      kind: "virtual", recording: false, ...d,
    })),
  });
}

// run が1本も走っていなくても、認識したデバイスは機械の行のツリーに出す(出さないと「何も無い」
// ボードになり、フリートに何が居るのかがここから分からない)。
test("run が無い機械の行にも台がツリーで並ぶ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  sendDevices(window, [
    { name: "iPhone 17 Pro-01", udid: "U-L1" },
    { name: "iPhone 17 Pro-02", udid: "U-L2" },
    { name: "iPhone 17 Pro-01", id: "ios:M1Max-01", udid: "U-M1", machine: "M1Max" },
  ]);
  const machines = idleRows(document);
  assert.deepEqual(machines.map(badgeOf), ["local", "M1Max"]);
  assert.deepEqual(laneNames(machines[0]), ["iPhone 17 Pro-01", "iPhone 17 Pro-02"], "手元の台");
  assert.deepEqual(laneNames(machines[1]), ["iPhone 17 Pro-01"], "その機械の台だけ");
});

// run 中でも「その機械のデバイス」を全部出す(ユーザー決定)。run が使っていないデバイスも見える。
test("run の行にも機械の全台が並び、run が使う台にだけシナリオが添う", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevices(window, [
    { name: "iPhone 17-01", udid: "UDID-1" },   // monitorRunsMessage のレーンと同じ鍵
    { name: "iPhone 17-02", udid: "UDID-2" },   // run に出ていないデバイス
  ]);
  post(window, monitorRunsMessage());
  const row = runRows(document)[0];
  assert.deepEqual(laneNames(row), ["iPhone 17-01", "iPhone 17-02"], "run に出ていない台も並ぶ");
  const scenarios = [...row.querySelectorAll(".run-board-lane-scenario")].map((el) => el.textContent);
  assert.deepEqual(scenarios, ["▶ 05_検索", ""], "run が使っている台にだけシナリオを添える");
});

// タイルが消えたデバイス(観測窓の外)でも run の事実は残す —— レーンの側にしか無いデバイスを落とすと、
// 走っているのにツリーから消える
test("レーンにしか無い台も run の行に残る", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevices(window, [{ name: "iPhone 17-02", udid: "UDID-2" }]);   // レーンのデバイスは居ない
  post(window, monitorRunsMessage());
  const row = runRows(document)[0];
  assert.deepEqual(laneNames(row), ["iPhone 17-02", "iPhone 17-01"], "台の一覧のあとにレーンだけの台");
});

// 「起動中のデバイス」(設定 fleetest.monitorDeviceFilter)はタイル側だけの表示フィルタ ——
// ツリーにも効かせると、**ビルド中の run の下からデバイスが丸ごと消える**(供給前なのでどのデバイスも
// まだ起動していない)。ユーザー指摘 2026-09-22 / DS-18.5。
test("「起動中のデバイス」で絞っていてもツリーの台は消えない(消えるのはタイルだけ)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, {
    type: "devices",
    filter: "running",
    devices: [
      { id: "ios:iPhone 17-01", name: "iPhone 17-01", platform: "ios", state: "offline",
        kind: "virtual", udid: "UDID-1", recording: false },
      { id: "ios:iPhone 17-02", name: "iPhone 17-02", platform: "ios", state: "connected",
        kind: "virtual", udid: "UDID-2", recording: false },
    ],
  });
  // ビルド中 = レーンがまだ1本も無い。デバイスの一覧だけがツリーの供給源になる
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [{
    pid: 41233, runID: "run-1", mine: true, phase: "building", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "E2E-CMP", profile: "ios-inapp-boost",
    elapsedSeconds: 8, total: 0, done: 0, failed: 0, lanes: [],
  }] });
  const row = runRows(document)[0];
  assert.equal(row.querySelector(".run-board-counts").textContent, "シナリオをビルド中");
  assert.deepEqual(laneNames(row), ["iPhone 17-01", "iPhone 17-02"],
    "停止中の台もツリーには出す(run の下から台を消さない)");
  assert.deepEqual([...document.querySelectorAll("#grid .tile .tile-name")].map((el) => el.textContent),
    ["iPhone 17-02"], "タイルは従来どおり起動中だけ");
});

// 上と対: 機械の行(run 無し)のツリーも同じ規律 —— 全台停止中の機械が「デバイスが1枚も無い」に
// 見えると、フリートに何が居るのかがここから分からない
test("run が無い機械の枝でも、停止中の台がツリーに並ぶ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, {
    type: "devices",
    filter: "running",
    devices: [{ id: "ios:iPhone 17-01", name: "iPhone 17-01", platform: "ios", state: "offline",
                kind: "virtual", udid: "UDID-1", recording: false }],
  });
  assert.deepEqual(laneNames(idleRows(document)[0]), ["iPhone 17-01"]);
});

// 既定は **run のある行が開き・run の無い行が閉じ**(ユーザー決定 2026-09-30 の図)。
// 三角を押した「その場で」開閉する —— 次の監視サイクル(約2秒)を待つ作りにすると、
// 押してから開くまでの遅れが目に見える(ユーザー指摘 2026-09-22)。
test("run の無い機械の行は既定で閉じ、三角でその場で開閉できる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  sendDevices(window, [{ name: "iPhone 17 Pro-01", udid: "U-L1" }]);
  const row = () => idleRows(document)[0];
  assert.equal(row().classList.contains("run-board-row-expanded"), false, "run の無い行の既定は閉じた状態");
  assert.deepEqual(laneNames(row()), ["iPhone 17 Pro-01"], "閉じていても子は持つ(CSS で隠す)");

  click(window, row().querySelector(".run-board-chevron"));
  assert.equal(row().classList.contains("run-board-row-expanded"), true, "押した直後に開く");
  assert.equal(row().querySelector(".run-board-chevron").dataset.expanded, "true");
  // 次の監視サイクルが来ても利用者の開閉を保つ
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  assert.equal(row().classList.contains("run-board-row-expanded"), true, "描き直しでも開いたまま");

  click(window, row().querySelector(".run-board-chevron"));
  assert.equal(row().classList.contains("run-board-row-expanded"), false, "押した直後に閉じる");
});

// 「全て展開を維持」が OFF の間は、利用者が開かない限りどの行も開かない(ユーザー決定 2026-10-01)。
// 開閉の記録は機械ごと —— 行の鍵(pid・run の有無)で引くと、次の run や 空き⇔実行中 の
// 切り替わりで記録を失い、行が勝手に開閉する。
const expandedMachines = (document) => boardRows(document)
  .filter((el) => el.classList.contains("run-board-row-expanded")).map(badgeOf);

function runOn(machine, pid) {
  return { type: "monitorRuns", jobs: [], machine, observed: true, services: [],
           runs: [{ ...monitorRunsMessage().runs[0], machine, pid, runID: `run-${pid}` }] };
}

function twoMachines(window) {
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  sendDevices(window, [
    { name: "iPhone 17-01", udid: "UDID-1" },
    { name: "iPhone 17 Pro-01", id: "ios:M1Max-01", udid: "U-M1", machine: "M1Max" },
  ]);
}

test("展開維持 OFF では run が始まっても行は開かない(空き → 実行中 → 次の run)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  twoMachines(window);
  assert.deepEqual(expandedMachines(document), []);
  post(window, runOn(undefined, 100));
  post(window, runOn("M1Max", 200));
  assert.equal(runRows(document).length, 2);
  assert.deepEqual(expandedMachines(document), [], "run が始まっても開かない");
  post(window, runOn("M1Max", 201));
  assert.deepEqual(expandedMachines(document), [], "次の run(別の pid)でも開かない");
});

test("開いた機械は次の run・空きに戻っても開いたまま、他の機械は閉じたまま", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  twoMachines(window);
  click(window, idleRows(document)[1].querySelector(".run-board-chevron"));
  assert.deepEqual(expandedMachines(document), ["M1Max"]);
  post(window, runOn("M1Max", 200));
  assert.deepEqual(expandedMachines(document), ["M1Max"], "空き → 実行中");
  post(window, runOn("M1Max", 201));
  assert.deepEqual(expandedMachines(document), ["M1Max"], "次の run");
  click(window, runRows(document)[0].querySelector(".run-board-chevron"));
  assert.deepEqual(expandedMachines(document), [], "run の行で閉じる");
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  assert.deepEqual(expandedMachines(document), [], "実行中 → 空き でも閉じたまま");
});

test("展開維持 ON は全行を開き、あとから始まった run も開く。OFF に戻すと全部閉じる", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  twoMachines(window);
  const button = document.getElementById("run-board-expand-all");
  click(window, button);
  assert.deepEqual(sent.filter((m) => m.type === "setRunBoardExpandAll").map((m) => m.value), [true]);
  assert.deepEqual(expandedMachines(document), ["local", "M1Max"]);
  post(window, runOn("M1Max", 200));
  assert.deepEqual(expandedMachines(document), ["local", "M1Max"], "あとから始まった run も開く");
  click(window, button);
  assert.deepEqual(expandedMachines(document), [], "OFF で全部閉じる");
  post(window, runOn("M1Max", 201));
  assert.deepEqual(expandedMachines(document), [], "OFF のあとの run も開かない");
});

test("展開維持 ON のまま1行を閉じるとモードを抜け、他の行は開いたまま", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  twoMachines(window);
  post(window, { type: "runBoardExpandAll", value: true });
  assert.deepEqual(expandedMachines(document), ["local", "M1Max"]);
  click(window, idleRows(document)[0].querySelector(".run-board-chevron"));
  assert.deepEqual(sent.filter((m) => m.type === "setRunBoardExpandAll").map((m) => m.value), [false]);
  assert.deepEqual(expandedMachines(document), ["M1Max"]);
  assert.equal(document.getElementById("run-board-expand-all").getAttribute("aria-pressed"), "false");
});

// 準備中の控えは runID を持たず、走り出すと同じ pid の控えが runID 入りに上書きされる。
test("準備中に開いた run の行は、走り出して runID が付いても開いたまま", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevices(window, [{ name: "iPhone 17 Pro-01", udid: "U-L1" }]);
  const run = (fields) => ({ type: "monitorRuns", jobs: [], observed: true, services: [], runs: [Object.assign({
    pid: 41233, mine: true, requeued: 0, laneDropouts: 0, actions: 0, supply: [], project: "E2E-iOS", profile: "ios-inapp-boost",
    elapsedSeconds: 3, total: 0, done: 0, failed: 0, lanes: [],
  }, fields)] });
  post(window, run({ phase: "preparing" }));
  const row = () => runRows(document)[0];
  assert.equal(row().classList.contains("run-board-row-expanded"), false);
  click(window, row().querySelector(".run-board-chevron"));
  assert.equal(row().classList.contains("run-board-row-expanded"), true);

  post(window, run({ phase: "running", runID: "run-1", runGroup: "group-1", total: 4, done: 1 }));
  assert.equal(runRows(document).length, 1);
  assert.equal(row().classList.contains("run-board-row-expanded"), true, "走り出しても開いたまま");
});

// 「マシン有効」を off にした機械はディスパッチの対象外なので、ボードからも外す
// (ユーザー決定 2026-09-22)—— 「空き」と並べると使える機械に見える。
test("無効にした機械は行を出さない(有効に戻すとその場で戻る)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1mini"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—", "M1mini—"], "前提: 3機とも出る");

  post(window, { type: "remoteConfig", machineColors: [],
                 hosts: [{ machine: "M1Max", enabled: true }, { machine: "M1mini", enabled: false }] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—"], "無効にした機械は出さない");

  post(window, { type: "remoteConfig", machineColors: [],
                 hosts: [{ machine: "M1Max", enabled: true }, { machine: "M1mini", enabled: true }] });
  assert.deepEqual(machineRows(document), ["local空き", "M1Max—", "M1mini—"], "有効に戻すとその場で戻る");
});

// ---- 2カラム(ユーザー決定 2026-09-22: 左 = ツリー・右 = ステータス) ----
// jsdom は寸法を持たないので、境目の幅の計算は clientWidth を差し替えて見る。

/** 行の幅を与える(content = 416 - 左右 padding 8×2 = 400)。 */
function giveWidth(document, width = 416) {
  Object.defineProperty(document.getElementById("run-board-rows"), "clientWidth",
    { value: width, configurable: true });
}
const leftWidth = (document) => document.getElementById("run-board").style.getPropertyValue("--rb-left");
const colText = (el, side) => el.querySelector(`.run-board-col-${side}`).textContent;

test("ステータスは右カラム・名前は左カラムに入る", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendLocalDevice(window);
  post(window, monitorRunsMessage());
  const summary = runRows(document)[0].querySelector(".run-board-row-summary");
  assert.match(colText(summary, "left"), /^▶local ?ec-mobile \/ ios-smoke ?\(1\)$/, "左 = 機械と run の範囲と実行中のデバイス数");
  assert.match(colText(summary, "right"), /7\/12/, "右 = 進捗");
  assert.equal(colText(summary, "time"), "4:21", "経過は左右の間の独立した列");
  assert.doesNotMatch(colText(summary, "right"), /4:21/, "経過はステータスの列に入れない");
  const lane = document.querySelector(".run-board-lane");
  assert.equal(colText(lane, "left"), "iPhone 17-01", "左 = 台の名前だけ");
  assert.equal(colText(lane, "time"), "", "デバイスの行も経過の列の箱を持つ(右の列の左端を揃える)");
  assert.match(colText(lane, "right"), /05_検索/, "右 = 実行中のシナリオ");
});

test("run の無い機械の行も同じ2カラム(名前は左・状態は右)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  const header = idleRows(document)[0].querySelector(".run-board-row-summary");
  assert.equal(colText(header, "left").includes("local"), true);
  const status = header.querySelector(".run-board-idle-machine-status");
  assert.equal(status.textContent, "空き");
  assert.ok(status.closest(".run-board-col-right"), "状態は右カラムに居る");
  // 経過の列は畳まずに隠す(畳むと「空き」の左端が run の行の右の列とずれる)
  const time = header.querySelector(".run-board-col-time");
  assert.notEqual(time.style.display, "none");
  assert.equal(time.style.visibility, "hidden");
  // 「空き」は右カラムの左端(空の進捗数の箱を残すと gap と margin ぶん右へずれる)
  assert.equal(header.querySelector(".run-board-counts").style.display, "none");
  assert.equal(header.querySelector(".run-board-progress").style.display, "none");
});

/** 左カラムの中身なりの幅(jsdom は寸法を持たないので、字数 × perChar を返す)。
 *  **小数を返す** —— 整数へ丸めた値で測ると 1px 未満だけ足りずに "…" が出る(実地 2026-09-22)。 */
function giveLabelWidth(window, perChar) {
  Object.defineProperty(window.HTMLElement.prototype, "getBoundingClientRect", {
    configurable: true,
    value() {
      const width = this.classList.contains("run-board-col-left")
        ? this.textContent.length * perChar + 0.4
        : 0;
      return { width, height: 0, left: 0, top: 0, right: width, bottom: 0, x: 0, y: 0 };
    },
  });
}

// 既定は**いちばん長いラベルがちょうど収まる幅**(ユーザー決定)。比率ではないので、
// デバイスが増えて名前が伸びたら追従する(ドラッグするまでの間)。
test("境目の既定はいちばん長いラベル + 100px で、ドラッグで幅が変わる", (t) => {
  const { window, document, sent, getState } = createWebview();
  t.after(() => window.close());
  giveWidth(document);
  giveLabelWidth(window, 10);
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  // 機械の行の左カラムは "▶local"(6字)。**いちばん長い行に合わせる**ので、デバイスが出ると
  // そちら("iPhone 17 Pro-01" = 16字)に広がる。既定は**それに 100px 足した幅**(ユーザー決定 2026-09-30)
  assert.equal(leftWidth(document), "161px", "6字 × 10 + 端数 0.4 を切り上げて 61 + 100");
  sendDevices(window, [{ name: "iPhone 17 Pro-01", udid: "U-1" }]);
  // 16字 × 10 + 端数 0.4 → **切り上げる**(切り捨てるとその行だけ "…" になる)+ 100
  assert.equal(leftWidth(document), "261px", "短い行ではなく長い行に合わせ、端数は切り上げる");
  sendDevices(window, []);
  assert.equal(leftWidth(document), "261px", "長い行が消えても縮めない(縮めると run の出入りのたびに境目が動く)");

  const split = document.getElementById("run-board-split");
  assert.equal(split.getAttribute("role"), "separator");
  assert.equal(split.getAttribute("aria-orientation"), "vertical");
  split.setPointerCapture = () => {};
  split.releasePointerCapture = () => {};
  const drag = (type, clientX) => split.dispatchEvent(
    new window.MouseEvent(type, { bubbles: true, cancelable: true, button: 0, clientX }));

  drag("pointerdown", 208);
  drag("pointermove", 158);   // 行の左端(0)+ padding 8 を引いて 150
  assert.equal(leftWidth(document), "150px");
  drag("pointerup", 158);
  assert.equal(leftWidth(document), "150px", "離しても保つ(このパネルが生きている間)");
  // **どこにも保存しない**(ユーザー決定 2026-09-22)—— 寿命はこのパネルそのもの。タブを閉じたら
  // 解放して既定へ戻すので、host へ送るのも getState へ書くのも「閉じても残る」形になる
  assert.deepEqual(sent.filter((m) => m?.type === "setRunBoardSplit"), [], "host へ送らない");
  assert.equal(Object.prototype.hasOwnProperty.call(getState() ?? {}, "runBoardSplit"), false,
    "getState にも入れない");
});

test("マシン名は独立した列に入り、列の幅はいちばん長いバッジに揃う", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  giveWidth(document);
  // バッジの幅 = 字数 × 9 + 端数 0.4(列の幅は切り上げる)
  Object.defineProperty(window.HTMLElement.prototype, "getBoundingClientRect", {
    configurable: true,
    value() {
      const width = this.classList.contains("run-board-machine-badge") ? this.textContent.length * 9 + 0.4 : 0;
      return { width, height: 0, left: 0, top: 0, right: width, bottom: 0, x: 0, y: 0 };
    },
  });
  sendLocalDevice(window);
  post(window, monitorRunsMessage());
  const summary = runRows(document)[0].querySelector(".run-board-row-summary");
  const cell = summary.querySelector(".run-board-machine-cell");
  assert.ok(cell.querySelector(".run-board-machine-badge"), "バッジは列の中");
  assert.equal(cell.nextElementSibling, summary.querySelector(".run-board-scope"), "プロジェクト / 実行プロファイルは列の右");
  assert.equal(document.getElementById("run-board").style.getPropertyValue("--rb-machine"), "46px",
    "\"local\"(5字)× 9 + 0.4 を切り上げ");
  const machineWidth = () => document.getElementById("run-board").style.getPropertyValue("--rb-machine");
  post(window, { type: "hostMetricsMachines", machines: ["M1UltraStudio"] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1UltraStudio", observed: true, services: [], runs: [] });
  assert.equal(machineWidth(), "118px", "長い名前の機械が出たら広がる(13字 × 9 + 0.4 を切り上げ)");
  post(window, { type: "hostMetricsMachines", machines: [] });
  assert.equal(machineWidth(), "118px", "機械が消えても縮めない(縮めると全行のプロジェクト名が動く)");
});

// 縦の罫線は見せない(ユーザー決定)。経過の列の右の罫線は置かず、2カラムの境目は掴む相手なので
// 載せた・掴んだ間だけ線を出す。jsdom は CSS を読まないのでテキストで押さえる
test("縦の罫線は出さず、境目の線は載せた・掴んだ間だけ出す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  assert.equal(document.getElementById("run-board-time-line"), null, "経過の列の右の罫線は置かない");
  assert.ok(document.getElementById("run-board-split"), "境目(掴む相手)は残す");
  const css = readFileSync(new URL("../src/webview/monitor/style.css", import.meta.url), "utf8");
  const block = (selector) => {
    const start = css.indexOf("\n" + selector + " {");
    assert.notEqual(start, -1, selector + " の宣言が見つからない");
    return css.slice(start, css.indexOf("}", start));
  };
  assert.match(block(".run-board-split::before"), /background-color:\s*transparent;/, "普段は線を見せない");
  assert.match(css, /\.run-board-split:hover::before,\s*\n\.run-board-split\.dragging::before \{\s*\n\s*background-color:\s*var\(--vscode-focusBorder/, "載せた・掴んだ間だけ出す");
});

test("境目は端まで引き切れない(左右どちらも 80px は残す)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  giveWidth(document);
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  const split = document.getElementById("run-board-split");
  split.setPointerCapture = () => {};
  split.releasePointerCapture = () => {};
  const drag = (type, clientX) => split.dispatchEvent(
    new window.MouseEvent(type, { bubbles: true, cancelable: true, button: 0, clientX }));

  drag("pointerdown", 208);
  drag("pointermove", -500);
  assert.equal(leftWidth(document), "80px");
  drag("pointermove", 5000);
  assert.equal(leftWidth(document), "320px", "400 - 80");
});


test("機械の行は設定タブのマシン一覧の順に並び、並べ替えたら即座に並べ直す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1Ultra"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [], runs: [] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Ultra", observed: true, services: [], runs: [] });
  const machines = () => boardRows(document).map(badgeOf);
  assert.deepEqual(machines(), ["local", "M1Max", "M1Ultra"], "一覧が届く前は名前順");
  post(window, { type: "remoteConfig", hosts: [{ machine: "M1Ultra", host: "u@u", dir: "" }, { machine: "M1Max", host: "u@m", dir: "" }] });
  assert.deepEqual(machines(), ["local", "M1Ultra", "M1Max"]);
});

test("アクション/秒メーター: run 0 本でも出て、再適用で要素が作り直されず、内訳が説明に出る", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const tacho = document.getElementById("run-board-tachometer");
  assert.ok(tacho, "見出しにメーターの入れ物がある");
  assert.equal(tacho.tachoView.count, 30, "run 0 本でも30段は描いてある");
  assert.equal(tacho.querySelectorAll("canvas.tacho-meter").length, 1, "バーは1枚の canvas(段ごとの要素を持たない)");
  assert.equal(tacho.style.display, "none", "run 0 本の間は出さない");
  assert.equal(tacho.tachoView.lit, 0, "全段消灯");
  assert.equal(tacho.tachoView.text, "0.0");

  const withActions = (machine, actions) => monitorRunsMessage({
    machine,
    runs: [{ ...monitorRunsMessage().runs[0], actions }],
  });
  post(window, withActions("M1Max", 0));
  const nodes = [...tacho.querySelectorAll("*")];
  post(window, withActions("M1Max", 100));
  post(window, withActions("M1Max", 160));
  assert.deepEqual([...tacho.querySelectorAll("*")], nodes, "同じノードのまま(作り直さない)");
  // 数値はバーと連動する(直後はバーも数値も 0 のまま)
  assert.equal(tacho.tachoView.text, "0.0", "直後はバーと同じく 0");
  // バーは慣性で追いつくので、直後はまだ点いていない。数フレーム待つと点き始める(連続的に伸びる)
  assert.equal(tacho.tachoView.lit, 0, "直後は跳ねない");
  // 慣性で動いている間、メーターの中の要素の属性・文字・子を1つも書かない(書くと毎フレームのスタイル計算と配置になり、
  // 見出しに載せたマウスのカーソルが点滅した)。大きさの書き込みは段数が変わったときだけ = ここでは起きない
  const mutations = [];
  const observer = new window.MutationObserver((records) => mutations.push(...records));
  observer.observe(tacho, { subtree: true, attributes: true, childList: true, characterData: true });
  await new Promise((resolve) => setTimeout(resolve, 300));
  observer.disconnect();
  assert.deepEqual(mutations.filter((m) => m.target !== tacho && !m.target.closest?.(".tacho-trend"))
    .map((m) => `${m.type}:${m.target.className?.baseVal ?? m.target.className}:${m.attributeName}`), [],
    "毎フレームの描画は canvas の塗り直しだけ");
  const litAfter = tacho.tachoView.lit;
  assert.ok(litAfter > 0 && litAfter < 30, `途中まで伸びている(${litAfter} 段)`);
  const shownNumber = Number(tacho.tachoView.text);
  // 数値 = バーの表示値(1 目盛り = 1/秒)。点いている段数(途中の段を含む)と同じ値の帯にある。
  // 下端は等号を含める: 表示値 13.03 は14段目を薄く点けるが数値は小数1桁に丸めて「13.0」になる(> だと実時間次第で落ちる)
  assert.ok(shownNumber >= litAfter - 1 && shownNumber <= litAfter, `数値 ${shownNumber} が ${litAfter} 段と連動`);
  const tip = tacho.getAttribute("data-hover-tip");
  // 説明と読み上げはバーの目標値(直近 3 秒の 160 = 160 / 3 = 53.3/秒)
  assert.match(tip, /M1Max: 53\.3/, "機械別の内訳");
  assert.match(tacho.getAttribute("aria-label"), /53\.3/);
  // 同じ内容の再適用で説明を書き直さない
  post(window, withActions("M1Max", 160));
  assert.equal(tacho.getAttribute("data-hover-tip"), tip);
});

test("タコメーター: テーマの色が変わったら、値が同じままでも新しい色で描き直す(色は CSS の --tacho-* から読む)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const run = monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], actions: 0 }] });
  post(window, run);
  window.canvasFills = [];
  post(window, run);
  assert.deepEqual(window.canvasFills, [], "値も色も同じなら描き直さない");
  document.body.style.setProperty("--tacho-off", "#123456");
  post(window, run);
  assert.ok(window.canvasFills.includes("#123456"), `消えた段を新しい地の色で塗る(${window.canvasFills.slice(0, 3)})`);
});

const hostMetricsTick = {
  type: "hostMetrics", cpu: 0.2, cpuCores: 8, gpu: 0.25, gpuCores: 38,
  memUsedBytes: 8 * 1024 ** 3, memTotalBytes: 32 * 1024 ** 3,
  fmCalls: 0, fmFailures: 0, fmTotalMs: 0, fmTextState: null, fmVisionState: null, fmDeadReason: null,
  fmCheckedAt: 0, visionCalls: 0, visionFailures: 0, visionTotalMs: 0, ocrCompiling: 0,
};

test("推移のチャートは CPU・GPU と同じ host-metrics の tick で1点ずつ積み、直近 60 点が左へ流れる", async (t) => {
  const { window } = createWebview();
  t.after(() => window.close());
  const q = (sel) => window.document.querySelector(`#run-board-tachometer ${sel}`);
  post(window, monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], actions: 0 }] }));
  await new Promise((resolve) => setTimeout(resolve, 1_100));
  assert.equal(q(".tacho-trend-line").getAttribute("d"), "", "monitorRuns と 1 秒の時計では描かない");
  post(window, hostMetricsTick);
  post(window, hostMetricsTick);
  assert.notEqual(q(".tacho-trend-line").getAttribute("d"), "", "手元の host-metrics の tick で描く");
  // ゲージが 0 ならチャートも 0(底 = 高さ 18 − 余白 2)
  assert.equal(q(".tacho-trend-line").getAttribute("d").trim().split(" ").pop(), "16.0", "ゲージ 0 で底");
  assert.equal(q(".tacho-trend-dot"), null, "先端に丸い点を置かない(CPU・MEM のチャートと同じ)");
  // 発光のフィルタは描画域で範囲を取る(線の外接矩形の比だと、水平な線 = 高さ 0 で線ごと消える)
  assert.equal(window.document.getElementById("tacho-trend-glow").getAttribute("filterUnits"), "userSpaceOnUse");
  const offsets = () => [...window.document.querySelectorAll("#tacho-trend-grad stop")]
    .map((st) => [st.getAttribute("class"), st.getAttribute("offset")]);
  assert.deepEqual(offsets().map(([c]) => c),
    ["tacho-stop-low", "tacho-stop-low", "tacho-stop-mid", "tacho-stop-mid", "tacho-stop-high", "tacho-stop-high"]);
  assert.deepEqual(offsets().map(([, o]) => o), ["0.0000", "1.0000", "1.0000", "1.0000", "1.0000", "1.0000"],
    "値が 1/秒に満たない軸では全部が低の色");
  for (let i = 0; i < 70; i += 1) { post(window, hostMetricsTick); }
  const points = q(".tacho-trend-line").getAttribute("d").split("L").length;
  assert.equal(points, 60, "CPU・GPU と同じ直近 60 点だけ(古い点は流れて消える)");
});

test("タコメーター: 30段に収まらない値では右端に張り付かず、同じ間隔の段を右へ足して延ばす", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const tacho = document.getElementById("run-board-tachometer");
  const meter = tacho.querySelector(".tacho-meter");
  const view = tacho.tachoView;
  assert.equal(view.count, 30);
  assert.equal(view.tier, "low", "0 のときは最下段の色");
  assert.equal(meter.style.width, "210px");
  const run = (actions) => monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], actions }] });
  post(window, run(0));
  post(window, run(600)); // 直近 3 秒に 600 = 200/秒 → 200 段まで延びていく
  await new Promise((resolve) => setTimeout(resolve, 400));
  assert.ok(view.count > 30, `右へ足した(${view.count} 段)`);
  assert.ok(parseFloat(meter.style.width) > 210, "幅も延びる");
  assert.equal(parseFloat(meter.style.width), view.width);
  assert.equal(view.topTier, "high", "足した段は高の色");
  assert.equal(view.lit, view.count, "延ばした段まで点いている");
  assert.equal(view.tier, "high", "数値の色はいちばん上の段の色");
  // 推移の面は各時刻の値の帯の色で縦一列に塗る(高い時刻の面は高の色)
  post(window, hostMetricsTick);
  post(window, hostMetricsTick);
  const areaStops = [...document.querySelectorAll("#tacho-trend-area-grad stop")];
  assert.equal(areaStops.length, 120, "点の数 × 2 を最初に作ってある");
  const used = areaStops.slice(-4);
  assert.deepEqual(used.map((st) => st.getAttribute("class")), Array(4).fill("tacho-stop-high"));
  assert.equal(used[3].getAttribute("offset"), "1.0000", "最新の点は右端まで");
  const offs = areaStops.map((st) => Number(st.getAttribute("offset")));
  assert.ok(offs.every((o, i) => i === 0 || o >= offs[i - 1]), "offset は昇順");
  assert.equal(tacho.querySelector(".tacho-trend-area").getAttribute("d").length > 0, true);
});

test("タコメーターは run が終わっても 10 秒は出したまま、その後フェードで隠す。間に次の run が来れば隠さない", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const tacho = document.getElementById("run-board-tachometer");
  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  assert.equal(tacho.style.display, "none", "起動直後(run 0 本)は隠す");
  post(window, monitorRunsMessage());
  assert.equal(tacho.style.display, "", "run が来たら出す");
  // 終わってすぐ次の run が来る(周の切れ目)= 隠さない
  post(window, monitorRunsMessage({ runs: [] }));
  await wait(1_000);
  assert.ok(!tacho.classList.contains("tacho-hidden"), "終わって 1 秒はまだ出したまま");
  post(window, monitorRunsMessage());
  // もう一度終わって 10 秒待つ = フェードで消える
  post(window, monitorRunsMessage({ runs: [] }));
  await wait(9_000);
  assert.ok(!tacho.classList.contains("tacho-hidden"), "9 秒ではまだ出したまま(次の run の前の 1 秒は数えない)");
  await wait(1_300);
  assert.ok(tacho.classList.contains("tacho-hidden"), "10 秒たったら透明へ向かう");
  assert.match(tacho.style.transition, /opacity/);
  await wait(500);
  assert.equal(tacho.style.display, "none", "フェードの後に隠す");
  // 次の run でフェードで出す
  post(window, monitorRunsMessage());
  assert.equal(tacho.style.display, "");
  assert.ok(!tacho.classList.contains("tacho-hidden"), "不透明へ向かう");
});

test("タコメーターは見出し行のボタンで隠せる(run 実行中でも)。戻せばまた出る", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  const tacho = document.getElementById("run-board-tachometer");
  const toggle = document.getElementById("run-board-tachometer-toggle");
  post(window, monitorRunsMessage());
  assert.equal(tacho.style.display, "", "既定は出す");
  assert.equal(toggle.getAttribute("aria-pressed"), "true");
  const collapsedBefore = document.getElementById("run-board-toggle").getAttribute("aria-expanded");
  toggle.click();
  assert.ok(tacho.classList.contains("tacho-hidden"), "押せば run 実行中でも隠す(フェード)");
  assert.equal(toggle.getAttribute("aria-pressed"), "false");
  assert.deepEqual(sent.filter((m) => m.type === "setShowTachometer").map((m) => m.value), [false], "拡張へ保存を頼む");
  assert.equal(document.getElementById("run-board-toggle").getAttribute("aria-expanded"), collapsedBefore, "ボードは開閉しない");
  post(window, { type: "showTachometer", value: true });
  assert.equal(tacho.style.display, "", "拡張から ON が届けば出す");
  assert.ok(!tacho.classList.contains("tacho-hidden"));
  assert.ok(toggle.getAttribute("data-hover-tip"), "名前は tooltip が持つ");
});

test("run の行は実行中のデバイスの数を (N) で出す(待機中のレーンは数えない・走り出す前と空きの行は出さない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const cell = () => document.querySelector(".run-board-running-devices:not([style*='display: none'])");
  const lane = (key, scenario) => ({ key, name: key, platform: "ios", ...(scenario ? { scenario, scenarioElapsedSeconds: 1 } : {}) });
  post(window, monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0],
    lanes: [lane("U1", "S1"), lane("U2", "S2"), lane("U3", "S3"), lane("U4")] }] }));
  assert.equal(cell()?.textContent, "(3)", "scenario を持つレーンだけ数える");
  assert.ok(cell().getAttribute("data-hover-tip"), "説明がある");
  post(window, monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], phase: "preparing", lanes: [] }] }));
  assert.equal(cell(), null, "走り出す前は出さない");
  post(window, monitorRunsMessage({ runs: [] }));
  assert.equal(cell(), null, "空きの行には出さない");
});

test("run 行の経過 / 残りの左端は、実行中の行と準備中の行で揃う(時刻より前のまとまりを同じ幅にする)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  // jsdom はレイアウトを持たないので、まとまりの自然な幅を中身の文字数から作る
  Object.defineProperty(window.HTMLElement.prototype, "offsetWidth", {
    configurable: true,
    get() {
      if (!this.classList.contains("run-board-lead")) { return 0; }
      const min = parseFloat(getComputedStyleSafe(this)) || 0;
      return Math.max(min, this.textContent.length * 7);
    },
  });
  function getComputedStyleSafe(el) {
    return el.ownerDocument.getElementById("run-board").style.getPropertyValue("--rb-lead");
  }
  const base = monitorRunsMessage().runs[0];
  post(window, monitorRunsMessage({ runs: [base] }));
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [],
    runs: [{ ...base, pid: 2, runID: "run-2", phase: "preparing", lanes: [], supply: [{ name: "", step: "bridge" }] }] });
  post(window, { type: "hostMetricsMachines", machines: ["M1Max", "M1Ultra"] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Ultra", observed: true, services: [], runs: [] });
  const leads = [...document.querySelectorAll(".run-board-lead")].filter((el) => el.style.display !== "none");
  assert.equal(leads.length, 2, "実行中と準備中の2行");
  const width = document.getElementById("run-board").style.getPropertyValue("--rb-lead");
  assert.ok(parseFloat(width) > 0, "揃える幅が入る");
  assert.equal(width, Math.max(...leads.map((el) => el.textContent.length * 7)) + "px", "いちばん広い行に揃える");
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  assert.equal(document.getElementById("run-board").style.getPropertyValue("--rb-lead"), width,
    "広い行が消えても縮めない(縮めると run の出入りのたびに右の列が動く)");
  const idleLead = [...document.querySelectorAll(".run-board-lead")].find((el) => el.style.display === "none");
  assert.ok(idleLead, "空きの行はまとまりごと畳む(「空き」を押さない)");
});

test("経過の列の幅は広い行が消えても縮めず、パネルの大きさが変わったときだけ測り直す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  // jsdom はレイアウトを持たないので、経過の列の幅を字数 × 8 + 端数 0.4 で作る(切り上げを見る)
  Object.defineProperty(window.HTMLElement.prototype, "getBoundingClientRect", {
    configurable: true,
    value() {
      const width = this.classList.contains("run-board-col-time") ? this.textContent.length * 8 + 0.4 : 0;
      return { width, height: 0, left: 0, top: 0, right: width, bottom: 0, x: 0, y: 0 };
    },
  });
  const timeWidth = () => document.getElementById("run-board").style.getPropertyValue("--rb-time");
  const base = monitorRunsMessage().runs[0];
  post(window, monitorRunsMessage({ runs: [base] }));   // "4:21"
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [],
    runs: [{ ...base, pid: 2, runID: "run-2", elapsedSeconds: 6000 }] });   // "100:00"
  assert.equal(timeWidth(), "49px", "いちばん広い行(「100:00」= 6字 × 8 + 0.4)を切り上げる");
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, services: [], runs: [] });
  assert.equal(timeWidth(), "49px", "広い行が消えても縮めない(縮めると run の出入りのたびに罫線が動く)");
  window.dispatchEvent(new window.Event("resize"));
  assert.equal(timeWidth(), "33px", "パネルの大きさが変わったら今の行で測り直す(「4:21」= 4字)");
});

// ---- サーバー(DS-18.10)-------------------------------------------------------------------------

const servicesLease = (overrides) => ({
  project: "sut-ec-mobile", profile: "ios-1", holder: "owner", pid: 51200, phase: "running", orphan: false, ...overrides,
});
const shownServices = (document) => [...document.querySelectorAll(".run-board-services")]
  .filter((el) => el.style.display !== "none");

test("サーバー: 空きのマシンに常駐(services up)を出し、ツールチップで止め方を言う", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [servicesLease({})] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, runs: [], services: [] });
  const shown = shownServices(document);
  assert.equal(shown.length, 1, "サーバーのあるマシンだけ");
  assert.equal(badgeOf(shown[0].closest(".run-board-row")), "local");
  assert.equal(shown[0].textContent, "サーバー稼働中 sut-ec-mobile");
  assert.match(shown[0].getAttribute("data-hover-tip"),
    /^sut-ec-mobile \/ ios-1: fleetest services up で常駐しています\(pid 51200\)$/);
  assert.ok(!shown[0].classList.contains("run-board-services-orphan"));
});

test("サーバー: 常駐は右クリックのメニューから止められる(リモートの機械の行は machine を付けて送る)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  post(window, { type: "hostMetricsMachines", machines: ["M1Max"] });
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [servicesLease({})] });
  post(window, { type: "monitorRuns", jobs: [], machine: "M1Max", observed: true, runs: [], services: [servicesLease({ project: "remote-p", pid: 61200 })] });
  const menu = document.getElementById("run-board-services-menu");
  const rightClick = (el) => el.dispatchEvent(new window.MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 10, clientY: 10 }));
  const [local, remote] = shownServices(document);
  rightClick(local);
  assert.ok(menu.classList.contains("visible"), "手元の常駐で開く");
  const items = [...menu.querySelectorAll(".device-op-menu-item")];
  assert.deepEqual(items.map((el) => el.textContent), ["サーバーを止める(sut-ec-mobile / ios-1)"]);
  click(window, items[0]);
  assert.deepEqual(JSON.parse(JSON.stringify(sent.filter((m) => m.type === "servicesDown"))),
    [{ type: "servicesDown", project: "sut-ec-mobile", profile: "ios-1", pid: 51200 }]);
  assert.ok(!menu.classList.contains("visible"), "押したら閉じる");
  rightClick(remote);
  const remoteItems = [...menu.querySelectorAll(".device-op-menu-item")];
  assert.deepEqual(remoteItems.map((el) => el.textContent), ["サーバーを止める(remote-p / ios-1)"]);
  click(window, remoteItems[0]);
  assert.deepEqual(JSON.parse(JSON.stringify(sent.filter((m) => m.type === "servicesDown").at(-1))),
    { type: "servicesDown", project: "remote-p", profile: "ios-1", pid: 61200, machine: "M1Max" });
});

test("サーバー: 持ち主のいない控えは警告色で出し、説明は自動で消せなかったときだけ出す。run が持つ生きた控えは出さない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [
    servicesLease({ holder: "run", pid: 10 }),
    servicesLease({ project: "shop", holder: "run", pid: 11, orphan: true }),
  ] });
  const [el] = shownServices(document);
  assert.equal(el.textContent, "サーバー(持ち主なし) shop", "run が持つ生きた控え(sut-ec-mobile)は出さない");
  assert.ok(el.classList.contains("run-board-services-orphan"));
  assert.ok(!el.getAttribute("data-hover-tip"), "持ち主なしは監視が自動で片付けるので説明を出さない(DR-279)");
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [
    servicesLease({ project: "shop", holder: "run", pid: 11, orphan: true,
      reapFailure: { root: "/Users/me/fleetest", reason: "the container system service is not running" } }),
  ] });
  const tip = shownServices(document)[0].getAttribute("data-hover-tip");
  assert.match(tip, /自動で片付けられませんでした\(the container system service is not running\)/);
  assert.match(tip, /原因を取り除いてからこのウィンドウを再読み込みすると、もう一度片付けます/);
  assert.doesNotMatch(tip, /services down/, "打つフォルダから見えるプロジェクトが違うと services down は何もしない");
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [
    servicesLease({ project: "shop", holder: "run", pid: 11, orphan: true, reapFailure: { root: "/r" } }),
  ] });
  assert.match(shownServices(document)[0].getAttribute("data-hover-tip"), /自動で片付けられませんでした。原因を取り除いて/,
    "理由が無いときは理由の括弧を出さない");
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [
    servicesLease({ holder: "run", pid: 10, phase: "tearingDown" }),
  ] });
  assert.equal(el.textContent, "サーバーを停止中 sut-ec-mobile", "run の台帳が消えた後の停止は出す(マシンを「空き」に見せない)");
  assert.match(el.getAttribute("data-hover-tip"), /終わった run\(pid 10\)がサーバーを止めています/);
  post(window, { type: "monitorRuns", jobs: [], observed: true, runs: [], services: [servicesLease({ holder: "run", pid: 10 })] });
  assert.deepEqual(shownServices(document), [], "出すものが無くなれば消す");
  assert.equal(el.getAttribute("data-hover-tip"), null, "ツールチップも外す");
});

test("サーバー: run のあるマシンでは最初の行だけに出す。同じ種類はプロジェクトを「・」でつなぐ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const run = monitorRunsMessage().runs[0];
  post(window, { type: "monitorRuns", jobs: [], observed: true, services: [
    servicesLease({ project: "a" }), servicesLease({ project: "b", pid: 2 }), servicesLease({ project: "c", phase: "starting", pid: 3 }),
  ], runs: [run, { ...run, pid: 2, runID: "run-2" }] });
  const rows = runRows(document);
  assert.equal(rows.length, 2);
  const shown = shownServices(document);
  assert.equal(shown.length, 1, "同じマシンの2行目には出さない");
  assert.equal(shown[0].closest(".run-board-row"), rows[0]);
  assert.equal(shown[0].textContent, "サーバー稼働中 a・b  サーバーを起動中 c");
});

test("サーバー: 準備中の段階 services は「サーバーを起動中」", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], phase: "preparing", lanes: [],
    supply: [{ name: "", step: "services" }] }] }));
  assert.equal(document.querySelector(".run-board-counts").textContent, "サーバーを起動中");
});

test("run ボード: ❌ の後ろに ❄️ ○ T の数を並べ(0 の種類は出さない)、種類ごとにホバーの説明が付く", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ runs: [{
    ...monitorRunsMessage().runs[0], frozenDevices: 1, blankDevices: 0, textlessDevices: 2,
  }] }));
  const counts = runRows(document)[0].querySelector(".run-board-counts");
  const states = [...counts.querySelectorAll(".run-board-counts-state")];
  assert.deepEqual(states.map((el) => el.textContent), ["❄️1", "T2"]);
  assert.equal(counts.querySelector(".run-board-counts-failed").nextElementSibling, states[0], "❌ の直後に並ぶ");
  assert.match(states[0].getAttribute("data-hover-tip") || "", /凍結/);
  assert.match(states[1].getAttribute("data-hover-tip") || "", /文字消え/);
});

// ---- ジョブ(ProtocolVersion 76)。マシンの行の上に出る。run の行はマシンの行の中のまま ----
/** マシンの行の並び(#run-board-rows)に出たジョブの物(出さないことを確かめる) */
const jobsInRowsOf = (document) => [...document.querySelectorAll("#run-board-rows .run-board-job, #run-board-rows .run-board-header-job")];
/** 見出しの行(タコメーターの右)のジョブの数と経過 */
const jobHeadsOf = (document) => [...document.querySelectorAll("#run-board-header .run-board-header-job")];
const jobFixture = () => ({
  jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 760, preparing: [],
  runs: [
    { project: "E2E-CMP", profile: "ios", state: "passed", machines: ["local"] },
    { project: "E2E-CMP", profile: "android", state: "failed", machines: ["M1Ultra"] },
    { project: "E2E-Flutter", profile: "android", state: "running", machines: ["M1Ultra"] },
    { project: "E2E-RN", profile: "ios", state: "pending", machines: [] },
    { project: "E2E-RN", profile: "android", state: "pending", machines: [] },
    { project: "X", profile: "p", state: "canceled", machines: [] },
    { project: "Y", profile: "p", state: "skipped", machines: [] },
    { project: "Z", profile: "p", state: "from-the-future", machines: [] },
  ],
});

test("ジョブ: 数(scenario・run・%・失敗・実行中・待機中)と経過だけを見出しの行のタコメーターの右に出し、マシンの行の並びには何も出さない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ jobs: [jobFixture()] }));
  assert.equal(jobsInRowsOf(document).length, 0, "マス・待機の並び・題名の行は出さない");
  const [head] = jobHeadsOf(document);
  assert.ok(head, "見出しの行に数が出る");
  const headerKids = [...document.querySelector("#run-board-header").children];
  assert.ok(headerKids.indexOf(head.parentElement) > headerKids.indexOf(document.querySelector("#run-board-tachometer")),
    "タコメーターの右");
  assert.equal(head.querySelector(".run-board-job-title").textContent, "", "ジョブが1つなら題名は出さない");
  const lead = head.querySelector(".run-board-job-lead").textContent;
  assert.match(lead, /run 4\/8/);
  assert.match(lead, /❌1/);
  assert.match(lead, /実行中 1/);
  assert.match(lead, /待機中 3/, "pending + 未知の state");
  assert.match(head.querySelector(".run-board-job-elapsed").textContent, /^12:4\d$/);
  assert.equal(runRows(document).length, 1, "run の行はマシンの行のまま");
});

test("ジョブ: 「待機 N」にマウスを載せると、待機中の run を番号付きで出す(上限の行数までは省略しない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const many = jobFixture();
  for (let i = 1; i <= 6; i++) many.runs.push({ project: `P${i}`, profile: "p", state: "pending", machines: [] });
  post(window, monitorRunsMessage({ jobs: [many] }));
  const expected = ["待機中の run(9 本)", "1. E2E-RN / ios", "2. E2E-RN / android", "3. Z / p",
    "4. P1 / p", "5. P2 / p", "6. P3 / p", "7. P4 / p", "8. P5 / p", "9. P6 / p"].join("\n");
  assert.equal(jobHeadsOf(document)[0].querySelector(".run-board-job-count-pending").getAttribute("data-hover-tip"), expected);

  // 待機が無くなったらツールチップも外す
  const done = jobFixture();
  done.runs = done.runs.map((run) => ({ ...run, state: "passed" }));
  post(window, monitorRunsMessage({ jobs: [done] }));
  assert.match(jobHeadsOf(document)[0].querySelector(".run-board-job-lead").textContent, /run 8\/8/, "見出しの数は残る");
  assert.equal(jobHeadsOf(document)[0].querySelector(".run-board-job-count-pending").getAttribute("data-hover-tip"), null);
});

test("ジョブ: 「run」は終わっていない run も含めた全件を状態つき(実行中はマシン名も)で、「実行中」は走っている run をマシン名つきで、マウスを載せると出す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ jobs: [jobFixture()] }));
  const [jobEl] = jobHeadsOf(document);
  assert.equal(jobEl.querySelector(".run-board-job-count-done").getAttribute("data-hover-tip"),
    ["run の一覧(8 本・済 4)", "1. E2E-CMP / ios — 成功", "2. E2E-CMP / android — 失敗",
      "3. X / p — 中止", "4. Y / p — スキップ", "5. E2E-Flutter / android(M1Ultra) — 実行中",
      "6. E2E-RN / ios — 待機", "7. E2E-RN / android — 待機", "8. Z / p — 待機"].join("\n"),
    "分母の 8 本と同じ全件を済 → 実行中 → 待機の順(同じ段は宣言順)で。未知の state も待機として落とさない。マシン名は実行中の run だけ");
  assert.equal(jobEl.querySelector(".run-board-job-count-running").getAttribute("data-hover-tip"),
    ["実行中の run(1 本)", "1. E2E-Flutter / android(M1Ultra)"].join("\n"));

  // 全部待機でも「run」は全件を出す(済 0)。実行中が無ければそちらのツールチップは外す
  const fresh = jobFixture();
  fresh.runs = fresh.runs.map((run) => ({ ...run, state: "pending", machines: [] }));
  post(window, monitorRunsMessage({ jobs: [fresh] }));
  const [after] = jobHeadsOf(document);
  assert.match(after.querySelector(".run-board-job-count-done").getAttribute("data-hover-tip") || "",
    /^run の一覧\(8 本・済 0\)\n1\. E2E-CMP \/ ios — 待機\n/);
  assert.equal(after.querySelector(".run-board-job-count-running").getAttribute("data-hover-tip"), null);
});

test("ジョブ: 「run」の一覧は実行中と待機が交互に宣言されていても、実行中を先に・待機を後に並べ、番号は並べた順に振る", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = { ...jobFixture(), runs: [
    { project: "A", profile: "ios", state: "running", machines: ["local"] },
    { project: "A", profile: "android", state: "pending", machines: [] },
    { project: "B", profile: "ios", state: "running", machines: ["M1Max"] },
    { project: "B", profile: "android", state: "pending", machines: [] },
    { project: "C", profile: "ios", state: "passed", machines: ["M4Max"] },
  ] };
  post(window, monitorRunsMessage({ jobs: [job] }));
  assert.equal(jobHeadsOf(document)[0].querySelector(".run-board-job-count-done").getAttribute("data-hover-tip"),
    ["run の一覧(5 本・済 1)", "1. C / ios — 成功", "2. A / ios(local) — 実行中", "3. B / ios(M1Max) — 実行中",
      "4. A / android — 待機", "5. B / android — 待機"].join("\n"));
});

test("ジョブ: ホバーの一覧が 30 行を超えたら、成功・スキップ・中止の run を前から必要な分だけ省き、失敗と未了は残す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const doneTip = () => jobHeadsOf(document)[0].querySelector(".run-board-job-count-done").getAttribute("data-hover-tip").split("\n");
  // 宣言順に終わった 33 本 + 待機 2 本: 前の 5 本だけ省けば 30 行に収まる(後ろの未了は残る)
  const job = { ...jobFixture(), runs: [] };
  for (let i = 1; i <= 33; i++) job.runs.push({ project: `P${i}`, profile: "p", state: "passed", machines: [] });
  job.runs.push({ project: "Q1", profile: "p", state: "running", machines: ["M1Ultra"] }, { project: "Q2", profile: "p", state: "pending", machines: [] });
  post(window, monitorRunsMessage({ jobs: [job] }));
  let lines = doneTip();
  assert.equal(lines[0], "run の一覧(35 本・済 33)");
  assert.equal(lines[1], "…済の 5 本を省略");
  assert.equal(lines[2], "6. P6 / p — 成功", "番号はジョブの中の宣言順のまま");
  assert.deepEqual(lines.slice(-2), ["34. Q1 / p(M1Ultra) — 実行中", "35. Q2 / p — 待機"], "未了は切られない");
  assert.equal(lines.length, 2 + 30);

  // 失敗は省かない: 省ける分を全部省いても超える分だけ末尾を畳む
  const fx = jobFixture();   // 8 本のうち省けるのは成功・中止・スキップの 3 本
  for (let i = 1; i <= 27; i++) fx.runs.push({ project: `W${i}`, profile: "p", state: "pending", machines: [] });
  post(window, monitorRunsMessage({ jobs: [fx] }));
  lines = doneTip();
  assert.equal(lines[0], "run の一覧(35 本・済 4)");
  assert.equal(lines[1], "…済の 3 本を省略");
  assert.equal(lines[2], "2. E2E-CMP / android — 失敗");
  assert.equal(lines[31], "33. W25 / p — 待機");
  assert.equal(lines[32], "…ほか 2 本");
  assert.equal(lines.length, 2 + 30 + 1);

  // ちょうど上限なら何も省かない
  fx.runs.length = 30;
  post(window, monitorRunsMessage({ jobs: [fx] }));
  lines = doneTip();
  assert.equal(lines.length, 1 + 30);
  assert.equal(lines[1], "1. E2E-CMP / ios — 成功");
  assert.equal(lines[30], "30. W22 / p — 待機");
});

test("ジョブ: ジョブが続いている間は run が 0 本でもタコメーターを隠さない(右の数が左右に動かない)。ジョブが終われば従来どおり隠す", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const tacho = document.getElementById("run-board-tachometer");
  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  post(window, monitorRunsMessage({ jobs: [jobFixture()] }));
  assert.equal(tacho.style.display, "", "run が来たら出す");
  // run と run のあいだ(次の SUT のビルド中等)= run 0 本・ジョブは続いている
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  await wait(10_500);
  assert.ok(!tacho.classList.contains("tacho-hidden"), "10 秒を過ぎても隠さない");
  assert.equal(tacho.style.display, "");
  // ジョブも終わった = 従来どおり 10 秒後にフェードで隠す
  post(window, monitorRunsMessage({ runs: [], jobs: [] }));
  await wait(10_500);
  assert.ok(tacho.classList.contains("tacho-hidden"), "ジョブが終われば隠す");
});

test("ジョブ: ジョブが続いている間は「全て終了」を押せず、マウスを載せると理由が出る。ジョブが終われば押せる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const btn = document.getElementById("btn-devices-down");
  assert.equal(btn.disabled, false, "ジョブが無ければ押せる");
  // run と run のあいだ(run 0 本・ジョブは続いている)も押させない = ここが lease の無い区間
  post(window, monitorRunsMessage({ runs: [], jobs: [jobFixture()] }));
  assert.equal(btn.disabled, true);
  assert.match(btn.getAttribute("data-hover-tip") || "", /ジョブの実行中は使えません/);
  post(window, monitorRunsMessage({ runs: [], jobs: [] }));
  assert.equal(btn.disabled, false, "ジョブが終われば押せる");
  assert.equal(btn.getAttribute("data-hover-tip"), null, "理由も外す");
});

test("ジョブ: 2つ以上なら見出しの数の前に題名を添える。消えたジョブは見出しに残らない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const second = { ...jobFixture(), jobID: "j2", title: "nightly" };
  post(window, monitorRunsMessage({ jobs: [jobFixture(), second] }));
  assert.deepEqual(jobHeadsOf(document).map((h) => h.querySelector(".run-board-job-title").textContent), ["E2E:", "nightly:"]);
  post(window, monitorRunsMessage({ jobs: [] }));
  assert.equal(jobHeadsOf(document).length, 0);
  assert.equal(runRows(document).length, 1, "ジョブに属さない run は今まで通り");
});

test("run 行の ❄️/○/🫥 の件数バッジは、数が変わらない更新では作り直さない(ホバー中のツールチップが点滅する)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const withBlank = (done) => monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], done, blankDevices: 1 }] });
  post(window, withBlank(7));
  const badge = runRows(document)[0].querySelector(".run-board-counts-state");
  assert.ok(badge, "白紙の件数が出る");
  assert.ok(badge.getAttribute("data-hover-tip"), "説明が付く");
  post(window, withBlank(7));
  assert.equal(runRows(document)[0].querySelector(".run-board-counts-state"), badge, "同じ中身なら同じ要素");
  post(window, withBlank(8));
  assert.match(runRows(document)[0].querySelector(".run-board-counts").textContent, /8\/12/, "数が変われば描き直す");
  post(window, monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], blankDevices: 0 }] }));
  assert.equal(runRows(document)[0].querySelector(".run-board-counts-state"), null, "0 になれば消える");
});

test("run 行の進捗の欄は、終えた本数が変わっても ❌ と件数バッジを作り直さない(シナリオが終わるたびにツールチップが点滅する)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const withBlank = (done) => monitorRunsMessage({ runs: [{ ...monitorRunsMessage().runs[0], done, blankDevices: 1 }] });
  post(window, withBlank(7));
  const counts = runRows(document)[0].querySelector(".run-board-counts");
  const badge = counts.querySelector(".run-board-counts-state");
  const failed = counts.querySelector(".run-board-counts-failed");
  post(window, withBlank(8));
  assert.equal(counts.textContent, "8/12❌2○1", "数は書き換わる");
  assert.equal(counts.querySelector(".run-board-counts-state"), badge, "件数バッジは同じ要素");
  assert.equal(counts.querySelector(".run-board-counts-failed"), failed, "❌ は同じ要素");
  assert.ok(badge.getAttribute("data-hover-tip"), "説明は残る");
});

test("ジョブ: 見出しの数は、終えた本数が変わっても要素を作り直さない(回帰中にマウスを載せた数のツールチップが点滅した)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = {
    jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [],
    runs: [
      { project: "ec-mobile", profile: "ios-smoke", state: "running", machines: ["local"], scenarios: 12 },
      { project: "B", profile: "ios", state: "pending", machines: [] },
    ],
  };
  const liveWith = (done) => {
    const live = monitorRunsMessage({ jobs: [job] });
    live.runs = live.runs.map((run) => ({ ...run, jobID: "j1", done }));
    return live;
  };
  post(window, liveWith(7));
  const [head] = jobHeadsOf(document);
  const names = ["scenarios", "done", "percent", "running", "pending"];
  const before = names.map((name) => head.querySelector(`.run-board-job-count-${name}`));
  const tips = before.map((el) => el.getAttribute("data-hover-tip"));
  post(window, liveWith(8));
  const [after] = jobHeadsOf(document);
  assert.equal(after, head);
  assert.match(after.querySelector(".run-board-job-count-scenarios").textContent, /^scenario 8\/12/, "数は書き換わる");
  names.forEach((name, i) => {
    assert.equal(after.querySelector(`.run-board-job-count-${name}`), before[i], `${name} は同じ要素`);
    assert.equal(before[i].getAttribute("data-hover-tip"), tips[i], `${name} の説明はそのまま`);
  });
});

test("描き直しで並びが変わらなければ、ジョブの見出しも機械の行も付け直さない(マウスの下の要素が外れてカーソルがちらつく)", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = { jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [],
    runs: [{ project: "ec-mobile", profile: "ios-smoke", state: "running", machines: ["local"], scenarios: 12 }] };
  const liveWith = (done) => {
    const live = monitorRunsMessage({ jobs: [job] });
    live.runs = live.runs.map((run) => ({ ...run, jobID: "j1", done }));
    return live;
  };
  post(window, liveWith(7));
  const jobsBox = jobHeadsOf(document)[0].parentElement;
  const rowsBox = runRows(document)[0].parentElement;
  const moved = [];
  const observer = new window.MutationObserver((records) => {
    for (const r of records) {
      for (const node of [...r.addedNodes, ...r.removedNodes]) { moved.push(node.className || node.nodeName); }
    }
  });
  observer.observe(jobsBox, { childList: true });
  observer.observe(rowsBox, { childList: true });
  post(window, liveWith(8));
  await new Promise((resolve) => setTimeout(resolve, 0));
  observer.disconnect();
  assert.deepEqual(moved, [], "見出しのジョブと機械の行の出し入れが無い");
  assert.match(jobHeadsOf(document)[0].querySelector(".run-board-job-count-scenarios").textContent, /^scenario 8\/12/);
});

test("ジョブ: 「run N/M」のホバーの run の一覧で、「失敗」の語だけを赤で出す(文言の正典は data-hover-tip のまま)", async (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, monitorRunsMessage({ jobs: [jobFixture()] }));
  const doneEl = jobHeadsOf(document)[0].querySelector(".run-board-job-count-done");
  const lines = doneEl.getAttribute("data-hover-tip").split("\n");
  doneEl.dispatchEvent(new window.MouseEvent("mouseover", { bubbles: true }));
  await new Promise((resolve) => setTimeout(resolve, 250));
  const tip = document.querySelector(".hover-tip");
  assert.equal(tip.style.display, "block");
  assert.equal(tip.textContent, lines.join("\n"), "表示される文言は data-hover-tip と同じ");
  const reds = [...tip.querySelectorAll(".hover-tip-red")].map((el) => el.textContent);
  assert.deepEqual(reds, ["失敗"], "失敗の run の状態の語だけが赤");
  const failedLine = lines.find((line) => line.endsWith("— 失敗"));
  assert.ok(failedLine && failedLine.includes("E2E-CMP / android"), "赤にしたのは失敗した run の行");
  // 実行中・待機中のホバーは状態を書かないので赤は無い
  assert.equal(jobHeadsOf(document)[0].querySelector(".run-board-job-count-running").getAttribute("data-hover-tip-red-tails"), null);
});

test("ジョブ: 「scenario n/m」を「run」の左に出し、本数が未確定の run が残る間は「+」とその本数のホバーを付ける", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const withCounts = {
    jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [],
    runs: [
      { project: "A", profile: "ios", state: "passed", machines: [], scenarios: 4, scenariosDone: 4 },
      { project: "ec-mobile", profile: "ios-smoke", state: "running", machines: [], scenarios: 12 },
      { project: "B", profile: "ios", state: "pending", machines: [] },
    ],
  };
  const live = monitorRunsMessage({ jobs: [withCounts] });
  live.runs = live.runs.map((run) => ({ ...run, jobID: "j1" }));
  post(window, live);
  const [jobEl] = jobHeadsOf(document);
  const counts = [...jobEl.querySelectorAll(".run-board-job-count")];
  assert.ok(counts[0].classList.contains("run-board-job-count-scenarios"), "run より左");
  assert.ok(counts[1].classList.contains("run-board-job-count-done"));
  assert.equal(counts[0].textContent, "scenario 11/16+", "済 4 + 実行中の生の 7 / 4 + 12。待機の1本は未確定");
  assert.equal(counts[0].getAttribute("data-hover-tip"), "本数が未確定の run が 1 本あります(始まると分母に加わります)");
  const percentOf = (el) => el.querySelector(".run-board-job-count-percent");
  assert.ok(counts[2].classList.contains("run-board-job-count-percent"), "% は run の右");
  assert.equal(percentOf(jobEl).textContent, "33%", "% は run N/M(1/3)から。scenario の本数が未確定でも出す");
  assert.equal(percentOf(jobEl).getAttribute("data-hover-tip"), "ジョブ全体の進み(終えた run の本数/予定の run の本数)");

  // 全部の本数が確定すると「+」が消える
  withCounts.runs[2] = { ...withCounts.runs[2], scenarios: 5 };
  post(window, { ...live, jobs: [withCounts] });
  const [after] = jobHeadsOf(document);
  assert.equal(after.querySelector(".run-board-job-count-scenarios").textContent, "scenario 11/21");
  assert.equal(percentOf(after).textContent, "33%", "scenario の本数が変わっても run N/M のまま");
});

test("ジョブ: 見出しの数の欄は、数の桁や「+」が変わっても幅を縮めない(右の欄が動かない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  // jsdom は幅を測らない(常に 0)ので、文字数 × 7px を返す測りに差し替える。ブラウザと同じく文書の外の要素は 0
  window.Element.prototype.getBoundingClientRect = function () {
    const width = this.isConnected ? (this.textContent || "").length * 7 : 0;
    return { width, height: 10, top: 0, left: 0, right: width, bottom: 10, x: 0, y: 0 };
  };
  const job = {
    jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [],
    runs: [
      { project: "A", profile: "ios", state: "running", machines: [], scenarios: 23 },
      { project: "A", profile: "android", state: "pending", machines: [] },
    ],
  };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  const minWidth = () => parseInt(jobHeadsOf(document)[0].querySelector(".run-board-job-count-scenarios").style.minWidth, 10);
  const first = minWidth();
  assert.equal(first, "scenario 23/23+".length * 7, "最初から「分子が分母の桁・+ 付き」の幅を取る(表示は 0/23+)");
  // 本数が揃って「+」が消えても縮めない
  job.runs[1] = { ...job.runs[1], state: "running", scenarios: 23 };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  assert.equal(jobHeadsOf(document)[0].querySelector(".run-board-job-count-scenarios").textContent, "scenario 0/46");
  assert.equal(minWidth(), first, "「+」が消えても幅はそのまま");
  // run の欄も分子が分母の桁まで取る
  const doneWidth = parseInt(jobHeadsOf(document)[0].querySelector(".run-board-job-count-done").style.minWidth, 10);
  assert.equal(doneWidth, "run 2/2".length * 7);
  // % の欄は最初から 100% の幅を取る
  const percentWidth = parseInt(jobHeadsOf(document)[0].querySelector(".run-board-job-count-percent").style.minWidth, 10);
  assert.equal(percentWidth, "100%".length * 7);
});

test("ジョブ: 先取りの無い欄(実行中)も、数の桁が減ったときに出た最大の幅を保つ", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  window.Element.prototype.getBoundingClientRect = function () {
    const width = this.isConnected ? (this.textContent || "").length * 7 : 0;
    return { width, height: 10, top: 0, left: 0, right: width, bottom: 10, x: 0, y: 0 };
  };
  const runs = Array.from({ length: 10 }, (_, i) => ({ project: "A", profile: `p${i}`, state: "running", machines: [], scenarios: 1 }));
  const job = { jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [], runs };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  const runningEl = () => jobHeadsOf(document)[0].querySelector(".run-board-job-count-running");
  assert.equal(runningEl().textContent, "実行中 10");
  const doneEl = () => jobHeadsOf(document)[0].querySelector(".run-board-job-count-done");
  assert.equal(doneEl().textContent, "run 0/10");
  assert.equal(parseInt(doneEl().style.minWidth, 10), "run 10/10".length * 7, "run の欄は最初から分子が分母の桁の幅");
  job.runs = runs.map((run, i) => (i === 0 ? { ...run, state: "passed", scenariosDone: 1 } : run));
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  assert.equal(runningEl().textContent, "実行中 9");
  assert.equal(parseInt(runningEl().style.minWidth, 10), "実行中 10".length * 7, "10 のときの幅を保つ");
});

test("ジョブ: 全部の run が終われば 100%(scenario の本数が 0 でも run N/M で出す)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = {
    jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 60, preparing: [],
    runs: [{ project: "A", profile: "ios", state: "canceled", machines: [], scenarios: 4, scenariosDone: 0 }],
  };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  const percentEl = jobHeadsOf(document)[0].querySelector(".run-board-job-count-percent");
  assert.equal(percentEl.textContent, "100%");
  // run はあるが scenario の分母が 0 = 「scenario 0/0」でなく「-」
  const scenariosEl = jobHeadsOf(document)[0].querySelector(".run-board-job-count-scenarios");
  assert.equal(scenariosEl.textContent, "scenario -");
  assert.equal(scenariosEl.getAttribute("data-hover-tip"), null, "「-」に説明を出さない(中止の行は分母が終えた本数 = 予定が 4 本でも 0。「予定が無い」と読ませない)");
});

test("ジョブ: 本数が確定した run がまだ無ければ scenario は「scenario -」(— も + も出さない)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = {
    jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 5, preparing: [],
    runs: [{ project: "A", profile: "ios", state: "pending", machines: [] }],
  };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  const head = jobHeadsOf(document)[0];
  assert.equal(head.querySelector(".run-board-job-count-scenarios").textContent, "scenario -");
  assert.equal(head.querySelector(".run-board-job-count-scenarios").getAttribute("data-hover-tip"),
    "本数が未確定の run が 1 本あります(始まると本数が出ます)", "分母が無いので「分母に加わる」と言わない");
  assert.equal(head.querySelector(".run-board-job-count-done").textContent, "run 0/1");
});

test("ジョブ: run が 0 本なら scenario は「scenario -」・run は「run -」・% は「-%」で、どれも説明を出さない", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  const job = { jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 5, preparing: [], runs: [] };
  post(window, monitorRunsMessage({ runs: [], jobs: [job] }));
  const percentEl = jobHeadsOf(document)[0].querySelector(".run-board-job-count-percent");
  assert.equal(percentEl.textContent, "-%");
  const head = jobHeadsOf(document)[0];
  for (const [cls, text] of [["scenarios", "scenario -"], ["done", "run -"]]) {
    const el = head.querySelector(`.run-board-job-count-${cls}`);
    assert.equal(el.textContent, text);
    assert.equal(el.getAttribute("data-hover-tip"), null, cls);
  }
  assert.equal(percentEl.getAttribute("data-hover-tip"), null);
});
