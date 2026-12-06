// monitorRunLogModel.ts
// monitorRunLog(他者の run のデバイス別ログ)を実行ログのレーンへ積む純粋ロジック。vscode 非依存。

import type { MonitorRunLogEvent } from "./monitorDeviceModel";
import { tLane } from "./i18n/strings/lane";
import { appendLaneLines, monitorLaneRunKey, noteLaneReportPath, type LaneAction, type RunLaneState } from "./runLaneModel";

/** CLI のシナリオ開始の見出しの1行目(FTCore の ScenarioHeaderLayout.lines と同じ文字列。CLI は英語だけ = DR-9 なので、
 * 表示の言語は拡張がここで合わせる)。一致は行全体だけ(ステップの文に同じ語があっても書き換えない) */
export const CLI_TEST_STARTED_LINE = "▶ running test";

/** CLI の行のうち、拡張の表示言語に合わせて置き換える行だけを置き換える */
export function localizeCliRunLogLine(line: string): string {
  return line === CLI_TEST_STARTED_LINE ? tLane("lane.testStarted") : line;
}

/** owner が selfOwner(この拡張ホストの streamOwnerValue())と一致する行は、拡張が起こした run =
 * bus 経路で既に出ているので捨てる。owner 無し・別の値は積む。**行数では打ち切らない**
 * (保持上限は bus 経路と同じ runLaneModel.MAX_LANE_LINES のまま)。 */
export function reduceMonitorRunLog(
  state: RunLaneState,
  event: MonitorRunLogEvent,
  selfOwner: string,
): LaneAction[] {
  if (event.owner === selfOwner) {
    return [];
  }
  const sources = new Map((event.sources ?? []).map(({ index, file, line }) => [index, { file, line }] as const));
  // リモートの run(machine 付き)の結果はその機械にあり、この拡張のテストセッションタブには無いので開かない
  const runKey = event.machine === undefined ? monitorLaneRunKey(state, event.project, event.runID) : undefined;
  const actions = appendLaneLines(state, event.device, event.lines.map(localizeCliRunLogLine), sources, runKey);
  if (event.reportPath !== undefined) {
    actions.push(...noteLaneReportPath(state, event.device, event.reportPath));
  }
  return actions;
}
