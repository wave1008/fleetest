// 結果 JSON(failedSteps / timeline)のステップを画面に出すときの文言。
// 記録にはコマンド(description)とソースコメント(comment)の両方があり、画面はコメントがあればコメントだけを出す
// (ユーザーの決定)。ライブの実行ログ(runReducer / runLaneModel)と同じ規則。
export function stepDisplayText(raw: Readonly<Record<string, unknown>>, description: string): string {
  return typeof raw.comment === "string" && raw.comment.length > 0 ? raw.comment : description;
}

/**
 * 1行(1セル)で出す画面(録画のステップ一覧・エクスポート)の文言: 表示の文言の後ろに注記(記録の `note`。DR-283)を括弧で付ける。
 * 子の行を置けない場所の形 = MCP の応答(Swift の `StepLogLayout.commandLines`)と同じ
 */
export function withStepNote(raw: { readonly note?: unknown } | Readonly<Record<string, unknown>>, text: string): string {
  return typeof raw.note === "string" && raw.note.length > 0 ? `${text}(${raw.note})` : text;
}

/**
 * 同じソース行の続き(つないだ呼び出し。記録の `continuesLine`)の成功とスキップを、画面で前の行に畳む(出さない)か。
 * Swift の `StepLineFolding.folds` と同じ規則(続きの印が付いたスキップは打ち切りで走らなかった続きだけ = 記録の側が絞る)。
 */
export function foldsIntoPreviousLine(raw: { readonly continuesLine?: unknown; readonly status?: unknown }): boolean {
  return raw.continuesLine === true && (raw.status === "passed" || raw.status === "skipped");
}

/** 人が読む形にステップを出す節 = コメント・分岐の見出しを使う節(DR-284)。Swift の `StepLogLayout.displaySections` と同じ集合(片方だけ変えない) */
const DISPLAY_SECTIONS: ReadonlySet<unknown> = new Set(["condition", "action", "expectation"]);

/**
 * 画面で出さないステップか = 前の行に畳む(`foldsIntoPreviousLine`)・condition / action / expectation の外の成功とスキップ
 * (失敗・判定不能・代替で解決・自己修復・注記つきは出す)。Swift の `StepLogLayout.hiddenOutsideSections` / `ScenarioEvent.hiddenInLog` と同じ規則(片方だけ変えない)
 */
export function hiddenInLog(raw: { readonly continuesLine?: unknown; readonly section?: unknown; readonly status?: unknown; readonly note?: unknown }): boolean {
  return foldsIntoPreviousLine(raw)
    || (!DISPLAY_SECTIONS.has(raw.section) && (raw.status === "passed" || raw.status === "skipped")
      && !(typeof raw.note === "string" && raw.note.length > 0));
}

/**
 * 印を付けずに出すスキップか = condition / action / expectation の中の不成立の ifCanSelect で、行(コメントか説明)が `→ false` で
 * 結果を言っているもの(DR-284。まとまりの中の不成立は名前の行へ畳まれここに来ない・注記つきはまとまりの中でもコマンドの形で出てここに来ない・節の外は印を残す)。
 * Swift の `StepLogLayout.isUnmetBranch`(Sources/FTCore/ScenarioEvent.swift)と同じ規則・同じ理由の文字列(片方だけ変えない)
 */
export function isUnmetBranch(event: {
  readonly command?: unknown; readonly section?: unknown; readonly status?: unknown; readonly detail?: unknown;
  readonly comment?: unknown; readonly description?: unknown;
}): boolean {
  const text = typeof event.comment === "string" ? event.comment : event.description;
  return event.command === "ifCanSelect" && DISPLAY_SECTIONS.has(event.section) && event.status === "skipped"
    && event.detail === "condition not met" && typeof text === "string" && text.endsWith(" → false");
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

/** ブロックの入れ子(記録の `depth`)の字下げ。1段2字(Swift の StepLogLayout.lines と同じ)。detail の行も同じだけ下げる */
export function depthIndent(event: { readonly depth?: unknown }): string {
  return "  ".repeat(typeof event.depth === "number" && event.depth > 0 ? Math.floor(event.depth) : 0);
}

/**
 * 注記(記録の `note`。DR-283)の子の行。ステップの行(失敗なら detail の行)の下に呼び手が足す = Swift の `StepLogLayout.lines` と同じ位置・字下げ(行より1段深い)。
 * 注記が無ければ undefined
 */
export function stepNoteLine(event: { readonly depth?: unknown; readonly note?: unknown; readonly section?: unknown }, indent: string): string | undefined {
  return typeof event.note === "string" && event.note.length > 0 ? `${sectionBase(event, indent)}  ${depthIndent(event)}⚠️ ${event.note}` : undefined;
}

/**
 * ステップの行の基準の字下げ。節の中は見出しより1段深く、節の外(section 無し)は見出しと同じ段
 * (1段深いと直前の節の見出しの下に並んでその節の行に見える。Swift の `StepLogLayout.lines` の `base` と同じ。DR-296)
 */
function sectionBase(event: { readonly section?: unknown }, indent: string): string {
  return typeof event.section === "string" && event.section.length > 0 ? `${indent}  ` : indent;
}

/** 失敗の理由など detail の行の先頭(depth の字下げの後ろに置く)。節の外は2字浅い(`sectionBase` と同じ) */
export function detailLead(event: { readonly section?: unknown }): string {
  return typeof event.section === "string" && event.section.length > 0 ? "     " : "   ";
}

/**
 * 実行ログのステップの行(detail の行は呼び手が足す)。見出し・✅・字下げの規則は Swift の `StepLogLayout`
 * (Sources/FTCore/ScenarioEvent.swift)と同じ(detail の置き方と未知の status の印は各経路の既存のまま):
 * 節の初め(記録の `startsSection`)に section 名だけの見出しを1行出し、ステップは見出しより1段深く番号を付けずに出し、印を行末に置く。
 * ブロックの入れ子(記録の `depth`)は1段2字で字下げする。
 * **✅ は expectation の成功だけ**(前提・操作の成功は印を付けない。ユーザー決定)。失敗・スキップ等の印は節を問わず付ける
 */
export function stepLogLines(
  event: {
    readonly section?: string;
    readonly command?: string;
    readonly startsSection?: boolean;
    readonly depth?: number;
    readonly comment?: string;
    readonly description?: string;
    readonly status: string;
    readonly detail?: string;
  },
  indent: string,
): string[] {
  const lines: string[] = [];
  if (event.startsSection === true && event.section) {
    lines.push(`${indent}${event.section}`);
  }
  const passed = event.status === "passed" || event.status === "passedViaFallback";
  // describeCommand だけの行(DR-273)と範囲の区切りの1行(command "comment"・DR-275)・if 文の見出しの行(command "branch"・DR-284)は検証ではないので ✅ を付けない(StepLogLayout.marksPassedStep と同じ)
  const mark = passed ? (event.section === "expectation" && event.command !== "describeCommand" && event.command !== "comment" && event.command !== "branch" ? STATUS_MARK.passed : undefined)
    : isUnmetBranch(event) ? undefined : (STATUS_MARK[event.status] ?? "•");
  // 番号は出さない・ステップは見出しより1段深く(決定: ユーザー)。節の外は見出しと同じ段(sectionBase)
  const nested = depthIndent(event);
  lines.push(`${sectionBase(event, indent)}${nested}${event.comment ?? event.description ?? ""}${mark ? ` ${mark}` : ""}`);
  return lines;
}
