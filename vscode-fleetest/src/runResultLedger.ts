// Test Explorer の1項目(シナリオ)に対する実行の単位(シナリオ × バリアント)の結果の控え。vscode 非依存。
//
// VS Code は確定した状態からより弱い状態(実行中・成功・対象外)への更新を捨てる(失敗の後の回し直しの成功は
// 効かない)。そのため失敗は、回し直しが無いと言えるまで適用を控える:
// - 同じ単位の requeued / started が来たら捨てる
// - 同じデバイスが別の単位を始めたら適用する(回し直す回の requeued はその前に届く)。ただし結果を捨てた
//   終了(resultDiscardedReason)は requeued 無しで別のデバイスへ回るので、実行の終わりまで控える

import { scenarioUnitKey } from "./scenarioUnitKey";

type UnitState = "running" | "passed" | "skipped" | "failed";

interface PendingFailure {
  readonly worker: string | undefined;
  readonly discarded: boolean;
  readonly apply: () => void;
}

export class RunResultLedger {
  private readonly units = new Map<string, Map<string, UnitState>>();
  private readonly pending = new Map<string, PendingFailure>();
  private readonly variantScenarios = new Set<string>();

  private set(scenario: string, variant: string | undefined, state: UnitState): string {
    const unit = scenarioUnitKey(scenario, variant);
    let states = this.units.get(scenario);
    if (!states) {
      states = new Map();
      this.units.set(scenario, states);
    }
    states.set(unit, state);
    if (variant) {
      this.variantScenarios.add(scenario);
    }
    this.pending.delete(unit);
    return unit;
  }

  started(scenario: string, variant: string | undefined, worker: string | undefined): void {
    const unit = this.set(scenario, variant, "running");
    for (const [key, failure] of this.pending) {
      if (key !== unit && !failure.discarded && failure.worker === worker) {
        this.pending.delete(key);
        failure.apply();
      }
    }
  }

  /** 回し直し待ち。走らないまま run が終われば未完了の扱い。 */
  requeued(scenario: string, variant: string | undefined): void {
    this.set(scenario, variant, "running");
  }

  passed(scenario: string, variant: string | undefined): void {
    this.set(scenario, variant, "passed");
  }

  skipped(scenario: string, variant: string | undefined): void {
    this.set(scenario, variant, "skipped");
  }

  failed(scenario: string, variant: string | undefined, failure: PendingFailure): void {
    this.pending.set(this.set(scenario, variant, "failed"), failure);
  }

  flush(): void {
    for (const [key, failure] of this.pending) {
      this.pending.delete(key);
      failure.apply();
    }
  }

  hasFailure(scenario: string): boolean {
    return [...(this.units.get(scenario)?.values() ?? [])].includes("failed");
  }

  /** run の終わりに、この項目を errored にすべきか。sawEnd = runFinished を受け取った。
   * 受け取っていないバリアントの run は、始まってもいない単位が残りうる(拡張からは数えられない)。 */
  isUnfinished(scenario: string, sawEnd: boolean): boolean {
    const states = [...(this.units.get(scenario)?.values() ?? [])];
    if (states.length === 0) {
      return true;
    }
    if (states.includes("failed")) {
      return false;
    }
    return states.includes("running") || (!sawEnd && this.variantScenarios.has(scenario));
  }
}
