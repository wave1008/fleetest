// orphanSweep.ts
// 拡張の activate 時、孤児化した fleetest 常駐プロセス(reload window 等で拡張ホストが即死し、
// launchd に reparent されて PPID=1 になったもの)を掃除する。vscode を import しない
// (test/orphanSweep.test.mjs から素の node:test で検証するため)。

import { execFile } from "node:child_process";
import { childEnv } from "./childEnv";
import { t } from "./i18n";
import { type ResidentProcess, splitCommand } from "./residentProcesses";

const ORPHAN_PPID = 1;

// `fleetest api <live serve|host-metrics|monitor|run|device-stream>` を、パスの前置(相対/絶対)を
// 問わずサブコマンド位置で判定する(`remote exec <machine> -- api device-stream …` もこの形で
// 拾える — "api" の前に任意の前置句が入るだけ)。`api run` は非常駐だが、孤児化するとプロファイル
// 全デバイスのブリッジを占有し続け(親死亡で結果も届かない)、新セッションのモニター表示・実行を
// 阻害するため対象に含める。`api list-devices` 等その他の非常駐コマンドや、引数中に "monitor" 等の
// 語が偶然出るだけの無関係コマンドは対象外。
//
// 配信ヘルパー(fleetest-simstream / fleetest-androidstream / fleetest-devicepoll)も別枝で拾う ——
// stdin EOF で自ら終わる設計だが、拡張ホストが瞬断されて EOF が届かない形では launchd に
// reparent されて残る(実害: 孤児の配信が VSCode 再起動でも死なず、リモート Android の
// E2E を接続断で赤にした。Android の孤児 screenrecord は実際に E2E を落とす)。
// "fleetest" の直後が "-" なので上のサブコマンド判定(`fleetest(?:\s|$)`)には一致せず、専用の
// 枝が要る(residentProcesses.ts の stream 判定と同じ理由)。
// サブコマンドは引数の側だけに、ヘルパー名は実行ファイルだけに当てる(splitCommand の doc)
const ORPHAN_SUBCOMMAND_RE = /\bapi\s+(?:live\s+serve|host-metrics|monitor|run|device-stream)(?:\s|$)/;
const ORPHAN_HELPER_RE = /^fleetest-(?:simstream|androidstream|devicepoll)$/;
const ORPHAN_RUN_RE = /\bapi\s+run(?:\s|$)/;

function isOrphanCommand(command: string, binaryDirs: readonly string[]): boolean {
  const { name, args } = splitCommand(command, binaryDirs);
  return ORPHAN_HELPER_RE.test(name) || (name === "fleetest" && ORPHAN_SUBCOMMAND_RE.test(args));
}

export interface OrphanCandidate {
  readonly pid: number;
  readonly command: string;
}

/** ps 出力(`ps -axo pid=,ppid=,command=`)から、孤児化した fleetest 常駐プロセスの候補(pid+command)を
 * 抽出する。対象: PPID が 1(親死亡で launchd に reparent 済み=誰の管理下にも無い)かつ、コマンドが
 * fleetest の常駐 api サブコマンド(live serve / host-metrics / monitor / run / device-stream。
 * `remote exec` 越しの device-stream も含む)、または配信ヘルパー(fleetest-simstream /
 * fleetest-androidstream / fleetest-devicepoll)であるもの。
 * PPID=1 以外(生きている拡張ホストの子)は絶対に対象にしない(複数ウィンドウ環境の安全条件)。
 * ここは**候補**の抽出まで —— 実際に殺すかは sweepOrphans が環境の印(isSpawnedByFleetest)で決める。 */
export function parseOrphanCandidates(psOutput: string, binaryDirs: readonly string[] = []): OrphanCandidate[] {
  const out: OrphanCandidate[] = [];
  for (const line of psOutput.split("\n")) {
    const trimmed = line.trim();
    if (!trimmed) {
      continue;
    }
    const match = trimmed.match(/^(\d+)\s+(\d+)\s+(.*)$/);
    if (!match) {
      continue;
    }
    const pid = Number(match[1]);
    const ppid = Number(match[2]);
    const command = match[3] ?? "";
    if (ppid !== ORPHAN_PPID) {
      continue;
    }
    if (!isOrphanCommand(command, binaryDirs)) {
      continue;
    }
    out.push({ pid, command });
  }
  return out;
}

/** parseOrphanCandidates の pid だけを返す(既存呼び手・テスト互換)。 */
export function parseOrphanPids(psOutput: string): number[] {
  return parseOrphanCandidates(psOutput).map((c) => c.pid);
}

/** 孤児へ送る signal。null = 送らない。**`api run` には何も送らない**(DR-385): 親の死を見た run は自分へ SIGTERM を
 *  送って後始末に入っている(ParentDeathWatch)ので、こちらの SIGTERM は2回目の中断になり強制終了させる。
 *  他の孤児(live serve/host-metrics/monitor/device-stream・配信ヘルパー)は後始末を持たないので SIGKILL。 */
export function orphanSignal(command: string, binaryDirs: readonly string[] = []): NodeJS.Signals | null {
  const { name, args } = splitCommand(command, binaryDirs);
  return name === "fleetest" && ORPHAN_RUN_RE.test(args) ? null : "SIGKILL";
}

/** 親を失って後始末に入っている run か(ParentDeathWatch が自分へ SIGTERM を送った後 = もう1回の SIGTERM は
 * 2回目の中断になる)。印(FT_PARENT_PID)の無い孤児は自分では止まらないので当たらない。起動時の掃除と同じ見分け方で、
 * 掃除が候補にしない `fleetest run`(MCP や fleetest が起こしたもの)も含める。 */
export async function findStoppingOrphanRuns(
  processes: readonly ResidentProcess[],
  binaryDirs: readonly string[] = [],
  readEnvironment: (pid: number) => Promise<string> = defaultDeps.readEnvironment,
): Promise<Set<number>> {
  const stopping = new Set<number>();
  for (const p of processes) {
    if (p.type !== "run" || p.ppid !== ORPHAN_PPID) {
      continue;
    }
    const { args } = splitCommand(p.command, binaryDirs);
    if (orphanSignal(p.command, binaryDirs) !== null && !/^run(?:\s|$)/.test(args)) {
      continue;
    }
    if (isSpawnedByFleetest(await readEnvironment(p.pid))) {
      stopping.add(p.pid);
    }
  }
  return stopping;
}

/** 候補プロセスの環境(`ps -Eo command= -p <pid>` の出力)に、拡張 / fleetest が起こした印
 * (`FT_PARENT_PID=<pid>`。childEnv.ts / FTCore.ParentDeathWatch)が在るか。
 * **印の無い同名プロセスは殺さない** —— 人が `nohup fleetest api monitor …` で検証用に起こした
 * ものは PPID=1 でコマンドも同じなので、コマンド文字列だけでは区別できない(実害:
 * 手で起こした検証用 monitor を拡張が SIGKILL していた)。印は拡張の全 spawn が付けるので、
 * 印が無い = ツールの外で起こされたもの。**同名だが `FT_PARENT_PID=` を含む別の変数名
 * (例 `FT_PARENT_PID_X=`)を印と読まない**ため単語境界で照合する */
export function isSpawnedByFleetest(envText: string): boolean {
  return /(^|\s)FT_PARENT_PID=\d+(\s|$)/.test(envText);
}

export interface OrphanSweepDeps {
  /** `ps -axo pid=,ppid=,command=` の出力 */
  listProcesses: () => Promise<string>;
  /** その pid の環境を含む行(`ps -Eo command= -p <pid>`)。読めなければ空文字 = 印なし扱い */
  readEnvironment: (pid: number) => Promise<string>;
  /** signal は orphanSignal が候補の command から決める(api run には呼ばない)。 */
  kill: (pid: number, signal: NodeJS.Signals) => void;
}

function execFileText(file: string, args: string[]): Promise<string> {
  return new Promise<string>((resolve, reject) => {
    // **maxBuffer を明示する** —— Node の既定は 1MB で、`ps -axo command=` は
    // 引数の長い行(xcodebuild・emulator・fleetest のサブプロセス)が並ぶと簡単に超える。
    // 超えると ERR_CHILD_PROCESS_STDIO_MAXBUFFER で**掃除が黙って無効化される**
    // (実害: 20台構成で毎回失敗していた)。監視対象が多い環境ほど
    // 掃除が要るのに、多いほど効かなくなる向きだった。monitorPanel.ts の ps も同じ 8MB
    execFile(file, args, { maxBuffer: 8 * 1024 * 1024, env: childEnv() }, (error, stdout) => {
      if (error) {
        reject(error);
        return;
      }
      resolve(stdout);
    });
  });
}

const defaultDeps: OrphanSweepDeps = {
  listProcesses: () => execFileText("ps", ["-axo", "pid=,ppid=,command="]),
  // 環境は**候補だけ**個別に読む(全プロセスの環境を1回で取ると1行が数百 KB になり maxBuffer を
  // 超える)。ps の -E は自分のプロセスだけ環境を出す = 他ユーザーの同名プロセスは印なし扱いで
  // 触らない(そもそも kill も EPERM)。**プラットフォームバイナリ(sleep 等・hardened)は環境を
  // 隠す**が、掃除の対象は全部 fleetest 自身のバイナリなので読める(実測: fleetest は
  // 1 件・sleep は 0 件)
  readEnvironment: async (pid) => {
    try {
      return await execFileText("ps", ["-Eo", "command=", "-p", String(pid)]);
    } catch {
      return "";
    }
  },
  kill: (pid, signal) => process.kill(pid, signal),
};

/** ps 実行→抽出→所有の確認→kill(signal は orphanSignal。null は残して知らせる)。エラーは握って log に1行
 * (掃除は best-effort、activate を失敗させない)。掃除した PID と、同名だが印が無くて
 * 見送った本数を log に報告する。 */
export async function sweepOrphans(
  log: (message: string) => void,
  deps: OrphanSweepDeps = defaultDeps,
  /** fleetest の置き場(binaryPathResolve.binaryDirs)。空白入りのフォルダに置いた実行ファイルはこれでしか見分けられない */
  binaryDirs: readonly string[] = [],
): Promise<void> {
  let psOutput: string;
  try {
    psOutput = await deps.listProcesses();
  } catch (error) {
    log(t("workbench.orphanSweep.detectFailedLog", { error: String(error) }));
    return;
  }

  const candidates = parseOrphanCandidates(psOutput, binaryDirs).filter((c) => c.pid !== process.pid);
  if (candidates.length === 0) {
    return;
  }

  const killed: number[] = [];
  const leftRunning: number[] = [];
  let skippedUnowned = 0;
  for (const c of candidates) {
    if (!isSpawnedByFleetest(await deps.readEnvironment(c.pid))) {
      skippedUnowned += 1;
      continue;
    }
    const signal = orphanSignal(c.command, binaryDirs);
    if (signal === null) {
      leftRunning.push(c.pid);
      continue;
    }
    try {
      deps.kill(c.pid, signal);
      killed.push(c.pid);
    } catch (error) {
      // ESRCH(既に終了済み)を含め、個別の失敗で全体を止めない。
      if ((error as NodeJS.ErrnoException)?.code !== "ESRCH") {
        log(t("workbench.orphanSweep.killFailedLog", { pid: c.pid, error: String(error) }));
      }
    }
  }
  if (killed.length > 0) {
    log(t("workbench.orphanSweep.sweptLog", { pids: killed.join(", ") }));
  }
  if (leftRunning.length > 0) {
    log(t("workbench.orphanSweep.runLeftLog", { pids: leftRunning.join(", ") }));
  }
  if (skippedUnowned > 0) {
    log(t("workbench.orphanSweep.skippedUnownedLog", { count: skippedUnowned }));
  }
}
