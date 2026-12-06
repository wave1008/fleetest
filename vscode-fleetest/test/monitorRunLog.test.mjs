// monitorRunLog(他者の run のログ)の検証・owner 照合・レーンへの積み込み・laneHydrate の復元。
import assert from "node:assert/strict";
import { test } from "node:test";
import { isMonitorEvent } from "../src/monitorDeviceModel";
import { readFileSync } from "node:fs";
import { CLI_TEST_STARTED_LINE, reduceMonitorRunLog } from "../src/monitorRunLogModel";
import { setLaneLocale } from "../src/i18n/strings/lane";
import { beginLaneRun, createRunLaneState, isKnownLaneSource, resolveLaneRun, latestReportPaths, snapshotRunLaneState } from "../src/runLaneModel";
import { streamOwnerValue, childEnv, STREAM_OWNER_ENV } from "../src/childEnv";

const ev = (over) => ({ kind: "monitorRunLog", device: "ios:Sim 1", project: "P", pid: 42, lines: ["✅ 1. tap \"#a\""], ...over });

test("owner 無しの行は device のレーンへ積まれる(リモートの machine 付き id も)", () => {
  const state = createRunLaneState();
  const a = reduceMonitorRunLog(state, ev({ lines: ["l1", "l2"] }), streamOwnerValue());
  assert.deepEqual(a, [
    { type: "line", laneId: "ios:Sim 1", text: "l1" },
    { type: "line", laneId: "ios:Sim 1", text: "l2" },
  ]);
  const b = reduceMonitorRunLog(state, ev({ device: "android:M1Ultra/Pixel-01", machine: "M1Ultra", owner: "other:1" }), streamOwnerValue());
  assert.equal(b[0].laneId, "android:M1Ultra/Pixel-01");
});

test("owner が自分の値の行は捨てる・別の値は出る", () => {
  const state = createRunLaneState();
  assert.deepEqual(reduceMonitorRunLog(state, ev({ owner: streamOwnerValue() }), streamOwnerValue()), []);
  assert.equal(reduceMonitorRunLog(state, ev({ owner: "x:1" }), streamOwnerValue()).length, 1);
  assert.equal(snapshotRunLaneState(state).linesByLane["ios:Sim 1"].length, 1);
});

test("laneState に積まれ laneHydrate のスナップショットで戻る", () => {
  const state = createRunLaneState();
  reduceMonitorRunLog(state, ev({ lines: ["a", "b"] }), streamOwnerValue());
  assert.deepEqual(snapshotRunLaneState(state).linesByLane["ios:Sim 1"], ["a", "b"]);
});

test("reportPath はそのレーンの「レポートを開く」の対象になる(無い増分では前の値を消さない)・自分の run の分は覚えない", () => {
  const state = createRunLaneState();
  const actions = reduceMonitorRunLog(state, ev({ lines: ["report: /r/a.md"], reportPath: "/r/a.md" }), streamOwnerValue());
  assert.deepEqual(actions.at(-1), { type: "reportLinked", laneId: "ios:Sim 1", path: "/r/a.md" }, "行の後にリンク");
  reduceMonitorRunLog(state, ev({ lines: ["next"] }), streamOwnerValue());
  assert.deepEqual(latestReportPaths(state, ["ios:Sim 1"]), ["/r/a.md"]);
  reduceMonitorRunLog(state, ev({ device: "ios:Sim 2", owner: streamOwnerValue(), reportPath: "/r/own.md" }), streamOwnerValue());
  assert.deepEqual(latestReportPaths(state, ["ios:Sim 2"]), []);
});

test("streamOwnerValue は childEnv が子へ渡す値と同じ", () => {
  assert.equal(childEnv()[STREAM_OWNER_ENV], streamOwnerValue());
});

test("検証関数は壊れた形を弾く・null の任意欄は正規化する", () => {
  assert.equal(isMonitorEvent(ev({})), true);
  assert.equal(isMonitorEvent({ kind: "monitorRunLog", device: "d", pid: 1 }), false);
  assert.equal(isMonitorEvent(ev({ lines: "x" })), false);
  assert.equal(isMonitorEvent(ev({ lines: ["a", 1] })), false);
  assert.equal(isMonitorEvent(ev({ pid: "1" })), false);
  assert.equal(isMonitorEvent(ev({ device: 1 })), false);
  assert.equal(isMonitorEvent(ev({ reportPath: 1 })), false);
  assert.equal(isMonitorEvent(ev({ reportPath: "/r/a.md" })), true);
  assert.equal(isMonitorEvent(ev({ sources: [{ index: 0, file: "a.swift", line: 3 }] })), true);
  assert.equal(isMonitorEvent(ev({ sources: [{ index: 0, file: "a.swift" }] })), false);
  assert.equal(isMonitorEvent(ev({ sources: "x" })), false);
  assert.equal(isMonitorEvent(ev({ project: 1 })), false);
  assert.equal(isMonitorEvent(ev({ project: undefined })), false, "project は必ず来る(プロトコル 82)");
  const v = ev({ machine: null, owner: null, runID: null, reportPath: null });
  assert.equal(isMonitorEvent(v), true);
  assert.equal(v.owner, undefined);
  assert.equal(v.reportPath, undefined);
});

test("CLI のシナリオ開始の行は拡張の表示言語で出す(行全体が一致したときだけ)", (t) => {
  t.after(() => setLaneLocale("ja"));
  for (const [locale, expected] of [["ja", "▶ テスト開始"], ["en", "▶ running test"]]) {
    setLaneLocale(locale);
    const state = createRunLaneState();
    reduceMonitorRunLog(state, ev({ lines: ["▶ running test", "  ▶ running test (comment)", "class A"] }), streamOwnerValue());
    assert.deepEqual(snapshotRunLaneState(state).linesByLane["ios:Sim 1"],
      [expected, "  ▶ running test (comment)", "class A"], locale);
  }
});

test("置き換える行は CLI の ScenarioHeaderLayout の文字列と同じ", () => {
  const swift = readFileSync(new URL("../../Sources/FTCore/ScenarioEvent.swift", import.meta.url), "utf8");
  assert.ok(swift.includes(`var lines = ["${CLI_TEST_STARTED_LINE}"]`),
    "ScenarioHeaderLayout.lines の1行目を変えたら monitorRunLogModel.ts の CLI_TEST_STARTED_LINE も変える");
});

test("sources の index の行にだけソースの位置が付き、開いてよい位置になる", () => {
  const state = createRunLaneState();
  const actions = reduceMonitorRunLog(state, ev({ lines: ["  action", "    tap", "class A"],
    sources: [{ index: 0, file: "s/a.swift", line: 9 }, { index: 1, file: "s/a.swift", line: 9 }] }), streamOwnerValue());
  assert.deepEqual(actions.filter((a) => a.type === "line").map((a) => a.source ?? null),
    [{ file: "s/a.swift", line: 9 }, { file: "s/a.swift", line: 9 }, null]);
  assert.equal(isKnownLaneSource(state, { file: "s/a.swift", line: 9 }), true);
});

test("runID のある手元の run の行は「テストセッションを開く」で開ける鍵を持つ(リモート・runID の無い run は持たない)", () => {
  const state = createRunLaneState();
  const keyed = reduceMonitorRunLog(state, ev({ lines: ["a"], project: "P", runID: "r1" }), streamOwnerValue());
  const key = keyed.find((a) => a.type === "line").runKey;
  assert.deepEqual(resolveLaneRun(state, key), { project: "P", runID: "r1" });
  // 拡張が起こした run の実行中でも、監視の行に拡張の run の鍵を付けない(既定値が効かないこと)
  beginLaneRun(state, 3);
  for (const over of [{}, { runID: "r1", machine: "M1Ultra" }]) {
    const actions = reduceMonitorRunLog(state, ev({ lines: ["b"], ...over }), streamOwnerValue());
    assert.equal(actions.find((a) => a.type === "line").runKey, undefined, JSON.stringify(over));
  }
});
