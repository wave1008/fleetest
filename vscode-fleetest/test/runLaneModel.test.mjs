// runLaneModel.test.mjs
// runLaneModel.ts(reduceLaneEvent/snapshotRunLaneState/forceEndRunLaneState)のユニットテスト。
// node:test で実行する。esbuild が "../src/runLaneModel"(拡張子なし)を runLaneModel.ts に
// 解決してバンドルする。
//
// 末尾に、mock-runner.mjs(--pattern parallel)を実際に spawn して NdjsonParser →
// reduceLaneEvent に通す統合テストを1本含む(monitorPanel.ts の配線を再現する。
// runReducer.test.mjs / monitorModel.test.mjs の mock 統合テストと同じ方針)。

import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import path from "node:path";
import { test } from "node:test";
import { NdjsonParser } from "../src/ndjson";
import {
  beginLaneRun,
  endLaneRun,
  resolveLaneRun,
  clearRunLaneLines,
  createRunLaneState,
  isKnownLaneSource,
  isKnownReportPath,
  latestReportPaths,
  forceEndRunLaneState,
  MAX_LANE_LINES,
  OVERALL_LANE_ID,
  overallLaneName,
  reduceLaneEvent,
  snapshotRunLaneState,
  workerDisplayLabel,
} from "../src/runLaneModel";

const MOCK_RUNNER = path.resolve(process.cwd(), "test", "fixtures", "mock-runner.mjs");

/** 複数イベントを1つのレーン状態に順に適用し、発生した LaneAction を1配列にまとめて返す。 */
function feed(state, events, { nowMs = () => 1000 } = {}) {
  const actions = [];
  let tick = 0;
  for (const event of events) {
    const now = typeof nowMs === "function" ? nowMs(tick) : nowMs;
    actions.push(...reduceLaneEvent(state, event, now));
    tick += 1;
  }
  return actions;
}

test("workersReady: lanesConfigured アクションでレーン構成が反映される", () => {
  const state = createRunLaneState();
  const workers = [
    { id: "ios:シミュ1", name: "シミュ1", platform: "ios", detail: "port 8127" },
    { id: "android:エミュ1", name: "エミュ1", platform: "android", detail: "port 5555" },
  ];
  const actions = feed(state, [{ kind: "workersReady", workers }]);

  const configured = actions.find((a) => a.type === "lanesConfigured");
  assert.ok(configured);
  assert.deepEqual(
    configured.lanes.map((l) => l.id),
    ["ios:シミュ1", "android:エミュ1"],
  );
  assert.equal(configured.lanes[0].name, "シミュ1");
  assert.equal(configured.lanes[0].platform, "ios");
});

test("workersReady: 累積再送でも同じ id のレーンの lines は維持される(複数マシン実行のライブ化)", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [{ id: "ios:シミュ1", name: "シミュ1", platform: "ios", detail: "" }] },
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
  ]);

  // 2回目の workersReady: 1回目のワーカーに加えて新しいワーカーが増える(累積)
  const actions = feed(state, [
    {
      kind: "workersReady",
      workers: [
        { id: "ios:シミュ1", name: "シミュ1", platform: "ios", detail: "" },
        { id: "android:エミュ1", name: "エミュ1", platform: "android", detail: "" },
      ],
    },
  ]);

  const configured = actions.find((a) => a.type === "lanesConfigured");
  assert.ok(configured);
  assert.deepEqual(
    configured.lanes.map((l) => l.id),
    ["ios:シミュ1", "android:エミュ1"],
  );

  const snapshot = snapshotRunLaneState(state);
  assert.ok(snapshot.linesByLane["ios:シミュ1"].some((line) => line.includes("A")));
  assert.deepEqual(snapshot.linesByLane["android:エミュ1"], []);
});

test("dispatchWaiting は全体レーンに出る(保持者が読めたときだけ実行中を名乗る)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "dispatchWaiting", machine: "M1Max", position: 2, total: 3, elapsedSeconds: 0 },
    {
      kind: "dispatchWaiting", machine: "M1Max", position: 1, total: 2,
      holder: "issuer=taro pid=1234", elapsedSeconds: 60, limitSeconds: 900,
    },
  ]);

  const lines = actions.filter((a) => a.type === "line");
  assert.equal(lines.length, 2);
  assert.ok(lines.every((a) => a.laneId === OVERALL_LANE_ID));
  assert.ok(lines[0].text.includes("2/3"));
  assert.ok(
    !lines[0].text.includes("実行中"),
    `保持者が不明なのに占有を断定している: ${lines[0].text}`,
  );
  assert.ok(lines[1].text.includes("issuer=taro pid=1234"));
});

test("localDevicesWaiting は全体レーンに出る(順番待ちとは別の文言)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "localDevicesWaiting", elapsedSeconds: 0, limitSeconds: 900 },
  ]);
  const lines = actions.filter((a) => a.type === "line");
  assert.equal(lines.length, 1);
  assert.equal(lines[0].laneId, OVERALL_LANE_ID);
  assert.ok(lines[0].text.includes("ローカルのデバイス"), lines[0].text);
  assert.ok(!lines[0].text.includes("順番待ち"), lines[0].text);
});

test("手元のロックの順番待ち(machine: local)も全体レーンに既存の呼び方で出る", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    {
      kind: "dispatchWaiting", machine: "local", position: 1, total: 2,
      holder: "issuer=taro pid=1234", elapsedSeconds: 0, limitSeconds: 900,
    },
  ]);

  const lines = actions.filter((a) => a.type === "line");
  assert.equal(lines.length, 1);
  assert.equal(lines[0].laneId, OVERALL_LANE_ID);
  // 生の "local" を文言に出さない(呼び名は deviceOps.machineLocalLabel と同じ)
  assert.equal(lines[0].text, "  ⏳ ローカル の順番待ち: 1/2（実行中: issuer=taro pid=1234）");
});

test("worker フィールドが無いイベント(逐次実行)は全体レーン(OVERALL_LANE_ID)に集約される", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.T1", title: "タイトル" },
    { kind: "sceneStarted", scenario: "S.T1", scene: 1, sceneTitle: "シーン1" },
  ]);

  const lineActions = actions.filter((a) => a.type === "line");
  assert.ok(lineActions.length > 0);
  assert.ok(lineActions.every((a) => a.laneId === OVERALL_LANE_ID));

  const snapshot = snapshotRunLaneState(state);
  assert.deepEqual(
    snapshot.lanes.map((l) => l.id),
    [OVERALL_LANE_ID],
  );
  assert.equal(snapshot.lanes[0].name, overallLaneName());
});

test("worker 付きイベントはその worker id のレーンに振り分けられる", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    { kind: "scenarioStarted", scenario: "S.B", title: "B", worker: "ios:シミュ2" },
  ]);

  const lineActions = actions.filter((a) => a.type === "line");
  assert.deepEqual(
    lineActions.map((a) => a.laneId).sort(),
    ["ios:シミュ1", "ios:シミュ2"],
  );
});

test("scenarioStarted〜scenarioFinished の間、そのworkerは workerRunning:true になる", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    { kind: "scenarioFinished", scenario: "S.A", passed: true, worker: "ios:シミュ1" },
  ]);

  const runningActions = actions.filter((a) => a.type === "workerRunning");
  assert.deepEqual(
    runningActions.map((a) => [a.workerId, a.running]),
    [
      ["ios:シミュ1", true],
      ["ios:シミュ1", false],
    ],
  );
});

test("runStarted は cleared を出す", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{ kind: "runStarted" }]);
  assert.deepEqual(actions, [{ type: "cleared" }]);
});

// FM の供給元は hostMetrics ストリーム(host-metrics プロセス)に一本化されており、
test("親が結果を捨てた scenarioFinished は失敗ではなく破棄の理由を出す", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    { kind: "scenarioFinished", scenario: "S.A", passed: false, resultDiscardedReason: "a blank screen", worker: "ios:シミュ1" },
  ]);
  const text = JSON.stringify(actions);
  assert.ok(text.includes("a blank screen"), text);
  assert.ok(!text.includes("❌"), text);
});

// scenarioFinished の event.fm はレーン側では読まない(NDJSON の欄自体は他の受け手のため残る。
// model.ts の RunEvent.fm 参照)。ここでは event.fm があっても何も特別なアクションを出さない
// ことだけ確かめる(クラッシュしない・fmUsage 型のアクションを作らない)。
test("scenarioFinished の event.fm はレーンのアクションに現れない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    {
      kind: "scenarioFinished",
      scenario: "S.A",
      passed: true,
      worker: "ios:シミュ1",
      fm: { calls: 4, failures: 0, totalMs: 9532 },
    },
  ]);

  assert.equal(actions.filter((a) => a.type === "fmUsage").length, 0);
  assert.deepEqual(new Set(actions.map((a) => a.type)), new Set(["workerRunning", "line"]));
});

test("scenarioFinished(passed:true) の行には所要時間が付く", () => {
  const state = createRunLaneState();
  const actions = feed(
    state,
    [
      { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
      { kind: "scenarioFinished", scenario: "S.A", passed: true, worker: "ios:シミュ1" },
    ],
    { nowMs: (tick) => (tick === 0 ? 1000 : 1500) },
  );

  const finishLine = actions.find((a) => a.type === "line" && a.text.includes("成功"));
  assert.ok(finishLine);
  assert.match(finishLine.text, /\(500ms\)/);
});

test("scenarioFinished(notApplicableReason) の行は ⏭ スキップで、成功の行(✅)にならない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    {
      kind: "scenarioFinished",
      scenario: "S.A",
      passed: true,
      worker: "ios:シミュ1",
      notApplicableReason: "no biometrics",
    },
  ]);
  const lines = actions.filter((a) => a.type === "line").map((a) => a.text);
  assert.ok(lines.some((t) => t.includes("⏭") && t.includes("no biometrics")));
  assert.ok(!lines.some((t) => t.includes("✅")));
});

test("runStarted: cleared アクションでレーン・実行中状態・行が全てクリアされる", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [{ id: "ios:シミュ1", name: "シミュ1", platform: "ios", detail: "" }] },
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
  ]);
  assert.ok(snapshotRunLaneState(state).lanes.length > 0);

  const actions = feed(state, [{ kind: "runStarted", total: 1 }]);
  assert.deepEqual(actions, [{ type: "cleared" }]);

  const snapshot = snapshotRunLaneState(state);
  assert.deepEqual(snapshot.lanes, []);
  assert.deepEqual(snapshot.runningWorkers, []);
});

test("clearRunLaneLines: 行の控えだけ消し、レーン・実行中状態は残す(webview の作り直しで行が戻らない)", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [{ id: "ios:シミュ1", name: "シミュ1", platform: "ios", detail: "" }] },
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
  ]);
  assert.ok(Object.values(snapshotRunLaneState(state).linesByLane).some((lines) => lines.length > 0), "前提: 行がある");

  assert.deepEqual(clearRunLaneLines(state), [{ type: "linesCleared" }]);
  const snapshot = snapshotRunLaneState(state);
  assert.ok(Object.values(snapshot.linesByLane).every((lines) => lines.length === 0));
  assert.deepEqual(snapshot.lanes.map((lane) => lane.id), ["ios:シミュ1"]);
  assert.deepEqual(snapshot.runningWorkers, ["ios:シミュ1"]);

  feed(state, [{ kind: "scenarioFinished", scenario: "S.A", status: "passed", worker: "ios:シミュ1" }]);
  assert.ok(snapshotRunLaneState(state).linesByLane["ios:シミュ1"].length > 0, "続く行は同じレーンへ積まれる");
});

test("latestReportPaths: レーンごとに最後に終わったシナリオのレポートを並び順で返し、クリアで消える", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [
      { id: "ios:A", name: "A", platform: "ios", detail: "" },
      { id: "ios:B", name: "B", platform: "ios", detail: "" },
      { id: "ios:C", name: "C", platform: "ios", detail: "" },
    ] },
    { kind: "scenarioStarted", scenario: "S.1", title: "1", worker: "ios:A" },
    { kind: "scenarioFinished", scenario: "S.1", passed: true, worker: "ios:A", reportPath: "/r/a1.md" },
    { kind: "scenarioStarted", scenario: "S.2", title: "2", worker: "ios:A" },
    { kind: "scenarioFinished", scenario: "S.2", passed: false, worker: "ios:A", reportPath: "/r/a2.md" },
    { kind: "scenarioStarted", scenario: "S.3", title: "3", worker: "ios:B" },
    { kind: "scenarioFinished", scenario: "S.3", passed: true, worker: "ios:B", reportPath: "/r/b3.md" },
    // 再送の workersReady でもレポートは残る
    { kind: "workersReady", workers: [
      { id: "ios:A", name: "A", platform: "ios", detail: "" },
      { id: "ios:B", name: "B", platform: "ios", detail: "" },
    ] },
  ]);
  assert.deepEqual(latestReportPaths(state, ["ios:B", "ios:C", "nope", "ios:A"]), ["/r/b3.md", "/r/a2.md"]);
  clearRunLaneLines(state);
  assert.deepEqual(latestReportPaths(state, ["ios:A", "ios:B"]), []);
});

test("scenarioFinished の reportPath は行の後に reportLinked を出し、開いてよいパスになり、スナップショットにも載る", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "scenarioStarted", scenario: "S.1", title: "1", worker: "ios:A" },
    { kind: "scenarioFinished", scenario: "S.1", passed: false, worker: "ios:A", reportPath: "/r/a.md" },
  ]);
  const types = actions.map((a) => a.type);
  assert.ok(types.lastIndexOf("line") < types.indexOf("reportLinked"), "リンクは行の後");
  assert.deepEqual(actions.find((a) => a.type === "reportLinked"), { type: "reportLinked", laneId: "ios:A", path: "/r/a.md" });
  assert.equal(isKnownReportPath(state, "/r/a.md"), true);
  assert.equal(isKnownReportPath(state, "/etc/passwd"), false, "受け取っていないパスは開かない");
  assert.deepEqual(snapshotRunLaneState(state).reportPathsByLane["ios:A"], ["/r/a.md"]);
});

test("runFinished: 実行中のワーカーが全て workerRunning:false になり、runFinished アクションが発生する", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" },
    // scenarioFinished を受信しないまま runFinished が来た(クラッシュ相当)想定
  ]);

  const actions = feed(state, [{ kind: "runFinished", passed: 0, failed: 1, skipped: 0 }]);
  assert.ok(actions.some((a) => a.type === "workerRunning" && a.workerId === "ios:シミュ1" && !a.running));
  // 完了の集計(件数・所要)は運ばない —— 見出しの状況行を空に戻す合図だけ(ユーザー決定)
  const finished = actions.find((a) => a.type === "runFinished");
  assert.deepEqual(finished, { type: "runFinished" });
});

test("wipeStatus はログレーンにアクションを発生させない(タイルのバッジ表示専用)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{ kind: "wipeStatus", device: "エミュ1", phase: "stopping" }]);
  assert.deepEqual(actions, []);
});

test("forceEndRunLaneState: 実行中のワーカーを強制的に workerRunning:false にする(プロセス突然死の後始末)", () => {
  const state = createRunLaneState();
  feed(state, [{ kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:シミュ1" }]);

  const actions = forceEndRunLaneState(state);
  assert.deepEqual(actions, [{ type: "workerRunning", workerId: "ios:シミュ1", running: false }]);
  assert.deepEqual(snapshotRunLaneState(state).runningWorkers, []);

  // 既に running が無ければ何も起きない(冪等)
  assert.deepEqual(forceEndRunLaneState(state), []);
});

test("500行キャップ: レーンごとに最大500行で古い行から捨てられる(スナップショットで確認)", () => {
  const state = createRunLaneState();
  const events = [];
  for (let i = 0; i < MAX_LANE_LINES + 20; i += 1) {
    events.push({ kind: "log", scenario: "S.A", message: `line-${i}` });
  }
  feed(state, events);

  const snapshot = snapshotRunLaneState(state);
  const lines = snapshot.linesByLane[OVERALL_LANE_ID];
  assert.equal(lines.length, MAX_LANE_LINES);
  // 先頭20件が捨てられ、末尾が最新であること
  assert.ok(lines[0].includes("line-20"));
  assert.ok(lines[lines.length - 1].includes(`line-${MAX_LANE_LINES + 19}`));
});

test("log イベント: 空メッセージは行を追加しない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{ kind: "log", scenario: "S.A", message: "" }]);
  assert.deepEqual(actions, []);
});

test("paused イベント: レーン表示は不要なのでアクションが発生しない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "paused", scenario: "S.A", index: 1, description: "x", file: "a.swift", line: 1 },
  ]);
  assert.deepEqual(actions, []);
});

test("fixSuggestion: 修正提案の行(+ oldSelector→newSelector の行)が対応するレーンに追加される", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    {
      kind: "fixSuggestion",
      scenario: "S.A",
      description: 'tap "#old_id"',
      detail: "ロケータが変化した可能性があります",
      oldSelector: "#old_id",
      newSelector: "#new_id",
      worker: "ios:シミュ1",
    },
  ]);
  const lines = actions.filter((a) => a.type === "line");
  assert.equal(lines.length, 2);
  assert.ok(lines[0].text.includes("修正提案"));
  assert.ok(lines[1].text.includes("#old_id → #new_id"));
  assert.ok(lines.every((a) => a.laneId === "ios:シミュ1"));
});

test("統合: mock-runner.mjs(parallel パターン)の出力を NdjsonParser → reduceLaneEvent に通すと、レーン別の行と正しい実行中状態の遷移が得られる", async () => {
  const { actions } = await runMockThroughLanePipeline([
    "--pattern",
    "parallel",
    "--scenario",
    "並列.A",
    "--scenario",
    "並列.B",
  ]);

  const configured = actions.find((a) => a.type === "lanesConfigured");
  assert.ok(configured);
  assert.deepEqual(
    configured.lanes.map((l) => l.id),
    ["ios:シミュ1", "ios:シミュ2"],
  );

  const laneIdsWithLines = new Set(actions.filter((a) => a.type === "line").map((a) => a.laneId));
  assert.deepEqual([...laneIdsWithLines].sort(), ["ios:シミュ1", "ios:シミュ2"]);

  // 各ワーカーとも running:true → running:false の順で1回ずつ遷移する
  const runningByWorker = new Map();
  for (const a of actions.filter((a) => a.type === "workerRunning")) {
    const list = runningByWorker.get(a.workerId) ?? [];
    list.push(a.running);
    runningByWorker.set(a.workerId, list);
  }
  assert.deepEqual(runningByWorker.get("ios:シミュ1"), [true, false]);
  assert.deepEqual(runningByWorker.get("ios:シミュ2"), [true, false]);

  assert.deepEqual(actions.find((a) => a.type === "runFinished"), { type: "runFinished" });
});

/**
 * mock-runner.mjs を spawn し、stdout を NdjsonParser → reduceLaneEvent に通して発生した
 * LaneAction 全体を返す(monitorPanel.ts が組む配線の縮小版)。isRunEvent 相当の判別は
 * NdjsonParser が返す value の kind を素朴にチェックする(model.ts の isRunEvent を使ってもよいが、
 * このテストではモデルの網羅性より配線の確認を主眼にするため簡略化する)。
 */
function runMockThroughLanePipeline(mockArgs) {
  return new Promise((resolve, reject) => {
    const proc = spawn(process.execPath, [MOCK_RUNNER, ...mockArgs], {
      cwd: path.dirname(MOCK_RUNNER),
      stdio: ["ignore", "pipe", "pipe"],
    });

    const state = createRunLaneState();
    const actions = [];
    const parser = new NdjsonParser(
      (value) => {
        if (!value || typeof value !== "object" || typeof value.kind !== "string") {
          return;
        }
        actions.push(...reduceLaneEvent(state, value, Date.now()));
      },
      () => {
        // 非JSON行は無視する(このテストでは検証対象外)
      },
    );

    proc.stdout.on("data", (chunk) => parser.push(chunk));
    proc.on("error", reject);
    proc.on("close", () => {
      parser.end();
      resolve({ actions, state });
    });
  });
}

test("scenarioRequeued は担当ワーカーのレーンに 🔁 行を出す", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [{ id: "ios:シム1", name: "シム1", platform: "ios", detail: "" }] },
  ]);
  const actions = feed(state, [{
    kind: "scenarioRequeued", scenario: "Foo.S0010", worker: "ios:シム1",
    reason: "ブリッジ接続不能", attempt: 1, limit: 2,
  }]);
  const lineAction = actions.find((a) => a.type === "line");
  assert.ok(lineAction, "レーン行アクションが発生する");
  assert.ok(lineAction.text.includes("🔁"));
});

test("scenarioRequeued: 振り直されたワーカーは workerRunning:false になる(その worker の scenarioFinished は来ない)", () => {
  const state = createRunLaneState();
  feed(state, [
    { kind: "workersReady", workers: [
      { id: "ios:シム1", name: "シム1", platform: "ios", detail: "" },
      { id: "ios:シム2", name: "シム2", platform: "ios", detail: "" },
    ] },
    { kind: "scenarioStarted", scenario: "Foo.S0010", worker: "ios:シム1" },
  ]);
  const actions = feed(state, [{
    kind: "scenarioRequeued", scenario: "Foo.S0010", worker: "ios:シム1",
    reason: "ブリッジ接続不能", attempt: 1, limit: 2,
  }]);
  assert.deepEqual(
    actions.filter((a) => a.type === "workerRunning"),
    [{ type: "workerRunning", workerId: "ios:シム1", running: false }],
  );
  assert.equal(snapshotRunLaneState(state).runningWorkers.includes("ios:シム1"), false);

  // 別ワーカーでの再開は通常どおり実行中に戻る
  const restarted = feed(state, [{ kind: "scenarioStarted", scenario: "Foo.S0010", worker: "ios:シム2" }]);
  assert.deepEqual(
    restarted.filter((a) => a.type === "workerRunning"),
    [{ type: "workerRunning", workerId: "ios:シム2", running: true }],
  );
});

test("scenarioRequeued: worker 無し(逐次実行)では workerRunning を出さない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{
    kind: "scenarioRequeued", scenario: "Foo.S0010", reason: "r", attempt: 1, limit: 2,
  }]);
  assert.equal(actions.some((a) => a.type === "workerRunning"), false);
});

// workerDisplayLabel: TEST RESULTS の行頭(runHandler.ts)とレーン見出しの hover(laneLog.js)が
// 共有する表示名。**machine を落とすと同名デバイスの行が区別できない**(実プロファイル
// performance-android は M1Max と M1Ultra の両方に "Pixel 10…-01" を持つ)。
test("workerDisplayLabel: machine があれば machine/name、手元は name のまま", () => {
  assert.equal(workerDisplayLabel("Pixel 10-01", "M1Max"), "M1Max/Pixel 10-01");
  assert.equal(workerDisplayLabel("Pixel 10-01", "M1Ultra"), "M1Ultra/Pixel 10-01");
  assert.notEqual(
    workerDisplayLabel("Pixel 10-01", "M1Max"),
    workerDisplayLabel("Pixel 10-01", "M1Ultra"),
    "同名デバイスが別の機械に居るとき、表示名が同じになってはいけない",
  );
  assert.equal(workerDisplayLabel("Pixel 9-01", undefined), "Pixel 9-01");
});

// 全体レーン(worker を持たないイベントの受け皿)は workersReady で消えない。
// 実害 2026-09-09: 供給フェーズの進行が最初のワーカー合流で丸ごと消えていた
// (webview 側の同じ規則は webviewOverallLaneKept.test.mjs)。
test("workersReady: 全体レーンの行は消さない(供給フェーズの進行の受け皿)", () => {
  const state = createRunLaneState();
  feed(state, [{ kind: "log", message: "▶️ (3/8) Pixel 9-03: starting" }]);
  assert.deepEqual(snapshotRunLaneState(state).linesByLane[OVERALL_LANE_ID],
    ["  ▶️ (3/8) Pixel 9-03: starting"]);

  feed(state, [{ kind: "workersReady", workers: [
    { id: "android:M1Max/Pixel 10-01", name: "Pixel 10-01", platform: "android", detail: "", machine: "M1Max" },
  ] }]);
  const snapshot = snapshotRunLaneState(state);
  assert.deepEqual(snapshot.linesByLane[OVERALL_LANE_ID], ["  ▶️ (3/8) Pixel 9-03: starting"],
    "ワーカーが合流しても供給フェーズの行は残す");

  // 合流後に届いた行も同じレーンへ積まれる
  feed(state, [{ kind: "log", message: "✅ (3/8) Pixel 9-03: revived" }]);
  assert.equal(snapshotRunLaneState(state).linesByLane[OVERALL_LANE_ID].length, 2);
});

// worker を持たない log は見出しの状況行にも出す。デバイスを選択している間はレーン欄が
// 拡大表示に変わりログが出ない(ユーザー決定)ので、選択中の唯一の進行表示になる。
test("log: worker 無しは status アクションも出す / worker 付きは出さない", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{ kind: "log", message: "▶️ (3/8) Pixel 9-03: starting" }]);
  assert.deepEqual(actions.filter((a) => a.type === "status"),
    [{ type: "status", text: "▶️ (3/8) Pixel 9-03: starting" }]);

  const withWorker = feed(state, [
    { kind: "log", message: "ワーカーのログ", worker: "android:Pixel 9-01" },
  ]);
  assert.equal(withWorker.some((a) => a.type === "status"), false,
    "レーンに属す log は見出しを奪わない");
});

test("sceneFinished: skipped のシーンは ⚠️ とスキップ表記(成功の ✅ にしない)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "sceneFinished", scenario: "S.T1", scene: 1, sceneTitle: "実行", passed: true, skipped: false },
    { kind: "sceneFinished", scenario: "S.T1", scene: 2, sceneTitle: "飛ばした", passed: true, skipped: true },
  ]);
  const lines = actions.filter((a) => a.type === "line").map((a) => a.text);
  assert.equal(lines.length, 2);
  assert.match(lines[0], /✅/);
  assert.match(lines[1], /⚠️/);
  assert.doesNotMatch(lines[1], /✅/);
});

test("step にソースコメントがあればレーンの行はコメントで出す(無いステップは description のまま)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    {
      kind: "step", scenario: "S.T1", index: 5, section: "action", description: 'exist "#screen_home"',
      comment: "ホーム画面が表示されていること", status: "passed",
    },
    { kind: "step", scenario: "S.T1", index: 6, section: "action", description: 'tap "#ok"', status: "passed" },
  ]);
  const texts = actions.filter((a) => a.type === "line").map((a) => a.text);
  assert.deepEqual(texts, ["    ホーム画面が表示されていること", '    tap "#ok"']);
});

test("実行ログ: 節の初め(startsSection)に [section] の見出し、印は行末で ✅ は expectation の成功だけ", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "step", scenario: "S.T1", index: 1, section: "condition", startsSection: true, description: "launch", comment: "アプリを起動する", status: "passed" },
    { kind: "step", scenario: "S.T1", index: 2, section: "expectation", startsSection: true, description: "exist", comment: "ホーム画面が表示されていること", status: "passed" },
    { kind: "step", scenario: "S.T1", index: 3, section: "expectation", description: "textIs", comment: "題名がホーム", status: "passedViaFallback" },
    { kind: "step", scenario: "S.T1", index: 5, section: "action", startsSection: true, description: "tap", comment: "開く", status: "passed" },
    { kind: "step", scenario: "S.T1", index: 6, section: "action", description: "tap", comment: "押す", status: "failed", detail: "boom" },
    { kind: "step", scenario: "S.T1", index: 7, section: "action", description: "ifCanSelect", status: "skipped" },
  ]);
  assert.deepEqual(actions.filter((a) => a.type === "line").map((a) => a.text), [
    "  condition", "    アプリを起動する",
    "  expectation", "    ホーム画面が表示されていること ✅", "    題名がホーム ✅",
    "  action", "    開く", "    押す ❌", "     boom", "    ifCanSelect ⚠️",
  ]);
});

test("実行ログ: 失敗の理由の対処の行(改行の後ろ)も同じ字下げの別の行で出る(DR-283)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "step", scenario: "S.T1", index: 1, section: "action", startsSection: true, depth: 1, description: "tap", status: "failed", detail: "fact\nremedy" },
  ]);
  assert.deepEqual(actions.filter((a) => a.type === "line").map((a) => a.text), [
    "  action", "      tap ❌", "       fact", "       remedy",
  ]);
});

test("実行ログ: ホストが合成した失敗(index 0)も他のステップと同じ形(番号なし)", () => {
  const state = createRunLaneState();
  const actions = feed(state, [{ kind: "step", scenario: "S.T1", index: 0, description: "child exited", status: "failed" }]);
  assert.deepEqual(actions.filter((a) => a.type === "line").map((a) => a.text), ["  child exited ❌"]);
});

test("同じソース行の続き(continuesLine)の成功はレーンで前の行に畳む", () => {
  const state = createRunLaneState();
  const actions = feed(state, [
    { kind: "step", scenario: "S.T1", index: 3, section: "action", description: 'select "#r"', comment: "c", status: "passed" },
    { kind: "step", scenario: "S.T1", index: 4, section: "action", description: 'textIs "x"', comment: "c", continuesLine: true, status: "passed" },
  ]);
  assert.deepEqual(actions.filter((a) => a.type === "line").map((a) => a.text), ["    c"]);
});

test("step の file/line はそのステップの行(節の見出し・detail も)に付き、開いてよい位置になり、スナップショットにも載る", () => {
  const state = createRunLaneState();
  const src = { file: "TestProjects/P/scenarios/a.swift", line: 12 };
  const actions = feed(state, [
    { kind: "step", scenario: "S.T1", index: 1, section: "action", startsSection: true, description: "tap", status: "failed",
      detail: "boom", file: src.file, line: src.line, worker: "ios:A" },
    { kind: "step", scenario: "S.T1", index: 2, section: "action", description: "tap", status: "passed", worker: "ios:A" },
    { kind: "step", scenario: "S.T1", index: 3, section: "action", description: "tap", status: "passed", file: "x.swift", line: 0, worker: "ios:A" },
  ]);
  const lines = actions.filter((a) => a.type === "line");
  assert.deepEqual(lines.map((a) => a.source ?? null), [src, src, src, null, null], "file の無い・line が 0 のステップは位置なし");
  assert.equal(isKnownLaneSource(state, src), true);
  assert.equal(isKnownLaneSource(state, { file: src.file, line: 13 }), false, "受け取っていない位置は開かない");
  assert.equal(isKnownLaneSource(state, { file: "/etc/passwd", line: 1 }), false);
  assert.deepEqual(snapshotRunLaneState(state).sourcesByLane["ios:A"], [src, src, src, null, null]);
  clearRunLaneLines(state);
  assert.equal(isKnownLaneSource(state, src), false, "クリアした後は開かない");
  assert.deepEqual(snapshotRunLaneState(state).sourcesByLane["ios:A"], []);
});

test("拡張が起こした run の行は run の鍵を持ち、終わって結果の置き場が分かったら開ける(キャンセルの run は開けない)", () => {
  const state = createRunLaneState();
  feed(state, [{ kind: "scenarioStarted", scenario: "S.0", title: "0", worker: "ios:A" }]);
  beginLaneRun(state, 7);
  const actions = feed(state, [{ kind: "scenarioStarted", scenario: "S.1", title: "1", worker: "ios:A" }]);
  const keys = actions.filter((a) => a.type === "line").map((a) => a.runKey);
  assert.ok(keys.length > 0 && keys.every((k) => k === keys[0] && typeof k === "string"), "run の行は同じ鍵");
  const key = keys[0];
  assert.equal(snapshotRunLaneState(state).runKeysByLane["ios:A"][0], null, "run の前の行は鍵なし");
  assert.equal(resolveLaneRun(state, key), "running", "終わるまでは開けない(まだ終わっていない)");
  endLaneRun(state, 7, { project: "P", runID: "20261206-x" });
  assert.deepEqual(resolveLaneRun(state, key), { project: "P", runID: "20261206-x" });
  assert.equal(resolveLaneRun(state, "local:999"), undefined, "知らない鍵は解かない");
  const after = feed(state, [{ kind: "scenarioStarted", scenario: "S.2", title: "2", worker: "ios:A" }]);
  assert.ok(after.filter((a) => a.type === "line").every((a) => a.runKey === undefined), "終わった後の行は鍵なし");
  assert.ok(snapshotRunLaneState(state).runKeysByLane["ios:A"].includes(key));

  beginLaneRun(state, 8);
  feed(state, [{ kind: "scenarioStarted", scenario: "S.3", title: "3", worker: "ios:A" }]);
  endLaneRun(state, 8, undefined);
  assert.equal(resolveLaneRun(state, "local:8"), "noResult", "結果の置き場の無い run(キャンセル・dry-run)は開けないと言える");
  beginLaneRun(state, 9);
  clearRunLaneLines(state);
  assert.deepEqual(snapshotRunLaneState(state).runKeysByLane["ios:A"], []);
  assert.equal(resolveLaneRun(state, key), undefined, "クリアした後は鍵を捨てる");
  assert.equal(resolveLaneRun(state, "local:9"), "running", "実行中の run の鍵は残す(続く行が付ける)");
});

test("代役の印: レーンの結果の行は使ったシナリオだけに付く", () => {
  const stubUsage = { stubs: 0, fakes: ["Shop"], stubReplies: 0, fakeReplies: 1, realReplies: 0 };
  const text = (extra) => JSON.stringify(feed(createRunLaneState(), [
    { kind: "scenarioStarted", scenario: "S.A", title: "A", worker: "ios:1" },
    { kind: "scenarioFinished", scenario: "S.A", passed: true, worker: "ios:1", ...extra },
  ]));
  assert.ok(text({ stubUsage }).includes(" [FAKE]"), text({ stubUsage }));
  assert.ok(!text({}).includes("[FAKE]"), text({}));
});
