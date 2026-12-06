// runLaneModel.ts
// デバイスモニターの「ログレーン」表示用の純粋なロジック。RunEventBus 経由の RunEvent 列を
// レーン構成(workersReady → タイル単位)・レーン本文の行・ワーカー実行中状態に変換する。
//
// vscode/webview に依存しない(monitorPanel.ts と test/runLaneModel.test.mjs の両方から使うため)。
// runReducer.ts とは別の状態を持つ独立モジュールだが、ステップの行は stepDisplayText.ts の stepLogLines で揃える。

import { sceneFinishedMarkLabel } from "./runReducer";
import { scenarioUnitKey } from "./scenarioUnitKey";
import { foldsIntoPreviousLine, stepLogLines } from "./stepDisplayText";
import { dispatchWaitingLine, localDevicesWaitingLine, overallLaneName, tLane } from "./i18n/strings/lane";
import type { RunEvent, WorkerInfo } from "./model";

/** worker フィールドが無いイベント(逐次実行 = 非プロファイル/dry-run/デバッグ)をまとめるレーン。 */
export const OVERALL_LANE_ID = "__overall__";
// 「全体」レーンの表示名は locale 依存のため関数。webview(laneLog.js)もこれを import して使う。
export { overallLaneName };

/** レーンごとに保持する最大行数。超えた分は古い行から捨てる。 */
export const MAX_LANE_LINES = 500;

/** ワーカー1台の表示名。**machine を落とさない** —— 複数の機械にまたがる実行では同名のデバイスが
 * 別の機械にも居る(実測: performance-android は M1Max と M1Ultra の両方に "Pixel 10…-01"〜"-04" を
 * 持つ)ので、名前だけにするとどちらの機械の行か判別できない。worker id と同じ `machine/name` の形。
 * 使い手は TEST RESULTS の行頭(runHandler.ts)とレーン見出しの hover(webview/monitor/laneLog.js)。 */
export function workerDisplayLabel(name: string, machine?: string): string {
  return machine ? `${machine}/${name}` : name;
}

export interface LaneInfo {
  readonly id: string;
  readonly name: string;
  readonly platform: "ios" | "android" | undefined;
  readonly detail: string | undefined;
  /** 複数の機械にまたがる実行でこのレーンが居る機械(手元は undefined)。同名のデバイスが
   * 別の機械にも居るため、見出しに出さないとレーンを区別できない(model.ts の WorkerInfo)。 */
  readonly machine: string | undefined;
}

/** webview へ転送するレーン更新アクション。webview はこれをそのまま描画に反映する。 */
export type LaneAction =
  /** 新しい実行の開始(runStarted)。レーン・行・実行中状態を全てクリアする合図。 */
  | { readonly type: "cleared" }
  /** 並列実行(workersReady)。この構成でレーンを作り直す。 */
  | { readonly type: "lanesConfigured"; readonly lanes: readonly LaneInfo[] }
  /** レーンへの1行追加。source = その行を出したステップのソースの位置(ステップの行だけ。右クリックの「テストコードを表示」) */
  | { readonly type: "line"; readonly laneId: string; readonly text: string; readonly source?: LaneSource }
  /** 見出し行に出す1行の状況(worker を持たない log。供給フェーズの進行が主な出どころ)。
   * **レーン欄はデバイスを選択している間ログを置かない**(ユーザー決定)ので、選択中でも
   * 進行が見えるように見出しへ出す。run の完了(runFinished)で空に戻る。 */
  | { readonly type: "status"; readonly text: string }
  /** ワーカーの実行中状態の変化(タイルの「実行中」バッジに反映)。 */
  | { readonly type: "workerRunning"; readonly workerId: string; readonly running: boolean }
  /** runFinished。見出しの状況行を空に戻す合図(完了の集計は出さない = ユーザー決定)。 */
  | { readonly type: "runFinished" }
  /** 右クリックの「実行ログをクリア」。全レーンの行だけを消す(レーン・実行中状態・見出しの状況行は残す)。 */
  | { readonly type: "linesCleared" }
  /** そのレーンでシナリオが終わり、レポートができた。webview はこのパスを含む最後の行のパスをリンクにする
   * (行の書式で探さない = 書式を変えてもパスの文字列はそのまま含まれる)。押すと openReport */
  | { readonly type: "reportLinked"; readonly laneId: string; readonly path: string };

/** 実行ログの行を出したステップのソースの位置。file はシナリオの子の作業ディレクトリからの相対か絶対(ScenarioEvent.file そのまま) */
export interface LaneSource {
  readonly file: string;
  readonly line: number;
}

interface LaneEntry {
  info: LaneInfo;
  lines: string[];
  /** lines と同じ長さ・同じ並び(ステップ以外の行は undefined) */
  sources: (LaneSource | undefined)[];
  /** そのレーンで終わったシナリオのレポート(古い順・最大 MAX_LANE_LINES)。最後のものを「レポートを開く」が開き、
   * どれも行のリンク(openReport)で開ける = 拡張が開くのはここにあるパスだけ(webview の言うパスを鵜呑みにしない) */
  reportPaths: string[];
}

interface ScenarioTiming {
  readonly worker: string | undefined;
  readonly startedAtMs: number;
}

/** reduceLaneEvent が使い回す内部状態。中身は monitorPanel.ts からは直接触らない。 */
export interface RunLaneState {
  lanes: Map<string, LaneEntry>;
  runningWorkers: Set<string>;
  scenarioTimings: Map<string, ScenarioTiming>;
}

export function createRunLaneState(): RunLaneState {
  return {
    lanes: new Map(),
    runningWorkers: new Set(),
    scenarioTimings: new Map(),
  };
}

/** 現在の状態をそのまま(webview 再生成時のハイドレーション用に)スナップショットする。 */
export interface LaneHydrateSnapshot {
  readonly lanes: readonly LaneInfo[];
  readonly linesByLane: Readonly<Record<string, readonly string[]>>;
  /** linesByLane と同じ並びのソースの位置(ステップ以外の行は null) */
  readonly sourcesByLane: Readonly<Record<string, readonly (LaneSource | null)[]>>;
  /** 行のリンクを付け直すレポート(reportLinked と同じ扱い。古い順) */
  readonly reportPathsByLane: Readonly<Record<string, readonly string[]>>;
  readonly runningWorkers: readonly string[];
}

export function snapshotRunLaneState(state: RunLaneState): LaneHydrateSnapshot {
  const linesByLane: Record<string, readonly string[]> = {};
  const sourcesByLane: Record<string, readonly (LaneSource | null)[]> = {};
  const reportPathsByLane: Record<string, readonly string[]> = {};
  const lanes: LaneInfo[] = [];
  for (const [id, entry] of state.lanes) {
    lanes.push(entry.info);
    linesByLane[id] = [...entry.lines];
    sourcesByLane[id] = entry.sources.map((source) => source ?? null);
    reportPathsByLane[id] = [...entry.reportPaths];
  }
  return { lanes, linesByLane, sourcesByLane, reportPathsByLane, runningWorkers: [...state.runningWorkers] };
}

// ---- extension → webview メッセージ(monitorPanel.ts が postMessage する形)---------------

/** 1件の LaneAction をそのまま webview へ転送する。 */
export interface RunEventToWebviewMessage {
  readonly type: "runEvent";
  readonly action: LaneAction;
}

/** webview(パネル)を新規作成したとき、現在のレーン状態を丸ごと渡す(履歴の再現用)。 */
export interface LaneHydrateMessage {
  readonly type: "laneHydrate";
  readonly snapshot: LaneHydrateSnapshot;
}

export type RunLaneToWebviewMessage =
  | RunEventToWebviewMessage
  | LaneHydrateMessage;

function laneIdOf(event: RunEvent): string {
  const worker = (event as { worker?: string }).worker;
  return worker ?? OVERALL_LANE_ID;
}

function ensureLane(state: RunLaneState, laneId: string): LaneEntry {
  const existing = state.lanes.get(laneId);
  if (existing) {
    return existing;
  }
  const info: LaneInfo =
    laneId === OVERALL_LANE_ID
      ? { id: OVERALL_LANE_ID, name: overallLaneName(), platform: undefined, detail: undefined,
          machine: undefined }
      : { id: laneId, name: laneId, platform: undefined, detail: undefined, machine: undefined };
  const entry: LaneEntry = { info, lines: [], sources: [], reportPaths: [] };
  state.lanes.set(laneId, entry);
  return entry;
}

function pushLine(state: RunLaneState, laneId: string, text: string, source?: LaneSource): LaneAction[] {
  const lane = ensureLane(state, laneId);
  lane.lines.push(text);
  lane.sources.push(source);
  if (lane.lines.length > MAX_LANE_LINES) {
    lane.lines.shift();
    lane.sources.shift();
  }
  return [source === undefined ? { type: "line", laneId, text } : { type: "line", laneId, text, source }];
}

/** 監視が流す他者の run のログ行(monitorRunLog)を、bus 経路と同じ pushLine でレーンへ積む。
 * laneState に積むので webview 再生成時の laneHydrate でも戻る。表示文字列は置かない(行は整形済み)。 */
export function appendLaneLines(
  state: RunLaneState, laneId: string, lines: readonly string[],
  sources: ReadonlyMap<number, LaneSource> = new Map(),
): LaneAction[] {
  const actions: LaneAction[] = [];
  lines.forEach((text, index) => {
    actions.push(...pushLine(state, laneId, text, sources.get(index)));
  });
  return actions;
}

/** 右クリックの「実行ログをクリア」。行の控えも消す(残すと webview 再生成時の laneHydrate で戻る)。
 * レーンと実行中状態は消さない —— 実行中に消しても、続く行はそのレーンへ積まれる。 */
export function clearRunLaneLines(state: RunLaneState): LaneAction[] {
  for (const entry of state.lanes.values()) {
    entry.lines = [];
    entry.sources = [];
    entry.reportPaths = []; // 消した行のレポートを「開く」で出さない
  }
  return [{ type: "linesCleared" }];
}

/** 右クリックの「レポートを開く」が開くレポート。laneIds(右クリックした欄に出ているレーンの並び)ごとに
 * 最後に終わったシナリオのレポートを1つずつ。レポートの無いレーン・知らない id は飛ばす。
 * 出どころは bus の scenarioFinished と、監視が流す他者・CLI の run の monitorRunLog の reportPath(noteLaneReportPath) */
export function latestReportPaths(state: RunLaneState, laneIds: readonly string[]): string[] {
  return laneIds.flatMap((id) => {
    const reportPath = state.lanes.get(id)?.reportPaths.at(-1);
    return reportPath === undefined ? [] : [reportPath];
  });
}

/** 監視が流す他者・CLI の run(monitorRunLog)のレポート。行と同じレーンに覚える */
export function noteLaneReportPath(state: RunLaneState, laneId: string, reportPath: string): LaneAction[] {
  const lane = ensureLane(state, laneId);
  lane.reportPaths.push(reportPath);
  if (lane.reportPaths.length > MAX_LANE_LINES) {
    lane.reportPaths.shift();
  }
  return [{ type: "reportLinked", laneId, path: reportPath }];
}

/** 「テストコードを表示」で開いてよい位置か。拡張が受け取ったステップの位置だけ(webview の言う位置を鵜呑みにしない) */
export function isKnownLaneSource(state: RunLaneState, source: LaneSource): boolean {
  return [...state.lanes.values()].some((entry) =>
    entry.sources.some((known) => known !== undefined && known.file === source.file && known.line === source.line));
}

/** 行のリンク(openReport)で開いてよいパスか。拡張が受け取ったレポートだけ */
export function isKnownReportPath(state: RunLaneState, reportPath: string): boolean {
  return [...state.lanes.values()].some((entry) => entry.reportPaths.includes(reportPath));
}

/** runStarted 受信時に呼ぶ。 */
export function resetRunLaneState(state: RunLaneState): LaneAction[] {
  state.lanes.clear();
  state.runningWorkers.clear();
  state.scenarioTimings.clear();
  return [{ type: "cleared" }];
}

/** workersReady 受信時にレーン構成を作り直す。同じ id のレーンの lines は維持する
 * (workersReady は累積再送される —— 複数マシン実行では準備できた機械から順に
 * ワーカーが増える。ApiRunMachineFanout.swift の MachineFanoutMultiplexer と対)。 */
function applyWorkers(state: RunLaneState, workers: readonly WorkerInfo[]): LaneAction[] {
  const kept = new Map(state.lanes);
  state.lanes.clear();
  // **全体レーンは残す**: worker を持たないイベント(供給フェーズの進行)の受け皿で、
  // workersReady には現れない。落とすと最初のワーカー合流で供給の進行が丸ごと消える
  // (webview 側の configureLanes も同じ理由で __overall__ を除外する)。
  const overall = kept.get(OVERALL_LANE_ID);
  if (overall) {
    state.lanes.set(OVERALL_LANE_ID, overall);
  }
  const lanes: LaneInfo[] = [];
  for (const worker of workers) {
    const info: LaneInfo = {
      id: worker.id,
      name: worker.name,
      platform: worker.platform,
      detail: worker.detail,
      machine: worker.machine,
    };
    const existing = kept.get(worker.id);
    state.lanes.set(worker.id, {
      info, lines: existing ? existing.lines : [], sources: existing ? existing.sources : [],
      reportPaths: existing ? existing.reportPaths : [],
    });
    lanes.push(info);
  }
  return [{ type: "lanesConfigured", lanes }];
}

/**
 * runFinished を受信しないままプロセスが終わった場合、残っている「実行中」を強制解除する。
 * scenarioTimings も clear すること(isAnyLaneRunning が依存する契約 — clear しないと
 * scenarioFinished を受信できなかったシナリオの分だけ「実行中」が永久に残ってしまう)。
 */
export function forceEndRunLaneState(state: RunLaneState): LaneAction[] {
  const actions: LaneAction[] = [];
  for (const workerId of state.runningWorkers) {
    actions.push({ type: "workerRunning", workerId, running: false });
  }
  state.runningWorkers.clear();
  state.scenarioTimings.clear();
  return actions;
}

/**
 * 実行中(scenarioStarted〜scenarioFinished の間)のレーンが1つでもあるか。並列実行のワーカーレーンと
 * 逐次実行の全体レーン(OVERALL_LANE_ID)の両方を scenarioTimings でカバーする(worker の有無を問わず
 * scenarioStarted で積み scenarioFinished で消すため)。monitorBridgeWatchdog.ts が自動修復を
 * 実行中レーンが無い間に限定する判定に使う。forceEndRunLaneState が scenarioTimings も clear する
 * 契約に依存する(そうでないとクラッシュ後に恒久的 true を返し続ける)。
 */
export function isAnyLaneRunning(state: RunLaneState): boolean {
  return state.runningWorkers.size > 0 || state.scenarioTimings.size > 0;
}

export function reduceLaneEvent(state: RunLaneState, event: RunEvent, nowMs: number): LaneAction[] {
  switch (event.kind) {
    case "runStarted":
      return resetRunLaneState(state);

    case "workersReady":
      return applyWorkers(state, event.workers);

    case "scenarioStarted": {
      state.scenarioTimings.set(scenarioUnitKey(event.scenario, event.variant), { worker: event.worker, startedAtMs: nowMs });
      const actions: LaneAction[] = [];
      if (event.worker) {
        state.runningWorkers.add(event.worker);
        actions.push({ type: "workerRunning", workerId: event.worker, running: true });
      }
      const label = (event.title ? `${event.title} [${event.scenario}]` : event.scenario)
        + (event.variant ? ` [${event.variant}]` : "");
      actions.push(...pushLine(state, laneIdOf(event), `▶ ${label}`));
      return actions;
    }

    case "sceneStarted": {
      const scene = event.scene ?? 0;
      return pushLine(state, laneIdOf(event), tLane("lane.sceneStarted", { scene, title: event.sceneTitle ?? "" }));
    }

    case "step": {
      if (foldsIntoPreviousLine(event)) {
        return [];
      }
      const source = event.file && event.line !== undefined && event.line > 0 ? { file: event.file, line: event.line } : undefined;
      const actions = stepLogLines(event, "  ").flatMap((text) => pushLine(state, laneIdOf(event), text, source));
      if (event.detail) {
        actions.push(...pushLine(state, laneIdOf(event), `     ${event.detail}`, source));
      }
      return actions;
    }

    case "sceneFinished": {
      const scene = event.scene ?? 0;
      const { mark, label } = sceneFinishedMarkLabel(event);
      return pushLine(state, laneIdOf(event), tLane("lane.sceneFinished", { mark, scene, label }));
    }

    case "fixSuggestion": {
      const actions = pushLine(
        state,
        laneIdOf(event),
        tLane("lane.fixSuggestion", { detail: event.detail ?? event.description ?? "" }),
      );
      if (event.oldSelector && event.newSelector) {
        actions.push(
          ...pushLine(state, laneIdOf(event), `     ${event.oldSelector} → ${event.newSelector}`),
        );
      }
      return actions;
    }

    case "paused":
      // --debug 実行専用(並列実行とは排他)。レーン表示は不要。
      return [];

    case "scenarioFinished": {
      const laneId = laneIdOf(event);
      const timing = state.scenarioTimings.get(scenarioUnitKey(event.scenario, event.variant));
      state.scenarioTimings.delete(scenarioUnitKey(event.scenario, event.variant));
      const actions: LaneAction[] = [];
      if (event.passed && event.notApplicableReason !== undefined) {
        actions.push(...pushLine(state, laneId, tLane("lane.notApplicable", { reason: event.notApplicableReason })));
      } else if (event.passed) {
        const durationMs = timing ? Math.max(0, nowMs - timing.startedAtMs) : undefined;
        const suffix = durationMs != null ? ` (${String(durationMs)}ms)` : "";
        actions.push(...pushLine(state, laneId, `${tLane("lane.passed")}${suffix}`));
      } else {
        const reportSuffix = event.reportPath ? tLane("lane.reportSuffix", { path: event.reportPath }) : "";
        const head = event.resultDiscardedReason !== undefined
          ? tLane("lane.resultDiscarded", { reason: event.resultDiscardedReason })
          : tLane("lane.failed");
        actions.push(...pushLine(state, laneId, `${head}${reportSuffix}`));
      }
      if (event.reportPath) {
        actions.push(...noteLaneReportPath(state, laneId, event.reportPath));
      }
      if (event.worker && state.runningWorkers.has(event.worker)) {
        state.runningWorkers.delete(event.worker);
        actions.push({ type: "workerRunning", workerId: event.worker, running: false });
      }
      return actions;
    }

    case "log": {
      const message = event.message ?? "";
      if (message.length === 0) {
        return [];
      }
      const actions = pushLine(state, laneIdOf(event), `  ${message}`);
      // worker を持たない log(供給フェーズの進行)は見出しにも出す —— デバイスを選択している
      // 間はレーン欄が拡大表示に変わりログが出ないため(laneLog.updateLaneVisibility)
      if (event.worker === undefined) {
        actions.push({ type: "status", text: message });
      }
      return actions;
    }

    case "runFinished": {
      return [...forceEndRunLaneState(state), { type: "runFinished" }];
    }

    case "scenarioRequeued": {
      const actions = pushLine(state, laneIdOf(event),
        tLane("lane.requeued", { reason: event.reason, attempt: event.attempt, limit: event.limit }));
      // 振り直されたワーカーは run を離脱している(この worker の scenarioFinished は来ない)。
      // 消さないとタイルの「実行中」バッジが runFinished まで残る。
      if (event.worker && state.runningWorkers.has(event.worker)) {
        state.runningWorkers.delete(event.worker);
        actions.push({ type: "workerRunning", workerId: event.worker, running: false });
      }
      return actions;
    }

    case "dispatchWaiting":
      // 全体レーン(worker を持たない = laneIdOf が OVERALL_LANE_ID へ落とす)。まだ1台も
      // 動いていないので、ここに出さないと押した人には無言で止まって見える
      return pushLine(state, laneIdOf(event), dispatchWaitingLine(event));

    case "localDevicesWaiting":
      return pushLine(state, laneIdOf(event), localDevicesWaitingLine(event));

    case "wipeStatus":
      // デバイスタイルのバッジ表示(monitorPanel.ts の handleBusMessage)専用。ログレーンには出さない。
      return [];

    case "recordingFinalizing":
      // 「録画を編集中」表示(monitorPanel.ts の handleBusMessage)専用。ログレーンには出さない。
      return [];
  }
}
