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
