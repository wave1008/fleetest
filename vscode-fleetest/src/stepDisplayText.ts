// 結果 JSON(failedSteps / timeline)のステップを画面に出すときの文言。
// 記録にはコマンド(description)とソースコメント(comment)の両方があり、画面はコメントがあればコメントだけを出す
// (ユーザーの決定)。ライブの実行ログ(runReducer / runLaneModel)と同じ規則。
export function stepDisplayText(raw: Readonly<Record<string, unknown>>, description: string): string {
  return typeof raw.comment === "string" && raw.comment.length > 0 ? raw.comment : description;
}

/**
 * 同じソース行の続き(つないだ呼び出し。記録の `continuesLine`)の成功を、画面で前の行に畳む(出さない)か。
 * Swift の `StepLineFolding.folds` と同じ規則。失敗・スキップ等は伝える事実があるので畳まない。
 */
export function foldsIntoPreviousLine(raw: { readonly continuesLine?: unknown; readonly status?: unknown }): boolean {
  return raw.continuesLine === true && raw.status === "passed";
}

/** ステップの status → 印。実行ログの行末に置く(stepLogLines)。 */
export const STATUS_MARK: Record<string, string> = {
  passed: "✅",
  passedViaFallback: "✅",
  healed: "🔧",
  failed: "❌",
  skipped: "⚠️",
  inconclusive: "❓",
};

/**
 * 実行ログのステップの行(detail の行は呼び手が足す)。見出し・✅・字下げの規則は Swift の `StepLogLayout`
 * (Sources/FTCore/ScenarioEvent.swift)と同じ(detail の置き方と未知の status の印は各経路の既存のまま):
 * 節の初め(記録の `startsSection`)に `[section]` の見出しを1行出し、ステップは見出しより1段深く番号を付けずに出し、印を行末に置く。
 * **✅ は expectation の成功だけ**(前提・操作の成功は印を付けない。ユーザー決定)。失敗・スキップ等の印は節を問わず付ける
 */
export function stepLogLines(
  event: {
    readonly section?: string;
    readonly startsSection?: boolean;
    readonly comment?: string;
    readonly description?: string;
    readonly status: string;
  },
  indent: string,
): string[] {
  const lines: string[] = [];
  if (event.startsSection === true && event.section) {
    lines.push(`${indent}[${event.section}]`);
  }
  const passed = event.status === "passed" || event.status === "passedViaFallback";
  const mark = passed ? (event.section === "expectation" ? STATUS_MARK.passed : undefined) : (STATUS_MARK[event.status] ?? "•");
  // 番号は出さない・ステップは見出しより1段深く(決定: ユーザー)
  lines.push(`${indent}  ${event.comment ?? event.description ?? ""}${mark ? ` ${mark}` : ""}`);
  return lines;
}
