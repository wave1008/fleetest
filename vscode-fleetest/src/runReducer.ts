// runReducer.ts
// fleetest api run の NDJSON イベント(RunEvent)を vscode.TestRun 用アクション列(RunAction[])に
// 変換する純粋ロジック。runHandler.ts がこれを vscode API へ適用する。
//
// RunReducerState は createRunReducerState() で生成し reduceRunEvent() のたびに使い回す
// (内部で書き換える)。時刻は呼び出し側が nowMs として注入する(このモジュールは Date.now() を呼ばない)。
//
// アイコンは Sources/FTCore/RunLogFormatter.swift と揃えている
// (✅ 成功 / ❌ 失敗 / ⚠️ スキップ / ❓ inconclusive / 🔧 自己修復 / 💡 修正提案 / ▶ 開始 / ⏸ 一時停止)。

import { scenarioUnitKey } from "./scenarioUnitKey";
import { depthIndent, detailLead, hiddenInLog, isUnmetBranch, stepLogLines, stepNoteLine, withStepNote } from "./stepDisplayText";
import { isRunEvent, type RunEvent, type WorkerInfo } from "./model";
import { dispatchWaitingLine, localDevicesWaitingLine, tLane } from "./i18n/strings/lane";

/** 出力・失敗メッセージに添えるソース位置。file はリポジトリルート相対、line は1起点。 */
export interface RunLocation {
  file: string;
  line: number;
}

/** run.failed に渡す 1 件分の失敗メッセージ。 */
export interface RunFailureMessage {
  text: string;
  location?: RunLocation;
}

export type RunAction =
  | { type: "started"; scenario: string; variant?: string }
  | { type: "output"; text: string; scenario?: string; variant?: string; location?: RunLocation; worker?: string }
  | { type: "passed"; scenario: string; variant?: string; durationMs: number; healedSteps: number }
  | { type: "failed"; scenario: string; variant?: string; messages: RunFailureMessage[]; durationMs: number }
  | { type: "skipped"; scenario: string; variant?: string; reason: string; durationMs: number }
  | { type: "end"; passed: number; failed: number; skipped: number }
  /** 振り直し(scenarioRequeued): 項目を「待機中」へ戻す(runHandler が run.enqueued を呼ぶ)。 */
  | { type: "requeued"; scenario: string; variant?: string }
  /** workersReady から発生(--profile 並列実行時のみ)。 */
  | { type: "workers"; workers: WorkerInfo[] };

interface ScenarioProgress {
  startedAtMs: number;
  messages: RunFailureMessage[];
  /** status "healed" のステップ数(scenarioStarted で作り直す = 振り直し後は数え直し)。 */
  healedSteps: number;
}

/** variant があるときだけ欄を足す(無い run のアクションは今の形のまま)。 */
function variantOf(event: { variant?: string }): { variant?: string } {
  return event.variant ? { variant: event.variant } : {};
}

function unitKeyOf(event: { scenario: string; variant?: string }): string {
  return scenarioUnitKey(event.scenario, event.variant);
}

/** reduceRunEvent が使い回す内部状態。中身は runHandler.ts からは触らない。 */
export interface RunReducerState {
  /** 鍵は scenarioUnitKey(ID / ID@variant)。同じ ID が複数台・複数バリアントで走っても混ざらない。 */
  scenarios: Map<string, ScenarioProgress>;
}

export function createRunReducerState(): RunReducerState {
  return { scenarios: new Map() };
}

/** sceneFinished の印と語。skipped(実行されなかった scene。passed は true のまま)を成功と区別する
 * 唯一の箇所 — runLaneModel.ts もここを使う。 */
export function sceneFinishedMarkLabel(event: { passed: boolean; skipped?: boolean }): { mark: string; label: string } {
  if (!event.passed) return { mark: "❌", label: tLane("lane.fail") };
  if (event.skipped) return { mark: "⚠️", label: tLane("lane.skipped") };
  return { mark: "✅", label: tLane("lane.pass") };
}


/** 結果の行の末尾に付ける代役の印(` [STUB][FAKE]`)。Swift の StubUsage.marks / ScenarioHeaderLayout.standInSuffix と同期。
 * runLaneModel.ts もここを使う。 */
export function standInSuffix(usage: Extract<RunEvent, { kind: "scenarioFinished" }>["stubUsage"]): string {
  const marks = (usage && usage.stubs > 0 ? "[STUB]" : "") + (usage && usage.fakes.length > 0 ? "[FAKE]" : "");
  return marks ? ` ${marks}` : "";
}

/** value は NdjsonParser の onValue が渡す unknown。isRunEvent が false なら安全に無視する。 */
export function reduceRunEvent(
  state: RunReducerState,
  value: unknown,
  nowMs: number,
): { state: RunReducerState; actions: RunAction[] } {
  if (!isRunEvent(value)) {
    return { state, actions: [] };
  }
  return { state, actions: actionsFor(state, value, nowMs) };
}

function actionsFor(state: RunReducerState, event: RunEvent, nowMs: number): RunAction[] {
  switch (event.kind) {
    case "runStarted": {
      const heading = tLane("lane.runStarted", { total: event.total });
      return [{ type: "output", text: heading }];
    }

    case "workersReady":
      // 以降の全イベントに worker が付く合図。
      return [{ type: "workers", workers: event.workers }];

    case "scenarioStarted": {
      state.scenarios.set(unitKeyOf(event), { startedAtMs: nowMs, messages: [], healedSteps: 0 });
      const label = (event.title ? `${event.title} [${event.scenario}]` : event.scenario)
        + (event.variant ? ` [${event.variant}]` : "");
      return [
        { type: "started", scenario: event.scenario, ...variantOf(event) },
        { type: "output", scenario: event.scenario, ...variantOf(event), text: `▶ ${label}`, worker: event.worker },
      ];
    }

    case "sceneStarted": {
      const scene = event.scene ?? 0;
      const title = event.sceneTitle ?? "";
      return [
        {
          type: "output",
          scenario: event.scenario, ...variantOf(event),
          text: tLane("lane.sceneStarted", { scene, title }),
          worker: event.worker,
        },
      ];
    }

    case "step":
      return stepActions(state, event);

    case "sceneFinished": {
      const scene = event.scene ?? 0;
      const { mark, label } = sceneFinishedMarkLabel(event);
      return [
        {
          type: "output",
          scenario: event.scenario, ...variantOf(event),
          text: tLane("lane.sceneFinished", { mark, scene, label }),
          worker: event.worker,
        },
      ];
    }

    case "fixSuggestion": {
      const text = tLane("lane.fixSuggestion", { detail: event.detail ?? event.description ?? "" });
      const location = toLocation(event.file, event.line);
      const actions: RunAction[] = [
        { type: "output", scenario: event.scenario, ...variantOf(event), text, location, worker: event.worker },
      ];
      if (event.oldSelector && event.newSelector) {
        actions.push({
          type: "output",
          scenario: event.scenario, ...variantOf(event),
          text: `     ${event.oldSelector} → ${event.newSelector}`,
          location,
          worker: event.worker,
        });
      }
      return actions;
    }

    case "paused":
      // --debug 実行専用。このリポジトリの実行プロファイルは --debug を付与しないため通常は
      // 発生しないが、念のため出力だけして無視する(デバッグセッションは debugAdapter.ts が処理する)。
      // --debug は並列実行(--profile 非dry-run)と排他のため worker は付与されない。
      return [
        {
          type: "output",
          scenario: event.scenario, ...variantOf(event),
          text: tLane("lane.paused", { description: event.description ?? "" }),
          location: toLocation(event.file, event.line),
        },
      ];

    case "scenarioFinished":
      return scenarioFinishedActions(state, event, nowMs);

    case "log": {
      const message = event.message ?? "";
      if (message.length === 0) {
        return [];
      }
      return [{ type: "output", scenario: event.scenario, ...variantOf(event), text: `  ${message}`, worker: event.worker }];
    }

    case "runFinished":
      return [
        {
          type: "output",
          text:
            event.skipped > 0
              ? tLane("lane.runFinishedWithSkipped", {
                  passed: event.passed,
                  failed: event.failed,
                  skipped: event.skipped,
                })
              : tLane("lane.runFinished", { passed: event.passed, failed: event.failed }),
        },
        { type: "end", passed: event.passed, failed: event.failed, skipped: event.skipped },
      ];

    case "wipeStatus":
      // デバイスタイルのバッジ表示(monitorPanel.ts)専用。Test Explorer 出力には出さない。
      return [];

    case "recordingFinalizing":
      // モニターの「録画を編集中」表示(monitorPanel.ts)専用。Test Explorer 出力には出さない。
      return [];

    case "dispatchWaiting":
      // **worker を付けない** = 全体レーン(OVERALL_LANE_ID)へ出す。まだ1台も動いていない
      // (レーンが1本も無い)ので、付けられる worker が無い
      return [{ type: "output", text: dispatchWaitingLine(event) }];

    case "localDevicesWaiting":
      // dispatchWaiting と同じく worker を付けない = 全体レーン(まだ1台も動いていない)
      return [{ type: "output", text: localDevicesWaitingLine(event) }];

    case "scenarioRequeued":
      return [
        {
          type: "output",
          scenario: event.scenario, ...variantOf(event),
          text: tLane("lane.requeued", { reason: event.reason, attempt: event.attempt, limit: event.limit }),
          worker: event.worker,
        },
        { type: "requeued", scenario: event.scenario, ...variantOf(event) },
      ];

  }
}

function stepActions(
  state: RunReducerState,
  event: Extract<RunEvent, { kind: "step" }>,
): RunAction[] {
  // 同じソース行の続きの成功・節の外の成功とスキップは出さない(hiddenInLog。成功とスキップは出力の行しか作らないので、ここで返しても数え漏れは無い)
  if (hiddenInLog(event)) {
    return [];
  }
  const location = toLocation(event.file, event.line);
  if (event.status === "healed") {
    const progress = state.scenarios.get(unitKeyOf(event));
    if (progress) {
      progress.healedSteps += 1;
    } else {
      state.scenarios.set(unitKeyOf(event), { startedAtMs: 0, messages: [], healedSteps: 1 });
    }
  }
  const actions: RunAction[] = stepLogLines(event, "  ").map((text) => ({
    type: "output",
    scenario: event.scenario, ...variantOf(event),
    text,
    location,
    worker: event.worker,
  }));

  // 不成立の ifCanSelect は行が `→ false` で結果を言う = 理由の行を出さない(Swift の StepLogLayout.lines と同じ。DR-284)
  if (event.detail && !isUnmetBranch(event)) {
    let detailLine: string;
    switch (event.status) {
      case "passedViaFallback":
        detailLine = tLane("lane.detailFallback", { detail: event.detail });
        break;
      case "healed":
        detailLine = tLane("lane.detailHealed", { detail: event.detail });
        break;
      case "skipped":
        detailLine = tLane("lane.detailSkipped", { detail: event.detail });
        break;
      case "inconclusive":
        detailLine = tLane("lane.detailInconclusive", { detail: event.detail });
        break;
      default:
        // 対処は改行して次の行から(DR-283)= どの行も同じ字下げにする(Swift の StepLogLayout.detailLines と同じ)
        detailLine = `${detailLead(event)}${event.detail.split("\n").join(`\n${depthIndent(event)}${detailLead(event)}`)}`;
    }
    actions.push({
      type: "output",
      scenario: event.scenario, ...variantOf(event),
      // ブロックの入れ子(depth)はステップの行と同じだけ下げる(Swift の StepLogLayout.lines と同じ)
      text: depthIndent(event) + detailLine,
      location,
      worker: event.worker,
    });
  }

  const noteLine = stepNoteLine(event, "  ");
  if (noteLine) {
    actions.push({ type: "output", scenario: event.scenario, ...variantOf(event), text: noteLine, location, worker: event.worker });
  }

  if (event.status === "failed") {
    const progress = state.scenarios.get(unitKeyOf(event));
    const base = event.comment ?? event.description;
    const shown = base === undefined ? undefined : withStepNote(event, base);
    const text = event.detail ? `${shown ?? ""}\n${event.detail}` : (shown ?? tLane("lane.failedText"));
    const message: RunFailureMessage = { text, location };
    if (progress) {
      progress.messages.push(message);
    } else {
      // scenarioStarted を観測する前に step が来ることは無い想定だが、
      // 念のため見失わないよう即席の progress を用意しておく
      state.scenarios.set(unitKeyOf(event), { startedAtMs: 0, messages: [message], healedSteps: 0 });
    }
  }

  return actions;
}

function scenarioFinishedActions(
  state: RunReducerState,
  event: Extract<RunEvent, { kind: "scenarioFinished" }>,
  nowMs: number,
): RunAction[] {
  const progress = state.scenarios.get(unitKeyOf(event));
  const durationMs = progress ? Math.max(0, nowMs - progress.startedAtMs) : 0;
  state.scenarios.delete(unitKeyOf(event));

  if (event.passed && event.notApplicableReason !== undefined) {
    return [
      {
        type: "output",
        scenario: event.scenario, ...variantOf(event),
        text: tLane("lane.notApplicable", { reason: event.notApplicableReason }) + standInSuffix(event.stubUsage),
        worker: event.worker,
      },
      { type: "skipped", scenario: event.scenario, ...variantOf(event), reason: event.notApplicableReason, durationMs },
    ];
  }

  if (event.passed) {
    const healedSteps = progress?.healedSteps ?? 0;
    const actions: RunAction[] = [
      {
        type: "output",
        scenario: event.scenario, ...variantOf(event),
        text: `${tLane("lane.passed")} (${String(durationMs)}ms)${standInSuffix(event.stubUsage)}`,
        worker: event.worker,
      },
    ];
    if (healedSteps > 0) {
      actions.push({
        type: "output",
        scenario: event.scenario, ...variantOf(event),
        text: tLane("lane.passedViaHeal", { count: healedSteps }),
        worker: event.worker,
      });
    }
    actions.push({ type: "passed", scenario: event.scenario, ...variantOf(event), durationMs, healedSteps });
    return actions;
  }

  const reportSuffix = event.reportPath ? tLane("lane.reportSuffix", { path: event.reportPath }) : "";
  const messages =
    progress && progress.messages.length > 0
      ? progress.messages
      : [
          {
            text:
              tLane("lane.scenarioFailedText") +
              (event.reportPath ? tLane("lane.reportParen", { path: event.reportPath }) : ""),
          },
        ];

  return [
    {
      type: "output",
      scenario: event.scenario, ...variantOf(event),
      text: `${
        event.resultDiscardedReason !== undefined
          ? tLane("lane.resultDiscarded", { reason: event.resultDiscardedReason })
          : tLane("lane.failed")
      }${standInSuffix(event.stubUsage)}${reportSuffix}`,
      worker: event.worker,
    },
    { type: "failed", scenario: event.scenario, ...variantOf(event), messages, durationMs },
  ];
}

function toLocation(file: string | undefined, line: number | undefined): RunLocation | undefined {
  if (!file || line == null) {
    return undefined;
  }
  return { file, line };
}
