// FM が N/A(台帳 FMLiveness 由来の死。text / vision のどちらか)になったとき、その機械の再起動を1回だけ促す(DR-329)。
// 入力は host-metrics を webview へ送るメッセージ(monitorProcessManager.ts の HostMetricsToWebviewMessage)。
// N/A の判定は webview の hostCharts.js の fmDeadPaths と同じ(state === "dead")。

/** 再起動で戻りうる死の出どころ(FMLiveness.Source)。`availability`(Apple Intelligence が off・非対応機・モデル未取得)は
 *  再起動では戻らないので促さない。出どころの判定は欄 `fmDeadSources` だけで行う(理由の文言で決めない) */
const RESTARTABLE_SOURCES = new Set(["call", "probe", "breaker"]);

/** 促すのは機械ごとに拡張の1セッションで1回(キーは機械名・手元は "")。FM は生死を行き来する(間欠死)ので、
 *  「生きている」の観測で戻すと死ぬたびに出し直す。手元の Mac を再起動すれば拡張も起動し直して戻る */
export class FmDeadRestartPrompt {
  private readonly prompted = new Set<string>();

  constructor(private readonly show: (machine: string) => void) {}

  observe(message: unknown): void {
    if (typeof message !== "object" || message === null) return;
    const record = message as Record<string, unknown>;
    if (record.type !== "hostMetrics") return;
    if (record.fmTextState !== "dead" && record.fmVisionState !== "dead") return;
    const sources = Array.isArray(record.fmDeadSources) ? record.fmDeadSources : [];
    if (!sources.some((source) => typeof source === "string" && RESTARTABLE_SOURCES.has(source))) return;
    const machine = typeof record.machine === "string" ? record.machine : "";
    if (this.prompted.has(machine)) return;
    this.prompted.add(machine);
    this.show(machine);
  }
}
