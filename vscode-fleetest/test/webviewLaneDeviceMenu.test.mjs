// 実行ログのペイン(デバイスモニタータブ下段)の右クリック: ログの上では「実行ログをクリア」のメニューを出し(既定の
// Cut/Copy/Paste は出さない)、デバイスを選んだときの拡大表示はタイルと同じデバイス操作メニューを開く DOM テスト。
// 実 HTML+実バンドルを jsdom で動かす方式は webviewGpuRestartCarriesMachine.test.mjs と同じ。

import assert from "node:assert/strict";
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

/** window.close() を忘れると main.js の setInterval が残ってプロセスが終わらない */
function createWebview() {
  const dom = new JSDOM(panelHtml, { runScripts: "outside-only", pretendToBeVisual: true, url: "https://localhost/" });
  const { window } = dom;
  const sent = [];
  window.acquireVsCodeApi = () => ({
    postMessage: (message) => sent.push(message),
    setState: () => {},
    getState: () => undefined,
  });
  window.HTMLElement.prototype.scrollIntoView = () => {};
  window.eval(webviewBundle);
  return { window, document: window.document, sent };
}

function post(window, data) {
  window.dispatchEvent(new window.MessageEvent("message", { data }));
}

/** 手元の Simulator 1 台(connected)。devices の同期でタイルとレーンが1つずつできる */
function sendDevice(window) {
  post(window, {
    type: "devices",
    devices: [
      { id: "ios:Sim 1", name: "Sim 1", platform: "ios", state: "connected", kind: "virtual",
        udid: "U1", recording: false },
    ],
  });
}

function rightClick(window, el) {
  const event = new window.MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 10, clientY: 10 });
  el.dispatchEvent(event);
  return event;
}

function press(window, el, type) {
  el.dispatchEvent(new window.MouseEvent(type, { bubbles: true, cancelable: true, clientX: 5, clientY: 5 }));
}

function selectFirstTile(window, document) {
  document.querySelector("#grid .tile").dispatchEvent(
    new window.MouseEvent("click", { bubbles: true, cancelable: true }));
}

const display = (document, id) => document.getElementById(id).style.display;
const click = (window, el) => el.dispatchEvent(new window.MouseEvent("click", { bubbles: true, cancelable: true }));

test("「レポートを開く」は、行に report のパスが出てから押せ、右クリックした欄に出ているレーンを拡張へ渡す", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  const open = document.getElementById("device-op-menu-open-run-log");
  const opened = () => sent.filter((m) => m.type === "openRunLog").map((m) => [...m.laneIds]);

  post(window, { type: "runEvent", action: { type: "line", laneId: "__overall__", text: "overall" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "report: /r/a.md" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(open.disabled, true, "行があってもパスがまだリンクになっていなければ押せない");
  click(window, open);
  assert.deepEqual(opened(), []);

  post(window, { type: "runEvent", action: { type: "reportLinked", laneId: "ios:Sim 1", path: "/r/a.md" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(open.disabled, false);
  click(window, open);
  assert.deepEqual(opened(), [["ios:Sim 1", "__overall__"]], "実行ログビューは出ているレーン全部(画面の並び)");
  assert.ok(!document.getElementById("device-op-menu").classList.contains("visible"));

  rightClick(window, document.getElementById("grid-live-runlog-list").firstElementChild);
  click(window, open);
  assert.deepEqual(opened().at(-1), ["ios:Sim 1"], "グリッドビューの「実行ログ」タブはそのデバイスだけ");

  post(window, { type: "runEvent", action: { type: "linesCleared" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(open.disabled, true, "クリアした後は押せない");
});

test("行の report のパスはリンクになり、押すと拡張へ openReport を送る(グリッドビューの写し・作り直しでも)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "report: /r/a.md" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "report: /r/b.md" } });
  post(window, { type: "runEvent", action: { type: "reportLinked", laneId: "ios:Sim 1", path: "/r/a.md" } });

  const links = () => [...document.querySelectorAll("#lanes-grid .report-link")].map((a) => a.textContent);
  assert.deepEqual(links(), ["/r/a.md"], "そのパスを含む行だけ");
  const line = document.querySelector("#lanes-grid .report-link").parentElement;
  assert.equal(line.textContent, "report: /r/a.md", "行の文字は変えない");
  click(window, document.querySelector("#lanes-grid .report-link"));
  const grid = document.querySelector("#grid-live-runlog-list .report-link");
  assert.equal(grid?.textContent, "/r/a.md", "グリッドビューの写しにも付く");
  click(window, grid);
  assert.deepEqual(sent.filter((m) => m.type === "openReport").map((m) => m.path), ["/r/a.md", "/r/a.md"]);

  post(window, { type: "laneHydrate", snapshot: {
    lanes: [{ id: "ios:Sim 1", name: "Sim 1", platform: "ios" }],
    linesByLane: { "ios:Sim 1": ["x", "report: /r/c.md"] },
    reportPathsByLane: { "ios:Sim 1": ["/r/c.md"] },
    runningWorkers: [],
  } });
  assert.deepEqual(links(), ["/r/c.md"], "作り直し(laneHydrate)でも付け直す");
});
test("「テストコードを表示」は右クリックした行のステップの位置を、行の外ならいちばん新しい位置を拡張へ送る(位置が無ければ押せない)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  const show = document.getElementById("device-op-menu-show-source");
  const opened = () => sent.filter((m) => m.type === "openSource").map((m) => [m.file, m.line]);

  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "class A" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.notEqual(show.style.display, "none", "実行ログのメニューに出る");
  assert.ok(show.compareDocumentPosition(document.getElementById("device-op-menu-open-run-log"))
    & window.Node.DOCUMENT_POSITION_FOLLOWING, "「レポートを開く」より上(ユーザー決定)");
  assert.equal(show.disabled, true, "位置のある行がまだ無ければ押せない");
  click(window, show);
  assert.deepEqual(opened(), []);

  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "    tap 1", source: { file: "s/a.swift", line: 3 } } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "    tap 2", source: { file: "s/a.swift", line: 7 } } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "result" } });
  const laneLine = (text) => [...document.querySelectorAll("#lanes-grid .lane-line")].find((el) => el.textContent === text);
  rightClick(window, laneLine("    tap 1"));
  assert.equal(show.disabled, false);
  click(window, show);
  rightClick(window, laneLine("result"));
  click(window, show);
  const gridLine = [...document.querySelectorAll("#grid-live-runlog-list .lane-line")].find((el) => el.textContent === "    tap 1");
  rightClick(window, gridLine);
  click(window, show);
  assert.deepEqual(opened(), [["s/a.swift", 3], ["s/a.swift", 7], ["s/a.swift", 3]],
    "右クリックした行 → 位置の無い行ならいちばん新しい位置 → グリッドビューの写しでも行の位置");

  post(window, { type: "laneHydrate", snapshot: {
    lanes: [{ id: "ios:Sim 1", name: "Sim 1", platform: "ios" }],
    linesByLane: { "ios:Sim 1": ["x", "    tap 9"] },
    sourcesByLane: { "ios:Sim 1": [null, { file: "s/b.swift", line: 9 }] },
    reportPathsByLane: {},
    runningWorkers: [],
  } });
  rightClick(window, document.getElementById("lanes-title"));
  click(window, show);
  assert.deepEqual(opened().at(-1), ["s/b.swift", 9], "作り直し(laneHydrate)でも位置が残る");

  post(window, { type: "runEvent", action: { type: "linesCleared" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(show.disabled, true, "クリアした後は押せない");
});

test("「テストコードを表示」は2台のとき、右クリックしたレーンの位置だけを使い、レーンの外では押せない(別のデバイスのシナリオを開かない)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  post(window, {
    type: "devices",
    devices: [
      { id: "ios:Sim 1", name: "Sim 1", platform: "ios", state: "connected", kind: "virtual", udid: "U1", recording: false },
      { id: "ios:Sim 2", name: "Sim 2", platform: "ios", state: "connected", kind: "virtual", udid: "U2", recording: false },
    ],
  });
  const selectAll = document.getElementById("chk-select-all");
  if (!selectAll.checked) { click(window, selectAll); }
  const show = document.getElementById("device-op-menu-show-source");
  const opened = () => sent.filter((m) => m.type === "openSource").map((m) => [m.file, m.line]);
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "    a", source: { file: "s/a.swift", line: 3 } } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "class A" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 2", text: "    b", source: { file: "s/b.swift", line: 8 } } });
  const laneOf = (id) => [...document.querySelectorAll("#lanes-grid .lane")]
    .find((el) => el.querySelector(".lane-body")?.textContent.includes(id === "ios:Sim 1" ? "class A" : "    b"));

  assert.equal([...document.querySelectorAll("#lanes-grid .lane")].filter((el) => el.style.display !== "none").length, 2, "2台とも出ている");
  rightClick(window, [...laneOf("ios:Sim 1").querySelectorAll(".lane-line")].find((el) => el.textContent === "class A"));
  click(window, show);
  rightClick(window, laneOf("ios:Sim 1").querySelector(".lane-header"));
  click(window, show);
  assert.deepEqual(opened(), [["s/a.swift", 3], ["s/a.swift", 3]], "位置の無い行・見出しでもそのレーンの位置(後に積まれた Sim 2 ではない)");

  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(show.disabled, true, "どのレーンの中でもなく、位置のあるレーンが2つ以上なら押せない");
});

test("「テストセッションを開く」は「テストコードを表示」の下にあり、右クリックした行の run の鍵を拡張へ送る(鍵の無い行の上では押せない)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  const item = document.getElementById("device-op-menu-test-session");
  assert.equal(document.getElementById("device-op-menu-show-source").nextElementSibling, item);
  const opened = () => sent.filter((m) => m.type === "openTestSession").map((m) => m.runKey);

  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "old" } });
  rightClick(window, document.getElementById("lanes-title"));
  assert.notEqual(item.style.display, "none");
  assert.equal(item.disabled, true, "鍵のある行がまだ無ければ押せない");

  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "run 1", runKey: "local:1" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "run 2", runKey: "local:2" } });
  const laneLine = (text) => [...document.querySelectorAll("#lanes-grid .lane-line")].find((el) => el.textContent === text);
  rightClick(window, laneLine("run 1"));
  click(window, item);
  rightClick(window, document.querySelector("#lanes-grid .lane-header"));
  click(window, item);
  assert.deepEqual(opened(), ["local:1", "local:2"], "右クリックした行の run → 行の外(見出し)ならいちばん新しい run");
  rightClick(window, laneLine("old"));
  assert.equal(item.disabled, true, "鍵の無い行(別の run の行かもしれない)の上では、いちばん新しい run へ落とさない");

  post(window, { type: "laneHydrate", snapshot: {
    lanes: [{ id: "ios:Sim 1", name: "Sim 1", platform: "ios" }],
    linesByLane: { "ios:Sim 1": ["x"] },
    runKeysByLane: { "ios:Sim 1": ["run:P/r9"] },
    reportPathsByLane: {},
    runningWorkers: [],
  } });
  const grid = document.querySelector("#grid-live-runlog-list .lane-line");
  rightClick(window, grid);
  click(window, item);
  assert.equal(opened().at(-1), "run:P/r9", "作り直し(laneHydrate)とグリッドビューの写しでも鍵が残る");
});

test("テストセッションの応答(focus)は、デバイスモニタータブからでもテストセッションタブへ切り替える", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  post(window, { type: "switchTab", tab: "dashboard" });
  assert.equal(document.querySelector('[role="tab"][aria-selected="true"]')?.id, "tab-dashboard");
  post(window, { type: "recordingsSession", ok: true, focus: true, project: "P", runID: "r1",
    videos: [], errors: [], tree: null, machine: null, machines: null, devices: [] });
  assert.equal(document.querySelector('[role="tab"][aria-selected="true"]')?.id, "tab-recordings");
});

const DEVICE_ITEMS = ["device-op-menu-item", "device-op-menu-gpu", "device-op-menu-sep",
  "device-op-menu-select-only", "device-op-menu-deselect-all"];

test("選択があるとき、ログの上の右クリックは「実行ログをクリア」だけのメニューを出す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "log line" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "__overall__", text: "overall" } });
  const menu = document.getElementById("device-op-menu");
  const line = [...document.querySelectorAll("#lanes-grid .lane-line")].find((l) => l.textContent === "log line");
  const overall = [...document.querySelectorAll("#lanes-grid .lane-line")].find((l) => l.textContent === "overall");
  for (const el of [line, overall, document.getElementById("lanes-title"), document.getElementById("lanes-grid")]) {
    assert.equal(rightClick(window, el).defaultPrevented, true, "既定メニューを出さない");
    assert.ok(menu.classList.contains("visible"), "document の contextmenu で閉じられずに開いたまま");
    assert.notEqual(display(document, "device-op-menu-clear-run-log"), "none");
    assert.notEqual(display(document, "device-op-menu-open-run-log"), "none");
    for (const id of [...DEVICE_ITEMS, "device-op-menu-select-all"]) {
      assert.equal(display(document, id), "none", `${id} は出さない`);
    }
    press(window, document.getElementById("grid"), "pointerdown");
  }
});

test("「実行ログをクリア」は拡張へ頼み、返ってきた linesCleared で行だけ消す(レーンとグリッドビューの写しも)", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "log line" } });
  post(window, { type: "runEvent", action: { type: "line", laneId: "__overall__", text: "overall" } });
  const gridRunLog = document.getElementById("grid-live-runlog-list");
  assert.equal(gridRunLog.textContent, "log line", "前提: 1台表示の「実行ログ」タブに写しがある");

  rightClick(window, gridRunLog.firstElementChild);
  const menu = document.getElementById("device-op-menu");
  assert.ok(menu.classList.contains("visible"), "グリッドビューの「実行ログ」タブでも開く");
  assert.notEqual(display(document, "device-op-menu-clear-run-log"), "none");
  assert.equal(display(document, "device-op-menu-item"), "none", "デバイスの項目は出さない");
  document.getElementById("device-op-menu-clear-run-log")
    .dispatchEvent(new window.MouseEvent("click", { bubbles: true, cancelable: true }));
  assert.deepEqual(sent.filter((m) => m.type === "clearRunLog").map((m) => Object.keys(m)), [["type"]]);
  assert.ok(!menu.classList.contains("visible"));
  assert.equal(document.querySelectorAll("#lanes-grid .lane-line").length, 2, "画面は拡張の返事で消す(自分では消さない)");

  post(window, { type: "runEvent", action: { type: "linesCleared" } });
  assert.equal(document.querySelectorAll("#lanes-grid .lane-line").length, 0);
  assert.equal(gridRunLog.childElementCount, 0);
  assert.equal(document.querySelectorAll("#lanes-grid .lane").length, 2, "レーンは残す");
  post(window, { type: "runEvent", action: { type: "line", laneId: "ios:Sim 1", text: "next" } });
  assert.equal(gridRunLog.textContent, "next", "続く行は同じレーンへ積まれる");
});

test("拡大表示の右クリックは、タイルと同じ「停止」のメニューを出す", (t) => {
  const { window, document, sent } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  selectFirstTile(window, document);
  const preview = document.querySelector("#preview-grid .lane-preview");
  assert.notEqual(preview.style.display, "none", "選択すると拡大表示になる");

  const event = rightClick(window, preview);
  assert.equal(event.defaultPrevented, true);
  const menu = document.getElementById("device-op-menu");
  assert.ok(menu.classList.contains("visible"), "document の contextmenu で閉じられずに開いたまま");
  assert.equal(document.getElementById("device-op-menu-live"), null, "ライブ操作の項目は無い");
  const item = document.getElementById("device-op-menu-item");
  assert.equal(item.dataset.op, "down");

  item.dispatchEvent(new window.MouseEvent("click", { bubbles: true, cancelable: true }));
  const op = sent.find((m) => m.type === "deviceOp");
  assert.equal(op.name, "Sim 1");
  assert.equal(op.op, "down");

  // ログペインの右クリックは、開いていたデバイスのメニューを実行ログのメニューに置き換える
  rightClick(window, preview);
  rightClick(window, document.getElementById("lanes-title"));
  assert.ok(menu.classList.contains("visible"));
  assert.equal(display(document, "device-op-menu-item"), "none");
  assert.notEqual(display(document, "device-op-menu-clear-run-log"), "none");
});

test("選択が1台も無いとき(すべて解除)、ログの右クリックは「実行ログをクリア」と「すべて選択」を出す", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  const menu = document.getElementById("device-op-menu");
  const event = rightClick(window, document.getElementById("lanes-title"));
  assert.equal(event.defaultPrevented, true, "既定メニューは出さない");
  assert.ok(menu.classList.contains("visible"), "document の contextmenu で閉じられずに開いたまま");
  for (const id of DEVICE_ITEMS) {
    assert.equal(display(document, id), "none", `${id} は出さない`);
  }
  assert.notEqual(display(document, "device-op-menu-clear-run-log"), "none");
  assert.notEqual(display(document, "device-op-menu-open-run-log"), "none");
  const selectAll = document.getElementById("device-op-menu-select-all");
  assert.notEqual(selectAll.style.display, "none");
  assert.equal(selectAll.disabled, false);

  selectAll.dispatchEvent(new window.MouseEvent("click", { bubbles: true, cancelable: true }));
  assert.equal(document.querySelectorAll("#grid .tile.selected").length, 1, "押すと全台が選ばれる");
  assert.ok(!menu.classList.contains("visible"));

  // 選択がある状態では「すべて選択」を出さない
  rightClick(window, document.getElementById("lanes-title"));
  assert.equal(display(document, "device-op-menu-select-all"), "none");
  // タイルの右クリックでは「すべて解除」「すべて選択」が戻り、「実行ログをクリア」は出さない
  rightClick(window, document.querySelector("#grid .tile"));
  assert.ok(menu.classList.contains("visible"));
  assert.notEqual(display(document, "device-op-menu-deselect-all"), "none");
  assert.notEqual(display(document, "device-op-menu-select-all"), "none");
  assert.equal(display(document, "device-op-menu-clear-run-log"), "none");
  assert.equal(display(document, "device-op-menu-open-run-log"), "none");
});

// entry 無しで開くメニュー(ラインビューの空きエリア・実行ログビューのメニュー)も、外を押せば閉じる

test("ラインビューの空きエリアで開いたメニューは、外を押すと閉じる(項目を選ばなくてよい)", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  const menu = document.getElementById("device-op-menu");
  const grid = document.getElementById("grid");
  rightClick(window, grid);
  assert.ok(menu.classList.contains("visible"), "前提: 空きエリアの右クリックで開く");
  assert.equal(document.getElementById("device-op-menu-item").style.display, "none", "前提: デバイスの項目は無い");

  press(window, document.getElementById("lanes-title"), "pointerdown");
  assert.ok(!menu.classList.contains("visible"), "外の pointerdown で閉じる");

  rightClick(window, grid);
  assert.ok(menu.classList.contains("visible"));
  press(window, document.getElementById("lanes-title"), "click");
  assert.ok(!menu.classList.contains("visible"), "外の click でも閉じる");
});

test("メニューの中を押しても閉じず、項目はそのまま実行できる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  const menu = document.getElementById("device-op-menu");
  rightClick(window, document.getElementById("grid"));
  const selectAll = document.getElementById("device-op-menu-select-all");
  press(window, selectAll, "pointerdown");
  assert.ok(menu.classList.contains("visible"), "中の pointerdown では閉じない");
  press(window, selectAll, "click");
  assert.equal(document.querySelectorAll("#grid .tile.selected").length, 1, "項目は実行される");
  assert.ok(!menu.classList.contains("visible"));
});

test("実行ログビューのメニューも、外を押すと閉じる", (t) => {
  const { window, document } = createWebview();
  t.after(() => window.close());
  sendDevice(window);
  const menu = document.getElementById("device-op-menu");
  rightClick(window, document.getElementById("lanes-title"));
  assert.ok(menu.classList.contains("visible"));
  press(window, document.getElementById("grid"), "pointerdown");
  assert.ok(!menu.classList.contains("visible"));
});
