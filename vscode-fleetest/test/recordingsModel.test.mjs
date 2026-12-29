// recordingsModel.test.mjs
// recordingsModel.ts(offsetMsForWallClock/isRecordingIndex/firstRecordingEntryByKey/
// extractScenarioFailureSource/buildRecordingErrorEntries/extractScenarioTreeSource/
// buildRecordingTree/groupTreeByClass)のユニットテスト。
//
// 契約(v2): recordings/index.json は schemaVersion:2、1エントリ=1シナリオ(scenarioID)の mp4。
// オフセット計算・動画対応は worker ではなく scenarioID でマッチする(同一 scenarioID が複数
// あれば最初にマッチしたエントリを使う。firstRecordingEntryByKey)。

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  buildRecordingErrorEntries,
  buildRecordingTree,
  buildScenarioDevices,
  deviceNameFromWorker,
  firstRecordingEntryByKey,
  groupTreeByClass,
  extractScenarioFailureSource,
  extractScenarioTreeSource,
  isRecordingIndex,
  offsetMsForWallClock,
} from "../src/recordingsModel";

function recordingFor(scenarioID, overrides = {}) {
  return {
    scenarioID,
    worker: "ios:iPhone 16",
    platform: "ios",
    file: `recordings/${scenarioID}.mp4`,
    segments: [{ startedAt: "2026-07-23T15:55:00Z", durationMs: 3600000 }],
    ...overrides,
  };
}

test("offsetMsForWallClock: 単一セグメント内の時刻はセグメント先頭からの差分", () => {
  const segments = [{ startedAt: "2026-07-23T00:00:00.000Z", durationMs: 60000 }];
  const offset = offsetMsForWallClock(segments, "2026-07-23T00:00:10.000Z");
  assert.equal(offset, 10000);
});

test("offsetMsForWallClock: 複数セグメントの2番目に入る時刻は先行セグメント長+差分", () => {
  const segments = [
    { startedAt: "2026-07-23T00:00:00.000Z", durationMs: 60000 }, // 0:00〜1:00
    { startedAt: "2026-07-23T00:01:05.000Z", durationMs: 60000 }, // 欠落5秒後、1:05〜2:05
  ];
  const offset = offsetMsForWallClock(segments, "2026-07-23T00:01:15.000Z");
  assert.equal(offset, 60000 + 10000);
});

test("offsetMsForWallClock: セグメント間の欠落(録画されていない区間)に落ちる時刻は次セグメント先頭", () => {
  const segments = [
    { startedAt: "2026-07-23T00:00:00.000Z", durationMs: 60000 }, // 〜0:01:00
    { startedAt: "2026-07-23T00:01:05.000Z", durationMs: 60000 }, // 0:01:05〜
  ];
  // 0:01:02 は前セグメント終了(0:01:00)後・次セグメント開始(0:01:05)前の欠落。
  const offset = offsetMsForWallClock(segments, "2026-07-23T00:01:02.000Z");
  assert.equal(offset, 60000);
});

test("offsetMsForWallClock: 全区間より前の時刻は0にclampする", () => {
  const segments = [{ startedAt: "2026-07-23T00:00:00.000Z", durationMs: 60000 }];
  const offset = offsetMsForWallClock(segments, "2026-07-22T23:59:00.000Z");
  assert.equal(offset, 0);
});

test("offsetMsForWallClock: 全区間より後の時刻は総尺にclampする", () => {
  const segments = [
    { startedAt: "2026-07-23T00:00:00.000Z", durationMs: 60000 },
    { startedAt: "2026-07-23T00:01:05.000Z", durationMs: 30000 },
  ];
  const offset = offsetMsForWallClock(segments, "2026-07-23T00:10:00.000Z");
  assert.equal(offset, 90000);
});

test("offsetMsForWallClock: segments が空なら0", () => {
  assert.equal(offsetMsForWallClock([], "2026-07-23T00:00:00.000Z"), 0);
});

// ---- isRecordingIndex(v2契約) ----

test("isRecordingIndex: schemaVersion:2 かつ scenarioID 込みの正常な値をtrueと判定する", () => {
  const value = {
    schemaVersion: 2,
    recordings: [
      {
        scenarioID: "クラス名.S0010",
        worker: "ios:iPhone 17 Pro(iOS 27.0)-01",
        platform: "ios",
        file: "recordings/クラス名-S0010.mp4",
        segments: [{ startedAt: "2026-07-23T12:34:56.789Z", durationMs: 180000 }],
      },
    ],
  };
  assert.equal(isRecordingIndex(value), true);
});

test("isRecordingIndex: schemaVersion が2以外(v1等)はfalse(一覧に出さない)", () => {
  const v1Style = {
    schemaVersion: 1,
    recordings: [
      { worker: "ios:iPhone 16", platform: "ios", file: "f.mp4", segments: [] },
    ],
  };
  assert.equal(isRecordingIndex(v1Style), false);
  assert.equal(isRecordingIndex({ schemaVersion: 3, recordings: [] }), false);
  assert.equal(isRecordingIndex({ recordings: [] }), false); // schemaVersion 欠落
});

test("isRecordingIndex: recordings が空配列でもtrue(全滅runでindex.jsonが書かれる契約)", () => {
  assert.equal(isRecordingIndex({ schemaVersion: 2, recordings: [] }), true);
});

test("isRecordingIndex: clipsAttempted/clipsFailed が正しい型ならtrue", () => {
  assert.equal(
    isRecordingIndex({
      schemaVersion: 2,
      recordings: [],
      clipsAttempted: 24,
      clipsFailed: 18,
    }),
    true,
  );
});

test("isRecordingIndex: clipsAttempted/clipsFailed の型が違ってもindex全体は無効にしない", () => {
  assert.equal(
    isRecordingIndex({
      schemaVersion: 2,
      recordings: [],
      clipsAttempted: "24",
      clipsFailed: null,
    }),
    true,
  );
});

test("isRecordingIndex: scenarioID/platform 不正・segments欠落はfalse", () => {
  assert.equal(
    isRecordingIndex({ schemaVersion: 2, recordings: [{ worker: "w", platform: "ios", file: "f", segments: [] }] }), // scenarioID 欠落
    false,
  );
  assert.equal(
    isRecordingIndex({
      schemaVersion: 2,
      recordings: [{ scenarioID: "S1", worker: "w", platform: "mac", file: "f", segments: [] }],
    }),
    false,
  );
  assert.equal(
    isRecordingIndex({ schemaVersion: 2, recordings: [{ scenarioID: "S1", worker: "w", platform: "ios", file: "f" }] }),
    false,
  );
  assert.equal(isRecordingIndex(null), false);
  assert.equal(isRecordingIndex("x"), false);
});

// ---- firstRecordingEntryByKey ----

test("firstRecordingEntryByKey: 同一scenarioIDが複数あれば最初にマッチしたエントリを採用する(revive再実行)", () => {
  const recordings = [
    recordingFor("S1", { file: "recordings/S1-attempt1.mp4" }),
    recordingFor("S1", { file: "recordings/S1-attempt2.mp4" }), // revive再実行の2件目
    recordingFor("S2"),
  ];
  const map = firstRecordingEntryByKey(recordings);
  assert.equal(map.get("S1|ios:iPhone 16").file, "recordings/S1-attempt1.mp4");
  assert.equal(map.get("S2|ios:iPhone 16").file, "recordings/S2.mp4");
  assert.equal(map.size, 2);
});

test("extractScenarioFailureSource: passed:trueはnull(除外対象)", () => {
  assert.equal(
    extractScenarioFailureSource({ scenarioID: "S1", startedAt: "2026-07-23T00:00:00Z", passed: true }),
    null,
  );
});

test("extractScenarioFailureSource: failedSteps/errorLogsが両方無い失敗レコードはnull", () => {
  assert.equal(
    extractScenarioFailureSource({ scenarioID: "S1", startedAt: "2026-07-23T00:00:00Z", passed: false }),
    null,
  );
});

test("extractScenarioFailureSource: 必須フィールド欠落はnull", () => {
  assert.equal(extractScenarioFailureSource({ startedAt: "2026-07-23T00:00:00Z" }), null);
  assert.equal(extractScenarioFailureSource(null), null);
});

test("extractScenarioFailureSource: failedSteps.atの有無を保持する(古い記録はatキー無し)", () => {
  const source = extractScenarioFailureSource({
    scenarioID: "S1",
    worker: "ios:iPhone 16",
    startedAt: "2026-07-23T00:00:00Z",
    passed: false,
    failedSteps: [
      { description: "assertion failed", sceneTitle: "Login", detail: "expected true", at: "2026-07-23T00:00:05Z" },
      { description: "no at field" },
    ],
  });
  assert.equal(source.failedSteps.length, 2);
  assert.equal(source.failedSteps[0].at, "2026-07-23T00:00:05Z");
  assert.equal(source.failedSteps[1].at, null);
});

test("extractScenarioFailureSource: failedSteps の scene/index を抽出(欠落は null)", () => {
  const source = extractScenarioFailureSource({
    scenarioID: "S", startedAt: "2026-07-23T00:00:00.000Z", worker: "ios:A", passed: false,
    failedSteps: [
      { scene: 3, index: 7, description: "tap" },
      { description: "no-position" },
    ],
  });
  assert.equal(source.failedSteps[0].scene, 3);
  assert.equal(source.failedSteps[0].index, 7);
  assert.equal(source.failedSteps[1].scene, null);
  assert.equal(source.failedSteps[1].index, null);
});

// ---- buildRecordingErrorEntries(scenarioID の録画セグメントでオフセット計算) ----

test("buildRecordingErrorEntries: failedStepsをステップ単位でオフセット計算する(そのシナリオのクリップsegmentsを使う)", () => {
  const recordings = [recordingFor("S1", { segments: [{ startedAt: "2026-07-23T00:00:00Z", durationMs: 60000 }] })];
  const scenarios = [
    extractScenarioFailureSource({
      scenarioID: "S1",
      worker: "ios:iPhone 16",
      startedAt: "2026-07-23T00:00:00Z",
      passed: false,
      failedSteps: [{ description: "boom", at: "2026-07-23T00:00:10Z" }],
    }),
  ];
  const entries = buildRecordingErrorEntries(scenarios, recordings);
  assert.equal(entries.length, 1);
  assert.equal(entries[0].offsetMs, 10000);
  assert.equal(entries[0].description, "boom");
});

test("buildRecordingErrorEntries: failedStepsが空でerrorLogsのみはシナリオ1行(位置はstartedAt)", () => {
  const recordings = [recordingFor("S2", { segments: [{ startedAt: "2026-07-23T00:00:00Z", durationMs: 60000 }] })];
  const scenarios = [
    extractScenarioFailureSource({
      scenarioID: "S2",
      worker: "android:Pixel 9",
      startedAt: "2026-07-23T00:00:20Z",
      passed: false,
      errorLogs: ["❌ bridge timeout", "⚠️ retry exhausted"],
    }),
  ];
  const entries = buildRecordingErrorEntries(scenarios, recordings);
  assert.equal(entries.length, 1);
  assert.equal(entries[0].offsetMs, 20000);
  assert.equal(entries[0].description, "❌ bridge timeout\n⚠️ retry exhausted");
});

test("buildRecordingErrorEntries: at昇順にソートする", () => {
  const recordings = [
    recordingFor("S-late", { segments: [{ startedAt: "2026-07-23T00:00:00Z", durationMs: 120000 }] }),
    recordingFor("S-early", { segments: [{ startedAt: "2026-07-23T00:00:00Z", durationMs: 120000 }] }),
  ];
  const scenarios = [
    extractScenarioFailureSource({
      scenarioID: "S-late",
      worker: "ios:iPhone 16",
      startedAt: "2026-07-23T00:00:00Z",
      passed: false,
      failedSteps: [{ description: "later", at: "2026-07-23T00:01:00Z" }],
    }),
    extractScenarioFailureSource({
      scenarioID: "S-early",
      worker: "ios:iPhone 16",
      startedAt: "2026-07-23T00:00:00Z",
      passed: false,
      failedSteps: [{ description: "earlier", at: "2026-07-23T00:00:10Z" }],
    }),
  ];
  const entries = buildRecordingErrorEntries(scenarios, recordings);
  assert.deepEqual(entries.map((e) => e.scenarioID), ["S-early", "S-late"]);
});

test("buildRecordingErrorEntries: scenarioID に対応する録画が無ければoffsetMsは0", () => {
  const scenarios = [
    extractScenarioFailureSource({
      scenarioID: "S3",
      worker: "ios:Unknown Device",
      startedAt: "2026-07-23T00:00:20Z",
      passed: false,
      errorLogs: ["❌ no recording"],
    }),
  ];
  const entries = buildRecordingErrorEntries(scenarios, []);
  assert.equal(entries[0].offsetMs, 0);
});

test("buildRecordingErrorEntries: revive再実行で同一scenarioIDが複数あっても最初のエントリのsegmentsを使う", () => {
  const recordings = [
    recordingFor("S1", { segments: [{ startedAt: "2026-07-23T00:00:00Z", durationMs: 60000 }] }), // 最初の試行
    recordingFor("S1", { segments: [{ startedAt: "2026-07-23T09:00:00Z", durationMs: 60000 }] }), // revive後の試行
  ];
  const scenarios = [
    extractScenarioFailureSource({
      scenarioID: "S1",
      worker: "ios:iPhone 16",
      startedAt: "2026-07-23T00:00:05Z",
      passed: false,
      failedSteps: [{ description: "boom" }], // at 無し → startedAt にフォールバック
    }),
  ];
  const entries = buildRecordingErrorEntries(scenarios, recordings);
  // 最初のエントリ(00:00:00開始)基準なら 5000ms。2件目(09:00:00開始)基準ならt<startで0になるため区別できる。
  assert.equal(entries[0].offsetMs, 5000);
});

test("buildRecordingErrorEntries: scene/stepIndex がフィルター照合用に載る(errorLogs 行は null)", () => {
  const recordings = [recordingFor("S1"), recordingFor("S2")];
  const scenarios = [
    { scenarioID: "S1", worker: "ios:A", startedAt: "2026-07-23T15:55:01.000Z",
      failedSteps: [{ scene: 2, index: 5, sceneTitle: "シーン名", description: "tap", detail: null,
                      at: "2026-07-23T15:55:10.000Z" }],
      errorLogs: [] },
    { scenarioID: "S2", worker: "ios:A", startedAt: "2026-07-23T15:55:20.000Z",
      failedSteps: [], errorLogs: ["❌ boom"] },
  ];
  const entries = buildRecordingErrorEntries(scenarios, recordings);
  assert.equal(entries.length, 2);
  assert.equal(entries[0].scene, 2);
  assert.equal(entries[0].stepIndex, 5);
  assert.equal(entries[1].scene, null);
  assert.equal(entries[1].stepIndex, null);
});

// ---- extractScenarioTreeSource ----

test("extractScenarioTreeSource: 正常な値を読み取る(timeline/scenes込み)", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "Login",
    worker: "ios:iPhone 16",
    startedAt: "2026-07-23T15:55:30Z",
    passed: true,
    scenes: [{ scene: 1, title: "ログインできる", passed: true, durationMs: 4000 }],
    timeline: [
      {
        scene: 1,
        sceneTitle: "ログインできる",
        index: 3,
        description: 'tap "#btn"',
        status: "passed",
        at: "2026-07-23T15:55:34.642Z",
        durationMs: 1300,
      },
    ],
  });
  assert.equal(source.scenarioID, "Login");
  assert.equal(source.passed, true);
  assert.equal(source.scenePassed.get(1), true);
  assert.equal(source.timeline.length, 1);
  assert.equal(source.timeline[0].description, 'tap "#btn"');
});

test("extractScenarioTreeSource: scenarioID/startedAt が読めなければnull", () => {
  assert.equal(extractScenarioTreeSource({ startedAt: "2026-07-23T00:00:00Z" }), null);
  assert.equal(extractScenarioTreeSource({ scenarioID: "S1" }), null);
  assert.equal(extractScenarioTreeSource(null), null);
});

test("extractScenarioTreeSource: timeline/scenes 欠落は空(古い記録との互換)。passed 欠落は false 扱い", () => {
  const source = extractScenarioTreeSource({ scenarioID: "S1", startedAt: "2026-07-23T00:00:00Z" });
  assert.deepEqual(source.timeline, []);
  assert.equal(source.scenePassed.size, 0);
  assert.equal(source.passed, false);
});

test("extractScenarioTreeSource: timeline 要素は index/description/status が揃わないものをスキップする", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "S1",
    startedAt: "2026-07-23T00:00:00Z",
    timeline: [
      { index: 0, description: "ok", status: "passed" },
      { index: 1, description: "no status" },
      "not-an-object",
      { index: 2, status: "passed" }, // description 無し
    ],
  });
  assert.equal(source.timeline.length, 1);
  assert.equal(source.timeline[0].index, 0);
});

// ---- buildRecordingTree(1エントリ=1シナリオのクリップ。シナリオのoffsetMsは常に0) ----

test("buildRecordingTree: timeline が無い記録はシナリオノードのみ(scenes:[])。offsetMsは常に0(クリップ先頭)", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "OldScenario",
    startedAt: "2026-07-23T15:55:10Z",
    passed: true,
  });
  const tree = buildRecordingTree([source], [recordingFor("OldScenario")]);
  assert.equal(tree.length, 1);
  assert.deepEqual(tree[0].scenes, []);
  assert.equal(tree[0].status, "passed");
  assert.equal(tree[0].offsetMs, 0);
});

test("buildRecordingTree: timeline ありはシーン→ステップの階層を構築する", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "Login",
    startedAt: "2026-07-23T15:55:00Z",
    passed: true,
    timeline: [
      { scene: 1, sceneTitle: "ログインできる", index: 0, description: "tap #email", status: "passed", at: "2026-07-23T15:55:01Z" },
      { scene: 1, sceneTitle: "ログインできる", index: 1, description: "tap #btn", status: "passed", at: "2026-07-23T15:55:02Z" },
      { scene: 2, sceneTitle: "ホームに戻る", index: 2, description: "tap #back", status: "passed", at: "2026-07-23T15:55:05Z" },
    ],
  });
  const tree = buildRecordingTree([source], [recordingFor("Login")]);
  assert.equal(tree[0].offsetMs, 0);
  assert.equal(tree[0].scenes.length, 2);
  assert.equal(tree[0].scenes[0].scene, 1);
  assert.equal(tree[0].scenes[0].sceneTitle, "ログインできる");
  assert.equal(tree[0].scenes[0].steps.length, 2);
  assert.equal(tree[0].scenes[0].steps[1].description, "tap #btn");
  assert.equal(tree[0].scenes[1].scene, 2);
  assert.equal(tree[0].scenes[1].steps.length, 1);
});

test("buildRecordingTree: ステップ開始壁時計は at-durationMs、無ければ at、無ければシーン最初のat、無ければシナリオstartedAt", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "S1",
    startedAt: "2026-07-23T15:55:00Z",
    passed: true,
    timeline: [
      // at - durationMs: 15:55:01 - 1000ms = 15:55:00 → offset 0s
      { scene: 1, index: 0, description: "a", status: "passed", at: "2026-07-23T15:55:01Z", durationMs: 1000 },
      // durationMs 無し: at をそのまま使う → offset 3s
      { scene: 1, index: 1, description: "b", status: "passed", at: "2026-07-23T15:55:03Z" },
      // at 無し: シーン内で at を持つ最初のステップ(index0のat=15:55:01)にフォールバック → offset 1s
      { scene: 1, index: 2, description: "c", status: "passed" },
      // シーン2は at を持つステップが無い → シナリオ startedAt(15:55:00)にフォールバック → offset 0s
      { scene: 2, index: 3, description: "d", status: "passed" },
    ],
  });
  const tree = buildRecordingTree([source], [recordingFor("S1")]);
  const [scene1, scene2] = tree[0].scenes;
  assert.equal(scene1.steps[0].offsetMs, 0);
  assert.equal(scene1.steps[1].offsetMs, 3000);
  assert.equal(scene1.steps[2].offsetMs, 1000);
  assert.equal(scene2.steps[0].offsetMs, 0);
});

test("buildRecordingTree: シーンの合否は配下のfailedで決まり、シナリオはシーンのfailedで決まる", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "S1",
    startedAt: "2026-07-23T15:55:00Z",
    passed: false,
    timeline: [
      { scene: 1, index: 0, description: "a", status: "passed", at: "2026-07-23T15:55:01Z" },
      { scene: 2, index: 1, description: "b", status: "failed", at: "2026-07-23T15:55:02Z" },
      { scene: 2, index: 2, description: "c", status: "skipped", at: "2026-07-23T15:55:03Z" },
    ],
  });
  const tree = buildRecordingTree([source], [recordingFor("S1")]);
  const [scene1, scene2] = tree[0].scenes;
  assert.equal(scene1.status, "passed");
  assert.equal(scene1.steps[0].status, "passed");
  assert.equal(scene2.status, "failed");
  assert.equal(scene2.steps[0].status, "failed");
  assert.equal(scene2.steps[1].status, "other"); // "skipped" は passed/failed どちらでもない
  assert.equal(tree[0].status, "failed"); // 配下(scene2)が failed
});

test("buildRecordingTree: 配下に failed が無ければ scenes[].passed を優先してシーンの合否を決める", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "S1",
    startedAt: "2026-07-23T15:55:00Z",
    passed: false,
    scenes: [{ scene: 1, title: "t", passed: false }],
    timeline: [{ scene: 1, index: 0, description: "a", status: "passed", at: "2026-07-23T15:55:01Z" }],
  });
  const tree = buildRecordingTree([source], [recordingFor("S1")]);
  assert.equal(tree[0].scenes[0].status, "failed"); // ステップは passed だが scenes[].passed:false を優先
});

test("buildRecordingTree: startedAt 昇順に並べ替える", () => {
  const late = extractScenarioTreeSource({ scenarioID: "Late", startedAt: "2026-07-23T15:56:00Z", passed: true });
  const early = extractScenarioTreeSource({ scenarioID: "Early", startedAt: "2026-07-23T15:55:00Z", passed: true });
  const tree = buildRecordingTree([late, early], [recordingFor("Late"), recordingFor("Early")]);
  assert.deepEqual(tree.map((s) => s.scenarioID), ["Early", "Late"]);
});

test("buildRecordingTree: 対応する録画エントリが無いシナリオもクリップ先頭(offset0)で成立する", () => {
  const source = extractScenarioTreeSource({ scenarioID: "NoRecording", startedAt: "2026-07-23T15:55:00Z", passed: true });
  const tree = buildRecordingTree([source], []);
  assert.equal(tree[0].offsetMs, 0);
});

// ---- groupTreeByClass ----

test("groupTreeByClass: クラス名(最後のドットまで)でグルーピングし、初出順・failed 伝搬を保つ", () => {
  const scenario = (id, status) => ({
    key: id, scenarioID: id, title: null, startedAt: "2026-07-23T00:00:00Z", status, offsetMs: 0, scenes: [],
  });
  const grouped = groupTreeByClass([
    scenario("クラスA.S0010", "passed"),
    scenario("クラスB.S0010", "passed"),
    scenario("クラスA.S0020", "failed"),
    scenario("ドット無しID", "passed"),
  ]);
  assert.deepEqual(grouped.map((c) => c.classID), ["クラスA", "クラスB", "ドット無しID"]);
  assert.deepEqual(grouped[0].scenarios.map((s) => s.method), ["S0010", "S0020"]);
  assert.equal(grouped[0].status, "failed"); // 配下に failed があれば failed
  assert.equal(grouped[1].status, "passed");
  assert.equal(grouped[2].scenarios[0].method, "ドット無しID");
});

test("groupTreeByClass: firstKey はクラス内最初のシナリオの scenarioID", () => {
  const scenario = (id) => ({
    key: id, scenarioID: id, title: null, startedAt: "2026-07-23T00:00:00Z", status: "passed", offsetMs: 0, scenes: [],
  });
  const grouped = groupTreeByClass([scenario("クラスA.S0010"), scenario("クラスA.S0020")]);
  assert.equal(grouped[0].firstKey, "クラスA.S0010");
});

// ---- 実行デバイス(worker ラベル) ----

const deviceEntry = (scenarioID, worker, platform) => ({
  scenarioID, worker, platform, file: `recordings/${scenarioID}.mp4`,
  segments: [{ startedAt: "2026-07-23T00:00:00.000Z", durationMs: 1000 }],
});

test("deviceNameFromWorker: <platform>: 接頭辞だけを落とす", () => {
  assert.equal(deviceNameFromWorker("ios:iPhone 17 Pro(iOS 27.0)-01", "ios"), "iPhone 17 Pro(iOS 27.0)-01");
  assert.equal(
    deviceNameFromWorker("android:Pixel 10(Android 16(API 36) / arm64-v8a)-02", "android"),
    "Pixel 10(Android 16(API 36) / arm64-v8a)-02",
  );
  // 名前の側にコロンがあっても、落とすのは先頭の接頭辞1つだけ
  assert.equal(deviceNameFromWorker("ios:名前:付き", "ios"), "名前:付き");
});

test("deviceNameFromWorker: 接頭辞の無い古い記録は丸ごと名前として返す", () => {
  // 実データに残っている形(ホストのポートが後ろに付き、platform が先頭に来ない)
  assert.equal(
    deviceNameFromWorker("iPhone 17 Pro(iOS 27.0)-01(ios:8100)", "ios"),
    "iPhone 17 Pro(iOS 27.0)-01(ios:8100)",
  );
  // platform 欄と食い違う接頭辞も落とさない(名前の一部かもしれないため)
  assert.equal(deviceNameFromWorker("android:Pixel 9", "ios"), "android:Pixel 9");
});

test("buildScenarioDevices: scenarioID ごとに最初のエントリの台を返す", () => {
  const devices = buildScenarioDevices([
    deviceEntry("A.S0010", "ios:iPhone 16", "ios"),
    deviceEntry("A.S0010", "ios:iPhone 16", "ios"), // revive 再実行 → 最初の1件
    deviceEntry("A.S0010", "ios:iPhone 17", "ios"), // --broadcast は別の実行
    deviceEntry("A.S0020", "android:Pixel 9", "android"),
  ]);
  assert.deepEqual(devices, [
    { key: "A.S0010|ios:iPhone 16", scenarioID: "A.S0010", platform: "ios", device: "iPhone 16", machine: null },
    { key: "A.S0010|ios:iPhone 17", scenarioID: "A.S0010", platform: "ios", device: "iPhone 17", machine: null },
    { key: "A.S0020|android:Pixel 9", scenarioID: "A.S0020", platform: "android", device: "Pixel 9", machine: null },
  ]);
});

test("buildScenarioDevices: machine を渡すと各シナリオに焼き込む(束ねたセッションの判別に使う)", () => {
  assert.deepEqual(buildScenarioDevices([deviceEntry("A.S0010", "ios:iPhone 16", "ios")], "M1Ultra"), [
    { key: "A.S0010|ios:iPhone 16", scenarioID: "A.S0010", platform: "ios", device: "iPhone 16", machine: "M1Ultra" },
  ]);
});

test("buildRecordingTree: scenes[].skipped の scene は passed でなく中立(other)。実行された scene は緑のまま", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "Aborted",
    startedAt: "2026-07-23T15:55:00Z",
    passed: false,
    scenes: [
      { scene: 1, title: "実行", passed: false },
      { scene: 2, title: "飛ばした", passed: true, skipped: true },
      { scene: 3, title: "古い形", passed: true },
    ],
    timeline: [
      { scene: 1, index: 0, description: "tap #a", status: "failed", at: "2026-07-23T15:55:01Z" },
      { scene: 2, index: 1, description: "skipped the body of scene 2", status: "skipped", at: "2026-07-23T15:55:02Z" },
      { scene: 3, index: 2, description: "tap #c", status: "passed", at: "2026-07-23T15:55:03Z" },
    ],
  });
  assert.deepEqual([...source.sceneSkipped], [2]);
  const tree = buildRecordingTree([source], [recordingFor("Aborted")]);
  assert.deepEqual(tree[0].scenes.map((s) => s.status), ["failed", "other", "passed"]);
  assert.equal(tree[0].status, "failed");
});

test("extractScenarioTreeSource: skipped 欄の無い古い記録は sceneSkipped が空", () => {
  const source = extractScenarioTreeSource({
    scenarioID: "Old", startedAt: "2026-07-23T00:00:00Z", passed: true,
    scenes: [{ scene: 1, title: "t", passed: true }],
  });
  assert.equal(source.sceneSkipped.size, 0);
});

test("ソースコメントがあるステップは、エラー一覧とステップツリーにコメントだけを出す(無いステップはコマンドのまま)", () => {
  const failure = extractScenarioFailureSource({
    scenarioID: "S", startedAt: "2026-07-23T00:00:00.000Z", worker: "ios:A", passed: false,
    failedSteps: [
      { index: 7, description: 'exist "#btn_add_to_cart"', comment: "カートに追加ボタンが表示されていること" },
      { index: 8, description: 'tap "#ok"' },
    ],
  });
  assert.deepEqual(failure.failedSteps.map((s) => s.description),
    ["カートに追加ボタンが表示されていること", 'tap "#ok"']);
  const tree = extractScenarioTreeSource({
    scenarioID: "S", worker: "ios:A", startedAt: "2026-07-23T00:00:00Z", passed: true,
    timeline: [
      { index: 5, description: 'exist "#screen_home"', comment: "ホーム画面が表示されていること", status: "passed" },
      { index: 6, description: 'tap "#ok"', status: "passed" },
    ],
  });
  assert.deepEqual(tree.timeline.map((s) => s.description), ["ホーム画面が表示されていること", 'tap "#ok"']);
});

test("extractScenarioTreeSource: 同じソース行の続き(continuesLine)の成功はステップ一覧から畳み、失敗は残す", () => {
  const tree = extractScenarioTreeSource({
    scenarioID: "S", worker: "ios:A", startedAt: "2026-07-23T00:00:00Z", passed: false,
    timeline: [
      { index: 3, description: 'select "#r"', comment: "c", status: "passed" },
      { index: 4, description: 'textIs "x"', comment: "c", continuesLine: true, status: "passed" },
      { index: 5, description: 'select "#r"', comment: "d", status: "passed" },
      { index: 6, description: 'textIs "y"', comment: "d", continuesLine: true, status: "failed" },
    ],
  });
  assert.deepEqual(tree.timeline.map((s) => s.index), [3, 5, 6]);
});

test("バリアントとデバイスが違う実行は、それぞれ自分の録画に対応する", () => {
  const segments = (minute) => [{ startedAt: `2026-07-23T00:0${minute}:00Z`, durationMs: 60000 }];
  const entry = (variant, worker, minute) => ({
    scenarioID: "A.S0010", variant, worker, platform: "ios", file: `${variant}-${worker}.mp4`, segments: segments(minute),
  });
  const recordings = [entry("light", "ios:A", 0), entry("dark", "ios:A", 1), entry("dark", "ios:B", 2)];
  const record = (variant, worker, minute) => ({
    scenarioID: "A.S0010", variant, worker, startedAt: `2026-07-23T00:0${minute}:00Z`, passed: false,
    errorLogs: ["x"],
  });
  const raws = [record("light", "ios:A", 0), record("dark", "ios:A", 1), record("dark", "ios:B", 2)];
  const errors = buildRecordingErrorEntries(raws.map(extractScenarioFailureSource), recordings);
  assert.deepEqual(errors.map((e) => [e.key, e.offsetMs]), [
    ["A.S0010@light|ios:A", 0], ["A.S0010@dark|ios:A", 0], ["A.S0010@dark|ios:B", 0],
  ]);
  const tree = buildRecordingTree(raws.map(extractScenarioTreeSource), recordings);
  assert.deepEqual(tree.map((s) => [s.key, s.variant]), [
    ["A.S0010@light|ios:A", "light"], ["A.S0010@dark|ios:A", "dark"], ["A.S0010@dark|ios:B", "dark"],
  ]);
  // worker の合わない記録は、同じ単位の録画が複数あるときはどれも選ばない
  const stray = buildRecordingTree([extractScenarioTreeSource(record("dark", "ios:C", 3))], recordings);
  assert.equal(stray[0].key, "A.S0010@dark|ios:C");
});
