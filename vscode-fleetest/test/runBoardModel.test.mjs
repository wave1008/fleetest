// runBoardModel.test.mjs
// run ボード(フリート横断の実行状況。DS-18)の純粋ロジック(src/runBoardModel.ts)。
// machineLockModel.test.mjs と同じ方針: 「不明」「空き」「実行中」の3値を混ぜないこと・
// observed:false で控えを消さないことを中心に見る。末尾で isMonitorEvent/toWebviewMessage の
// "monitorRuns" 往復(型検査の効かない webview 境界)も縛る。

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  applyMonitorRunsEvent as applyMonitorRunsEventRaw,
  buildRunGroups,
  machinesWithoutRuns,
  liveElapsedSeconds,
  LOCAL_MACHINE_KEY,
  machineRunStatus,
  currentSupplyStep,
  machineServicesNotes,
  jobRunKind,
  jobCounts,
  jobScenarioCounts,
  jobScenarioPercent,
  listJobs,
  jobsMayBeRunning,
} from "../src/runBoardModel";
import { isMonitorEvent } from "../src/monitorDeviceModel";
import { toWebviewMessage } from "../src/monitorModel";

// 既存の畳み込みのテストは jobs を持たない形で書かれている(jobs は必須の欄 = 本物の呼び手は必ず渡す)。
// ここだけ空配列を補う。ジョブを見るテストは jobs を明示する(補いは上書きされる)。
const applyMonitorRunsEvent = (state, event, nowMs) => applyMonitorRunsEventRaw(state, { jobs: [], ...event }, nowMs);

// **`remaining`(レーンごとの残り本数)は持たない**(FTCore.RunProgressLane の契約。
// shared dispatch のレーンは同じキューを共有するので、レーン別の残数は誤読を招く)。
function lane(overrides) {
  return {
    key: "UDID-1", name: "iPhone 17-01", platform: "ios",
    scenario: "05_検索", scenarioElapsedSeconds: 72,
    ...overrides,
  };
}

function run(overrides) {
  return {
    pid: 41233, runID: "run-1", issuer: undefined, mine: true, phase: "running", requeued: 0, laneDropouts: 0, actions: 0, supply: [],
    project: "ec-mobile", profile: "ios-smoke",
    elapsedSeconds: 261, total: 12, done: 7, failed: 2, frozenDevices: 0, blankDevices: 0, textlessDevices: 0,
    lanes: [lane()],
    ...overrides,
  };
}

// ---- applyMonitorRunsEvent -------------------------------------------------------------------

test("machine 欠落(手元)は LOCAL_MACHINE_KEY に控え、run の machine は undefined のまま", () => {
  const state = applyMonitorRunsEvent(new Map(), { observed: true, runs: [run()] });
  const entry = state.get(LOCAL_MACHINE_KEY);
  assert.equal(entry.observed, true);
  assert.equal(entry.runs.length, 1);
  assert.equal(entry.runs[0].machine, undefined);
});

test("observed:false は控えを消さない(runs は直前のまま残る)が、状態は「不明」に落ちる", () => {
  const seeded = applyMonitorRunsEvent(new Map(), { machine: "M1Max", observed: true, runs: [run()] });
  const lost = applyMonitorRunsEvent(seeded, { machine: "M1Max", observed: false, runs: [] });
  const entry = lost.get("M1Max");
  assert.equal(entry.observed, false);
  assert.equal(entry.runs.length, 1, "直前の一覧は残す(『不明』と『無い』を混ぜない)");
  assert.equal(machineRunStatus(lost, "M1Max"), "unknown",
    "残した runs があっても unobserved なら unknown(スタブ値を実行中と言わない)");
});

test("空き・実行中・不明の3値が混ざらない", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "Idle", observed: true, runs: [] });
  state = applyMonitorRunsEvent(state, { machine: "Busy", observed: true, runs: [run()] });
  // "Ghost" は一度も monitorRuns を受けていない(控えそのものが無い)
  assert.equal(machineRunStatus(state, "Idle"), "idle");
  assert.equal(machineRunStatus(state, "Busy"), "running");
  assert.equal(machineRunStatus(state, "Ghost"), "unknown");
});

// ---- buildRunGroups ---------------------------------------------------------------------------

test("runGroup を共有する run は1行に束ね、進捗と失敗数を合算する", () => {
  let state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max",
    observed: true,
    runs: [run({ runID: "run-a", runGroup: "grp-1", total: 12, done: 7, failed: 2, elapsedSeconds: 100 })],
  });
  state = applyMonitorRunsEvent(state, {
    machine: "M1Ultra",
    observed: true,
    runs: [run({ runID: "run-b", runGroup: "grp-1", total: 20, done: 3, failed: 0, elapsedSeconds: 150 })],
  });
  const groups = buildRunGroups(state);
  assert.equal(groups.length, 1, "runGroup が同じ2 run は1行");
  const [g] = groups;
  assert.equal(g.groupKey, "grp-1");
  assert.equal(g.total, 32);
  assert.equal(g.done, 10);
  assert.equal(g.failed, 2);
  assert.equal(g.elapsedSeconds, 150, "経過は束ねた中の最大");
  assert.equal(g.runs.length, 2);
  assert.deepEqual(g.runs.map((r) => r.machine), ["M1Max", "M1Ultra"], "machine 昇順");
});

test("検出したデバイスの数(凍結・白紙・文字消え)は束ねた run を合算する", () => {
  let state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max", observed: true,
    runs: [run({ runID: "run-a", runGroup: "grp-1", frozenDevices: 1, blankDevices: 0, textlessDevices: 2 })],
  });
  state = applyMonitorRunsEvent(state, {
    machine: "M1Ultra", observed: true,
    runs: [run({ runID: "run-b", runGroup: "grp-1", frozenDevices: 2, blankDevices: 3, textlessDevices: 0 })],
  });
  const [g] = buildRunGroups(state);
  assert.equal(g.frozenDevices, 3);
  assert.equal(g.blankDevices, 3);
  assert.equal(g.textlessDevices, 2);
});

test("束ねた段階は進んだ方: running > compiling > preparing > building", () => {
  const phaseOf = (a, b) => {
    let state = applyMonitorRunsEvent(new Map(), { machine: "A", observed: true,
      runs: [run({ runID: "a", runGroup: "g", phase: a })] });
    state = applyMonitorRunsEvent(state, { machine: "B", observed: true,
      runs: [run({ runID: "b", runGroup: "g", phase: b })] });
    return buildRunGroups(state)[0].phase;
  };
  assert.equal(phaseOf("preparing", "compiling"), "compiling");
  assert.equal(phaseOf("compiling", "running"), "running");
  assert.equal(phaseOf("building", "compiling"), "compiling");
  assert.equal(phaseOf("building", "preparing"), "preparing");
});

test("runGroup の無い run はそれ自身で1グループ(runID が鍵)", () => {
  const state = applyMonitorRunsEvent(new Map(), {
    observed: true,
    runs: [run({ runID: "solo-1" }), run({ runID: "solo-2", pid: 999 })],
  });
  const groups = buildRunGroups(state);
  assert.equal(groups.length, 2);
  assert.deepEqual(groups.map((g) => g.groupKey).sort(), ["solo-1", "solo-2"]);
});

// FTCore.RunProgressRecord.runID は --dry-run/--debug 等では nil になりうる(RunRecorder が無い経路)。
test("runGroup も runID も無い run は machine つきの pid が鍵になる", () => {
  const state = applyMonitorRunsEvent(new Map(), {
    observed: true,
    runs: [run({ runID: undefined, runGroup: undefined, pid: 555 })],
  });
  const groups = buildRunGroups(state);
  assert.equal(groups.length, 1);
  assert.equal(groups[0].groupKey, "#555", "手元(machine 無し)は空の名前空間");
});

// pid は機械ごとの番号なので、名前空間を切らないと別々の run が1行に束ねられて進捗が合算される。
test("pid しか鍵が無い run は、別の機械の同じ pid と束ねない", () => {
  let state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max",
    observed: true,
    runs: [run({ runID: undefined, runGroup: undefined, pid: 41233, total: 12, done: 7 })],
  });
  state = applyMonitorRunsEvent(state, {
    machine: "M1Ultra",
    observed: true,
    runs: [run({ runID: undefined, runGroup: undefined, pid: 41233, total: 20, done: 3 })],
  });
  const groups = buildRunGroups(state);
  assert.equal(groups.length, 2, "同じ pid でも別の機械なら別の run");
  assert.deepEqual(groups.map((g) => g.total).sort((a, b) => a - b), [12, 20]);
});

test("observed:false の機械の run は数えない・出さない(不明を実行中に混ぜない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M1Max", observed: true, runs: [run()] });
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: false, runs: [] });
  assert.deepEqual(buildRunGroups(state), []);
});

test("全 run が動画の切り出し中のときだけ videoClips を合計する(1本でもシナリオを回していれば省く)", () => {
  let state = applyMonitorRunsEvent(new Map(), {
    machine: "A", observed: true, runs: [run({ runID: "a", runGroup: "g", videoClips: { done: 3, total: 10 } })],
  });
  state = applyMonitorRunsEvent(state, {
    machine: "B", observed: true, runs: [run({ runID: "b", runGroup: "g" })],
  });
  assert.equal(buildRunGroups(state)[0].videoClips, undefined);
  state = applyMonitorRunsEvent(state, {
    machine: "B", observed: true, runs: [run({ runID: "b", runGroup: "g", videoClips: { done: 1, total: 4 } })],
  });
  assert.deepEqual(buildRunGroups(state)[0].videoClips, { done: 4, total: 14 });
});

test("他人の run(mine:false)の issuer は保たれる。自分の run では issuer 無しでよい", () => {
  const state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max", observed: true,
    runs: [run({ mine: false, issuer: "alice@air" })],
  });
  assert.equal(buildRunGroups(state)[0].issuer, "alice@air");
  assert.equal(buildRunGroups(state)[0].mine, false);
});

test("profile 省略(--dry-run 等)でも group に反映される(project だけになる)", () => {
  const state = applyMonitorRunsEvent(new Map(), {
    observed: true, runs: [run({ profile: undefined })],
  });
  assert.equal(buildRunGroups(state)[0].profile, undefined);
  assert.equal(buildRunGroups(state)[0].project, "ec-mobile");
});

// ---- 秒読み -------------------------------------------------------------------------------

test("liveElapsedSeconds は受信からの経過を足す(負にはならない)", () => {
  const receivedAtMs = 1_000_000;
  assert.equal(liveElapsedSeconds(10, receivedAtMs, receivedAtMs + 5_000), 15);
  assert.equal(liveElapsedSeconds(10, receivedAtMs, receivedAtMs - 5_000), 10, "巻き戻った時計では減らさない");
});

// ---- 供給の段階(supply)-----------------------------------------------------------------------

test("currentSupplyStep: 空・未知の段階だけは undefined(従来の文言のまま)・全台 ready は allReady", () => {
  assert.equal(currentSupplyStep([]), undefined);
  assert.equal(currentSupplyStep([{ name: "a", step: "ready" }, { name: "b", step: "ready" }]), "allReady");
  assert.equal(currentSupplyStep([{ name: "a", step: "ready" }, { name: "b", step: "someFutureStep" }]), undefined,
    "未知の段階が残っていれば全台 ready とは言わない");
  assert.equal(currentSupplyStep([{ name: "a", step: "ready" }, { name: "b", step: "pending" }]), undefined,
    "まだ始まっていない端末(pending)が残っていれば全台 ready とは言わない");
  assert.equal(currentSupplyStep([{ name: "a", step: "pending" }, { name: "b", step: "booting" }]), "booting");
  assert.equal(currentSupplyStep([{ name: "a", step: "someFutureStep" }]), undefined);
});

test("currentSupplyStep: ランナーのビルドが最優先・端末はいちばん進んでいる未完了の段階", () => {
  assert.equal(currentSupplyStep([
    { name: "", platform: "ios", step: "runnerBuild" },
    { name: "a", platform: "ios", step: "booting" },
    { name: "b", platform: "ios", step: "installing" },
  ]), "runnerBuild");
  assert.equal(currentSupplyStep([
    { name: "a", platform: "ios", step: "booting" },
    { name: "b", platform: "ios", step: "booting" },
    { name: "c", platform: "ios", step: "bridge" },
  ]), "bridge", "台数ではなく段階の進み具合で選ぶ");
  assert.equal(currentSupplyStep([
    { name: "a", platform: "ios", step: "installing" },
    { name: "b", platform: "android", step: "ready" },
  ]), "installing");
  assert.equal(currentSupplyStep([{ name: "a", platform: "android", step: "booting" }]), "booting");
  // 設定の書き込み(configuring)はブリッジより後・アプリのインストールより前
  assert.equal(currentSupplyStep([
    { name: "a", platform: "ios", step: "bridge" },
    { name: "b", platform: "ios", step: "configuring" },
  ]), "configuring");
  assert.equal(currentSupplyStep([
    { name: "a", platform: "ios", step: "configuring" },
    { name: "b", platform: "ios", step: "installing" },
  ]), "installing");
  assert.equal(currentSupplyStep([
    { name: "a", platform: "ios", step: "configuring" },
    { name: "b", platform: "ios", step: "ready" },
  ]), "configuring", "設定を書き込んでいる端末が残る間は全台 ready と言わない");
});

test("currentSupplyStep: サーバーの起動(共有の行 services)を出す。端末の段階より先", () => {
  assert.equal(currentSupplyStep([{ name: "", step: "services" }]), "services");
  assert.equal(currentSupplyStep([
    { name: "", step: "services" },
    { name: "a", platform: "ios", step: "pending" },
  ]), "services", "端末の予定(pending)があってもサーバーの起動を言う");
  assert.equal(currentSupplyStep([{ name: "a", platform: "ios", step: "services" }]), undefined,
    "services は共有の行(name 空文字)のときだけ");
});

// ---- machineServicesNotes(DS-18.10)--------------------------------------------------------------

function lease(overrides) {
  return { project: "ec-mobile", profile: "ios-1", holder: "owner", pid: 51200, phase: "running", orphan: false, ...overrides };
}

test("machineServicesNotes: 常駐は段階で、持ち主のいない控えは orphan。run が持つ生きた控えは停止中だけ出す", () => {
  const state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max", observed: true, runs: [],
    services: [
      lease({ project: "gone", holder: "run", pid: 1, orphan: true }),
      lease({ project: "by-run", holder: "run", pid: 2 }),
      lease({ project: "by-run-starting", holder: "run", phase: "starting", pid: 6 }),
      lease({ project: "run-stopping", holder: "run", phase: "tearingDown", pid: 7 }),
      lease({ project: "stopping", phase: "tearingDown", pid: 3 }),
      lease({ project: "starting", phase: "starting", pid: 4 }),
      lease({ project: "up", pid: 5 }),
    ],
  });
  assert.deepEqual(machineServicesNotes(state, "M1Max").map((n) => [n.kind, n.project, n.pid]), [
    ["running", "up", 5],
    ["starting", "starting", 4],
    ["stopping", "run-stopping", 7],
    ["stopping", "stopping", 3],
    ["orphan", "gone", 1],
  ]);
});

test("machineServicesNotes: 観測できていない機械・控えの無い機械は空(不明をサーバー無しに混ぜない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M1Max", observed: true, runs: [], services: [lease({})] });
  assert.equal(machineServicesNotes(state, "M1Max").length, 1);
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: false, runs: [], services: [] });
  assert.deepEqual(machineServicesNotes(state, "M1Max"), []);
  assert.deepEqual(machineServicesNotes(state, "M1Ultra"), []);
  // 手元は machine 欠落 = LOCAL_MACHINE_KEY
  const local = applyMonitorRunsEvent(new Map(), { observed: true, runs: [], services: [lease({})] });
  assert.equal(machineServicesNotes(local, LOCAL_MACHINE_KEY)[0].kind, "running");
});

test("束ねた run の supply は machine 昇順の run の順に連結する", () => {
  const supplyOf = (name) => [{ name, platform: "ios", step: "booting" }];
  let state = applyMonitorRunsEvent(new Map(), { machine: "M1Ultra", observed: true,
    runs: [run({ runID: "b", runGroup: "g", supply: supplyOf("on-ultra") })] });
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: true,
    runs: [run({ runID: "a", runGroup: "g", supply: supplyOf("on-max") })] });
  assert.deepEqual(buildRunGroups(state)[0].supply.map((s) => s.name), ["on-max", "on-ultra"]);
});

// ---- webview 境界(型検査の効かない postMessage 契約)-----------------------------------------

const wireEvent = {
  kind: "monitorRuns", machine: "M1Max", observed: true, jobs: [],
  runs: [{
    pid: 41233, runID: "run-1", runGroup: "grp-1", issuer: "alice@air", mine: false,
    project: "ec-mobile", profile: "ios-smoke", phase: "running", requeued: 0, laneDropouts: 0, actions: 0,
    supply: [{ name: "iPhone 17-01", platform: "ios", step: "booting" }],
    elapsedSeconds: 261, total: 12, done: 7, failed: 2, frozenDevices: 1, blankDevices: 2, textlessDevices: 3, etaSeconds: null,
    lanes: [{ key: "UDID-1", name: "iPhone 17-01", platform: "ios", scenario: "05_検索",
              scenarioElapsedSeconds: 72 }],
  }],
  services: [{ project: "ec-mobile", profile: "ios-smoke", holder: "owner", pid: 51200, phase: "running", orphan: false }],
};

test("isMonitorEvent: monitorRuns の生 NDJSON を受理し、etaSeconds:null を undefined に正規化する", () => {
  const value = structuredClone(wireEvent);
  assert.equal(isMonitorEvent(value), true);
  assert.equal(value.runs[0].etaSeconds, undefined);
});

test("isMonitorEvent: monitorRuns の frozenDevices / blankDevices / textlessDevices は必須(欠落・型不正は拒否)", () => {
  const ok = structuredClone(wireEvent);
  assert.equal(isMonitorEvent(ok), true);
  assert.equal(ok.runs[0].blankDevices, 2);
  for (const key of ["frozenDevices", "blankDevices", "textlessDevices"]) {
    const missing = structuredClone(wireEvent);
    delete missing.runs[0][key];
    assert.equal(isMonitorEvent(missing), false, `${key} 欠落`);
    const broken = structuredClone(wireEvent);
    broken.runs[0][key] = "1";
    assert.equal(isMonitorEvent(broken), false, `${key} 型不正`);
  }
});

test("isMonitorEvent: videoClips は省略・null・{done,total} を受理し、型崩れは拒否する", () => {
  const withNull = structuredClone(wireEvent);
  withNull.runs[0].videoClips = null;
  assert.equal(isMonitorEvent(withNull), true);
  assert.equal(withNull.runs[0].videoClips, undefined);
  const withClips = structuredClone(wireEvent);
  withClips.runs[0].videoClips = { done: 12, total: 48 };
  assert.equal(isMonitorEvent(withClips), true);
  const broken = structuredClone(wireEvent);
  broken.runs[0].videoClips = { done: "12", total: 48 };
  assert.equal(isMonitorEvent(broken), false);
});

test("isMonitorEvent: supply は必須。platform:null は undefined に正規化し、型崩れは拒否する", () => {
  const value = structuredClone(wireEvent);
  value.runs[0].supply = [{ name: "", platform: null, step: "runnerBuild" }];
  assert.equal(isMonitorEvent(value), true);
  assert.equal(value.runs[0].supply[0].platform, undefined);

  const missing = structuredClone(wireEvent);
  delete missing.runs[0].supply;
  assert.equal(isMonitorEvent(missing), false, "古い形(supply 無し)は受理しない");

  const broken = structuredClone(wireEvent);
  broken.runs[0].supply = [{ name: "iPhone 17-01", platform: "ios", step: 3 }];
  assert.equal(isMonitorEvent(broken), false);
  const brokenPlatform = structuredClone(wireEvent);
  brokenPlatform.runs[0].supply = [{ name: "x", platform: "windows", step: "ready" }];
  assert.equal(isMonitorEvent(brokenPlatform), false);
});

test("isMonitorEvent: machine 省略(手元)・runID/profile 省略(dry-run 系)・待機中レーン(scenario 省略)も妥当", () => {
  const local = structuredClone(wireEvent);
  delete local.machine;
  assert.equal(isMonitorEvent(local), true);

  const dryRun = structuredClone(wireEvent);
  delete dryRun.runs[0].runID;
  delete dryRun.runs[0].profile;
  assert.equal(isMonitorEvent(dryRun), true);

  const idleLane = structuredClone(wireEvent);
  delete idleLane.runs[0].lanes[0].scenario;
  delete idleLane.runs[0].lanes[0].scenarioElapsedSeconds;
  assert.equal(isMonitorEvent(idleLane), true);
});

test("isMonitorEvent: lanes の型崩れは拒否する。observed:false は runs:[] で妥当", () => {
  const brokenLane = structuredClone(wireEvent);
  brokenLane.runs[0].lanes[0].scenarioElapsedSeconds = "seventy-two";
  assert.equal(isMonitorEvent(brokenLane), false);

  const notObserved = { kind: "monitorRuns", observed: false, runs: [], jobs: [], services: [] };
  assert.equal(isMonitorEvent(notObserved), true, "observed:false は runs:[] で妥当");
});

test("isMonitorEvent: services は必須(DS-18.10)。型崩れは拒否する", () => {
  const missing = structuredClone(wireEvent);
  delete missing.services;
  assert.equal(isMonitorEvent(missing), false, "古い形(services 無し)は受理しない");
  const broken = structuredClone(wireEvent);
  broken.services[0].orphan = "no";
  assert.equal(isMonitorEvent(broken), false);
  const noPid = structuredClone(wireEvent);
  delete noPid.services[0].pid;
  assert.equal(isMonitorEvent(noPid), false);
});

test("toWebviewMessage: monitorRuns はそのまま webview 契約へ渡す(type だけ kind から改名)", () => {
  const value = structuredClone(wireEvent);
  assert.equal(isMonitorEvent(value), true);
  const posted = toWebviewMessage(value);
  assert.equal(posted.type, "monitorRuns");
  assert.equal(posted.machine, "M1Max");
  assert.equal(posted.observed, true);
  assert.deepEqual(posted.runs, value.runs);
  assert.deepEqual(posted.services, value.services, "サーバーの控えも webview へ渡す");
});

// ---- machinesWithoutRuns ------------------------------------------------------------------

test("run のある機械は除き、残りを空き/不明で返す(実行中は返さない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { observed: true, runs: [] });          // 手元 = 空き
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: true, runs: [run({})] });
  // M1Ultra は一度も受けていない = 不明
  const groups = buildRunGroups(state);
  const idle = machinesWithoutRuns(state, ["", "M1Max", "M1Ultra"], groups);
  assert.deepEqual(idle, [{ machine: "", status: "idle" }, { machine: "M1Ultra", status: "unknown" }]);
});

test("observed:false の機械は「不明」として残す(空きに倒さない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M1Max", observed: true, runs: [] });
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: false, runs: [] });
  const idle = machinesWithoutRuns(state, ["M1Max"], buildRunGroups(state));
  assert.deepEqual(idle, [{ machine: "M1Max", status: "unknown" }]);
});

test("準備中の段階: run の無い idle の機械にだけ付く(\"local\" は手元・不明の機械・run のある機械には付けない)", () => {
  const prep = (machine, stage = "checkingRunner") => ({ machine, stage, project: "P", profile: "ios" });
  let state = applyMonitorRunsEvent(new Map(), { observed: true, runs: [],
    jobs: [job({ preparing: [prep("local"), prep("M1Max"), prep("M1Ultra"), prep("Gone")] })] });
  state = applyMonitorRunsEvent(state, { machine: "M1Max", observed: true, runs: [run({})], jobs: [] });
  // M1Ultra は一度も受けていない = 不明
  const idle = machinesWithoutRuns(state, ["", "M1Max", "M1Ultra"], buildRunGroups(state));
  assert.deepEqual(idle, [
    { machine: "", status: "idle", preparing: prep("local") },
    { machine: "M1Ultra", status: "unknown" },
  ]);
});

test("準備中の段階: 観測できなくなった機械のジョブの段階は出さない(古い段階を出し続けない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { observed: true, runs: [],
    jobs: [job({ preparing: [{ machine: "local", stage: "startingRun", project: "P", profile: "ios" }] })] });
  state = applyMonitorRunsEvent(state, { observed: false, runs: [] });
  assert.deepEqual(machinesWithoutRuns(state, [""], buildRunGroups(state)), [{ machine: "", status: "unknown" }]);
});

// ---- ジョブ(ProtocolVersion 76)-----------------------------------------------------------

const jr = (state, extra) => ({ project: "P", profile: "ios", state, machines: [], ...extra });
const job = (overrides) => ({ jobID: "j1", title: "E2E", mine: true, elapsedSeconds: 760, runs: [], preparing: [], ...overrides });

test("ジョブの数え上げ: run N/M の N = passed+failed+canceled+skipped・待機中 = pending・未知の state は待機中に数える(落とさない)", () => {
  const counts = jobCounts(job({ runs: [
    jr("passed"), jr("failed"), jr("canceled"), jr("skipped"), jr("running"), jr("pending"), jr("future-state"),
  ] }));
  assert.deepEqual(counts, { total: 7, finished: 4, failed: 1, running: 1, pending: 2 });
  assert.equal(jobRunKind("future-state"), "pending");
  assert.equal(jobRunKind("failed"), "failed");
});

test("listJobs: 機械ごとの控えから手元 → 機械名 → 届いた順に並べる。observed:false の機械は出さない", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M1Max", observed: true, runs: [],
    jobs: [job({ jobID: "b" }), job({ jobID: "a" })] });
  state = applyMonitorRunsEvent(state, { observed: true, runs: [], jobs: [job({ jobID: "z", title: "local" })] });
  state = applyMonitorRunsEvent(state, { machine: "Gone", observed: true, runs: [], jobs: [job({ jobID: "g" })] });
  assert.deepEqual(listJobs(state).map((j) => j.jobID), ["z", "g", "b", "a"]);
  assert.equal(listJobs(state)[0].machine, undefined);
  assert.equal(listJobs(state)[2].machine, "M1Max");
  state = applyMonitorRunsEvent(state, { machine: "Gone", observed: false, runs: [], jobs: [] });
  assert.deepEqual(listJobs(state).map((j) => j.jobID), ["z", "b", "a"], "不明の機械のジョブは出さない");
});

test("jobsMayBeRunning: 観測できている機械のジョブに加え、観測できなくなった機械が最後に知らせたジョブも数える(不明を空きに倒さない)", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M", observed: true, runs: [], jobs: [] });
  assert.equal(jobsMayBeRunning(state), false, "ジョブが無ければ false");
  state = applyMonitorRunsEvent(state, { machine: "M", observed: true, runs: [], jobs: [job()] });
  assert.equal(jobsMayBeRunning(state), true);
  state = applyMonitorRunsEvent(state, { machine: "M", observed: false, runs: [], jobs: [] });
  assert.deepEqual(listJobs(state), [], "表示には出さない");
  assert.equal(jobsMayBeRunning(state), true, "観測が途切れても、最後に知らせたジョブがあれば続いているかもしれない");
  state = applyMonitorRunsEvent(state, { machine: "M", observed: true, runs: [], jobs: [] });
  assert.equal(jobsMayBeRunning(state), false, "観測が戻ってジョブが無いと分かれば false");
});

test("listJobs: 機械の行が来たら置き換える(消えたジョブは残らない)。同じ鍵の重複は最後の1件", () => {
  let state = applyMonitorRunsEvent(new Map(), { machine: "M", observed: true, runs: [], jobs: [job({ jobID: "a" })] });
  state = applyMonitorRunsEvent(state, { machine: "M", observed: true, runs: [],
    jobs: [job({ jobID: "b", title: "old" }), job({ jobID: "b", title: "new" })] });
  const listed = listJobs(state);
  assert.deepEqual(listed.map((j) => `${j.jobID}:${j.title}`), ["b:new"]);
  state = applyMonitorRunsEvent(state, { machine: "M", observed: true, runs: [],
    jobs: [job({ jobID: "a" }), job({ jobID: "b" }), job({ jobID: "a", title: "again" })] });
  assert.deepEqual(listJobs(state).map((j) => `${j.jobID}:${j.title}`), ["b:E2E", "a:again"], "重複は最後の位置の1件");
});

test("isMonitorEvent: jobs は必須・jobID は省略可。型崩れは拒否し、未知の state は運ぶ。toWebviewMessage は jobs を渡す", () => {
  const ok = structuredClone(wireEvent);
  ok.jobs = [{ jobID: "j", title: "E2E", issuer: null, mine: true, elapsedSeconds: 1,
    runs: [{ project: "P", profile: "ios", state: "future", machines: ["local"] }],
    preparing: [{ machine: "M1Max", stage: "sendingScenarios", project: "P", profile: "ios" }] }];
  ok.runs[0].jobID = "j";
  assert.equal(isMonitorEvent(ok), true);
  assert.equal(ok.jobs[0].issuer, undefined);
  assert.equal(toWebviewMessage(ok).jobs[0].runs[0].state, "future");
  assert.equal(toWebviewMessage(ok).jobs[0].preparing[0].stage, "sendingScenarios", "準備中の段階も webview へ渡す");
  const noPreparing = structuredClone(ok);
  delete noPreparing.jobs[0].preparing;
  assert.equal(isMonitorEvent(noPreparing), false, "古い形(preparing 無し)は受理しない");
  const brokenPreparing = structuredClone(ok);
  brokenPreparing.jobs[0].preparing[0].stage = 3;
  assert.equal(isMonitorEvent(brokenPreparing), false);
  const missing = structuredClone(wireEvent);
  delete missing.jobs;
  assert.equal(isMonitorEvent(missing), false, "古い形(jobs 無し)は受理しない");
  const broken = structuredClone(ok);
  broken.jobs[0].runs[0].machines = "local";
  assert.equal(isMonitorEvent(broken), false);
  const brokenRunJob = structuredClone(ok);
  brokenRunJob.runs[0].jobID = 5;
  assert.equal(isMonitorEvent(brokenRunJob), false);
});

test("monitorRuns の services: 自動の回収が消せなかった事実(reapFailure)を受け取り、形の違うものは捨てる(DR-279)", () => {
  const base = { project: "p", profile: "r", holder: "owner", pid: 1, phase: "running", orphan: true };
  const event = (services) => ({ kind: "monitorRuns", observed: true, runs: [], jobs: [], services });
  assert.ok(isMonitorEvent(event([base])), "無い = 消せなかったと言っていない");
  assert.ok(isMonitorEvent(event([{ ...base, reapFailure: { root: "/r", reason: "x" } }])));
  assert.ok(isMonitorEvent(event([{ ...base, reapFailure: { root: "/r" } }])), "理由は省略できる(DR-1)");
  assert.ok(!isMonitorEvent(event([{ ...base, reapFailure: { reason: "x" } }])), "root の無いものは捨てる");
  assert.ok(!isMonitorEvent(event([{ ...base, reapFailure: { root: "/r", reason: 1 } }])));
  const state = applyMonitorRunsEvent(new Map(), {
    machine: "M1Max", observed: true, runs: [], jobs: [],
    services: [{ ...base, reapFailure: { root: "/r" } }, { ...base, orphan: false, pid: 2, reapFailure: { root: "/x" } }],
  });
  assert.deepEqual(machineServicesNotes(state, "M1Max").map((n) => [n.kind, n.reapFailure?.root]),
    [["running", undefined], ["orphan", "/r"]], "持ち主なしの注記にだけ載せる");
});

// ---- シナリオ進捗(ProtocolVersion 85)-----------------------------------------------------

const liveRun = (overrides) => run({ jobID: "j1", project: "P", profile: "ios", done: 3, ...overrides });
const seed = (...perMachine) => {
  let state = new Map();
  for (const [machine, runs] of perMachine) {
    state = applyMonitorRunsEvent(state, { machine, observed: true, runs });
  }
  return state;
};

const nmu = ({ done, total, unresolved }) => ({ done, total, unresolved });

test("シナリオ進捗: 本数が未確定の pending / running は unresolved に数え、n・m に足さない", () => {
  const counts = jobScenarioCounts(job({ runs: [jr("pending"), jr("running"), jr("pending", { scenarios: 5 })] }), seed(["M1", [liveRun()]]));
  assert.deepEqual(nmu(counts), { done: 0, total: 5, unresolved: 2 });
});

test("シナリオ進捗: 同じ project/profile の running 行が複数でも生の done は1回だけ足す", () => {
  const rows = [jr("running", { scenarios: 10 }), jr("running", { scenarios: 10 })];
  const counts = jobScenarioCounts(job({ runs: rows }), seed(["M1", [liveRun({ done: 4 })]]));
  assert.deepEqual(nmu(counts), { done: 4, total: 20, unresolved: 0 });
});

test("シナリオ進捗: 終端の扱い(passed/failed は分母に scenarios・canceled/skipped は scenariosDone だけ)", () => {
  const counts = jobScenarioCounts(job({ runs: [
    jr("passed", { scenarios: 6, scenariosDone: 6 }),
    jr("failed", { scenarios: 4, scenariosDone: 3 }),
    jr("canceled", { scenarios: 9, scenariosDone: 2 }),
    jr("skipped", { scenarios: 9 }),
    jr("failed"),
  ] }), new Map());
  assert.deepEqual(nmu(counts), { done: 11, total: 12, unresolved: 0 });
});

test("シナリオ進捗: 複数機械の記録を合算し、jobID の違う run・観測できていない機械は数えない・done は行の本数を超えない", () => {
  let state = seed(["M1", [liveRun({ done: 2 }), liveRun({ jobID: "other", done: 50 })]], ["M2", [liveRun({ done: 3 })]]);
  state = applyMonitorRunsEvent(state, { machine: "M3", observed: true, runs: [liveRun({ done: 100 })] });
  state = applyMonitorRunsEvent(state, { machine: "M3", observed: false, runs: [] });
  const j = job({ runs: [jr("running", { scenarios: 10 })] });
  assert.deepEqual(nmu(jobScenarioCounts(j, state)), { done: 5, total: 10, unresolved: 0 });
  const over = seed(["M1", [liveRun({ done: 30 })]]);
  assert.equal(jobScenarioCounts(j, over).done, 10);
});

test("シナリオ進捗: 行ごとの done はその行の本数で抑え、実行中の行の余りが他の行の不足を埋めない", () => {
  const mixed = jobScenarioCounts(job({ runs: [
    jr("running", { scenarios: 2 }),
    jr("failed", { scenarios: 10, scenariosDone: 3 }),
    jr("failed", { scenarios: 5, scenariosDone: 7 }),
  ] }), seed(["M1", [liveRun({ done: 8 })]]));
  assert.deepEqual(nmu(mixed), { done: 10, total: 17, unresolved: 0 });
});

test("シナリオ進捗: 子の記録が先に消えても n は下がらず、終えた本数が不明なまま終端になった行も見えた最大で埋めて m を動かさない", () => {
  const j = (state, extra = {}) => job({ runs: [jr(state, { scenarios: 50, ...extra })] });
  // 2機械で 30 + 10 → M1 の子が終わって記録が消える → 行を終端にしたが終えた本数は書かれなかった(broadcast 等)
  const first = jobScenarioCounts(j("running"), seed(["M1", [liveRun({ done: 30 })]], ["M2", [liveRun({ done: 10 })]]));
  assert.deepEqual(nmu(first), { done: 40, total: 50, unresolved: 0 });
  const childGone = jobScenarioCounts(j("running"), seed(["M2", [liveRun({ done: 12 })]]), first.seen);
  assert.deepEqual(nmu(childGone), { done: 40, total: 50, unresolved: 0 }, "12 < 40 なので見えた最大のまま");
  const ended = jobScenarioCounts(j("failed"), new Map(), childGone.seen);
  assert.deepEqual(nmu(ended), { done: 40, total: 50, unresolved: 0 }, "分母は scenarios のまま");
  const nextFrame = jobScenarioCounts(j("failed"), new Map(), ended.seen);
  assert.deepEqual(nmu(nextFrame), { done: 40, total: 50, unresolved: 0 }, "終端の後の描画でも見えた最大を引き継ぐ");
  // 書かれていれば書かれた値が勝つ
  assert.equal(jobScenarioCounts(j("passed", { scenariosDone: 50 }), new Map(), childGone.seen).done, 50);
  // 本数の無い broadcast の行: 実行中は「+」、終わったら見えた最大で n・m とも埋める
  const bc = job({ runs: [jr("running")] });
  const running = jobScenarioCounts(bc, seed(["M1", [liveRun({ done: 7 })]]));
  assert.deepEqual(nmu(running), { done: 0, total: 0, unresolved: 1 });
  assert.deepEqual(nmu(jobScenarioCounts(job({ runs: [jr("passed")] }), new Map(), running.seen)), { done: 7, total: 7, unresolved: 0 });
});

test("シナリオ進捗: 見えた最大は行の番号で持つ(同じ鍵の後の行 = 証人が走っても前の行の値と混ぜない)", () => {
  const rows = (a, b) => job({ runs: [jr(a, { scenarios: 20 }), jr(b, { scenarios: 3 })] });
  const r1 = jobScenarioCounts(rows("running", "pending"), seed(["M1", [liveRun({ done: 15 })]]));
  const r2 = jobScenarioCounts(rows("passed", "running"), seed(["M1", [liveRun({ done: 1 })]]), r1.seen);
  assert.deepEqual(nmu(r2), { done: 16, total: 23, unresolved: 0 }, "前の行は見えた 15(終えた本数が不明)・証人は自分の 1");
});

test("全体の %: scenario n/m の切り捨て。本数が未確定・分母 0 は null・n が m を超えても 100 で止める", () => {
  assert.equal(jobScenarioPercent({ done: 11, total: 21, unresolved: 0 }), 52);
  assert.equal(jobScenarioPercent({ done: 45, total: 46, unresolved: 0 }), 97, "終わるまで 100 にしない");
  assert.equal(jobScenarioPercent({ done: 46, total: 46, unresolved: 0 }), 100);
  assert.equal(jobScenarioPercent({ done: 50, total: 46, unresolved: 0 }), 100);
  assert.equal(jobScenarioPercent({ done: 3, total: 23, unresolved: 1 }), null);
  assert.equal(jobScenarioPercent({ done: 0, total: 0, unresolved: 0 }), null);
});
