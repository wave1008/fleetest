// runBoardModel.ts
// デバイスモニターの「run ボード」(フリート横断の実行状況。DS-18)の純粋ロジック。
// vscode に依存しない(machineLockModel.ts と同じ立場)。**表示文字列は置かない** —— この
// ファイルは拡張バンドルと webview バンドルの両方に入る(src/webview/monitor/runBoard.js が
// 直接 import する。runLaneModel.ts と同じ形)ため、i18n/index.ts を import できない
// (CLAUDE.md「拡張と webview の両バンドルに入る .ts」の罠)。文言は呼び手が t() で作る。
//
// 供給元: `fleetest api monitor` の monitorRuns イベント(1行 = 1機械ぶん。machine 欠落 = 手元。
// monitorDeviceModel.ts の MonitorRunEntry/MonitorRunLane が生の NDJSON 型)。

/** 手元(machine 欠落)を表す内部キー。hostCharts.js の HM_LOCAL_LABEL(機械名の行キー)と
 * 同じ規律 —— 表示側で "local" という語に変換するのは呼び手(runBoard.js)の仕事。 */
export const LOCAL_MACHINE_KEY = "";

// **`remaining`(レーンごとの残り本数)は持たない** —— 供給側(FTCore.RunProgressLane)が
// 意図的に持たない欄(shared dispatch は同一 platform のレーンが1つのキューを共有するので、
// レーン別の残数は同じ数字が並ぶだけで誤読を招く)。run 全体の残りは total - done で足りる。
export interface RunBoardLane {
  readonly key: string;
  readonly name: string;
  readonly platform?: "ios" | "android";
  /** 実行中のシナリオ ID。**省略 = 待機中**(直前の1本を終えて次を待つ)。 */
  readonly scenario?: string;
  /** 実行中の単位のバリアント名。バリアントの無い run では省略(表示は scenarioUnitLabel)。 */
  readonly variant?: string;
  /** `scenario` が無いときは省略。 */
  readonly scenarioElapsedSeconds?: number;
}

/** 準備中の端末ごとの供給の段階(MonitorRunSupply と同じ形。FTCore.RunProgressSupply)。
 * name が空文字 = 端末に属さない共有の段階(ランナーのビルド)。 */
export interface RunBoardSupply {
  readonly name: string;
  readonly platform?: "ios" | "android";
  readonly step: string;
}

/** 1 run(1機械ぶん)。ネットワークから届く生の形(machine/receivedAtMs は畳み込みの側が足す)。 */
export interface RunBoardRawRun {
  readonly pid: number;
  /** "building"(シナリオのビルド中)/ "preparing"(デバイスの供給中)/ "compiling"(Vision のコンパイル待ち)/ "running"。 */
  readonly phase: string;
  /** 結果を捨てて振り直した累計。 */
  readonly requeued: number;
  /** レーンが離脱した累計。 */
  readonly laneDropouts: number;
  /** デバイスへ送った操作の累計(増えるだけ。actionTachometerModel.ts が速さへ畳む)。 */
  readonly actions: number;
  /** 準備中の端末ごとの供給の段階。空 = 段階の情報なし(推測で埋めない)。 */
  readonly supply: readonly RunBoardSupply[];
  /** `RunRecorder` が無い経路(--dry-run/--debug 等)では省略されうる。省略時は pid が代わりの鍵。 */
  readonly runID?: string;
  readonly runGroup?: string;
  readonly issuer?: string;
  readonly mine: boolean;
  /** 属するジョブ(RunBoardJob.jobID)。属さなければ省略。 */
  readonly jobID?: string;
  readonly project: string;
  /** プロファイル無し実行では省略されうる。 */
  readonly profile?: string;
  readonly elapsedSeconds: number;
  readonly total: number;
  readonly done: number;
  readonly failed: number;
  /** この run の中で凍結で離脱した・白紙を検出した・文字消えを検出したデバイスの数(MonitorRunEntry と同じ)。 */
  readonly frozenDevices: number;
  readonly blankDevices: number;
  readonly textlessDevices: number;
  readonly etaSeconds?: number;
  readonly lanes: readonly RunBoardLane[];
  /** 全シナリオの後の動画の切り出しの進み(切り出しの間だけ)。 */
  readonly videoClips?: RunBoardVideoClips;
}

export interface RunBoardVideoClips {
  readonly done: number;
  readonly total: number;
}

/** ジョブの予定の run 1行(MonitorJobRun と同じ形)。state の未知の値は落とさず運ぶ(jobRunKind が pending へ寄せる)。 */
export interface RunBoardJobRun {
  readonly project: string;
  readonly profile: string;
  readonly state: string;
  readonly machines: readonly string[];
  /** その run の予定のシナリオ本数(複数マシン分担なら全体)。無い = 未確定(ProtocolVersion 85)。 */
  readonly scenarios?: number;
  /** 終端の行だけ。終えた本数。無い = 不明(ProtocolVersion 85)。 */
  readonly scenariosDone?: number;
}

/** 機械の次の run の準備中(MonitorJobPreparing と同じ形)。machine の "local" は手元(LOCAL_MACHINE_KEY)を指す。 */
export interface RunBoardJobPreparing {
  readonly machine: string;
  readonly stage: string;
  readonly project: string;
  readonly profile: string;
}

/** run の上の1階層のジョブ(MonitorJob と同じ形)。入れ子のジョブは無い。 */
export interface RunBoardJob {
  readonly jobID: string;
  readonly title: string;
  readonly issuer?: string;
  readonly mine: boolean;
  readonly elapsedSeconds: number;
  readonly runs: readonly RunBoardJobRun[];
  readonly preparing: readonly RunBoardJobPreparing[];
}

/** 控えに畳んだあとのジョブ。machine / receivedAtMs の意味は RunBoardRun と同じ(秒読みの基準)。 */
export interface RunBoardJobEntry extends RunBoardJob {
  readonly machine?: string;
  readonly receivedAtMs: number;
}

/** 控えに畳んだあとの1 run。machine は undefined = 手元(MonitorDevice.machine と同じ規約)。 */
export interface RunBoardRun extends RunBoardRawRun {
  readonly machine?: string;
  /** applyMonitorRunsEvent がこの run を畳んだ時刻(ms)。elapsedSeconds/etaSeconds はこの時刻
   * 時点の値なので、秒読みは読み手が (now - receivedAtMs)/1000 を足して進める(DS-18.3)。 */
  readonly receivedAtMs: number;
}

/** 1機械ぶんの控え。observed:false でも runs は消さない(machineLockModel.ts の
 * MachineLock と同じ理由 —— 「不明」と「無い」を混ぜないための保持で、**実際の表示・集計は
 * observed===true のときしか読まない**。呼び手は machineRunStatus / buildRunGroups を通すこと)。 */
export interface MachineRunsEntry {
  readonly observed: boolean;
  readonly runs: readonly RunBoardRun[];
  /** その機械が見ているジョブ。runs と同じ規律(observed:false でも消さず、表示・集計は observed のときだけ読む) */
  readonly jobs: readonly RunBoardJobEntry[];
  /** その機械のサーバーの控え(DS-18.10)。表示は machineServicesNotes を通す */
  readonly services: readonly RunBoardServicesLease[];
}

/** サーバーの控え1つ(MonitorServicesLease と同じ形。DS-18.10)。 */
export interface RunBoardServicesLease {
  readonly project: string;
  readonly profile: string;
  readonly holder: string;
  readonly pid: number;
  readonly phase: string;
  readonly orphan: boolean;
  /** 監視の自動の回収が消せなかったときだけ(DR-279) */
  readonly reapFailure?: { readonly root: string; readonly reason?: string };
}

/** applyMonitorRunsEvent への入力(monitorRuns イベント1件。webview 側は postMessage の
 * "monitorRuns" 型をそのまま渡せる形にしてある)。 */
export interface MonitorRunsEventInput {
  readonly machine?: string;
  readonly observed: boolean;
  readonly runs: readonly RunBoardRawRun[];
  /** **必須**(ProtocolVersion 76。古い形を空で吸わない)。 */
  readonly jobs: readonly RunBoardJob[];
  readonly services: readonly RunBoardServicesLease[];
}

/** monitorRuns イベント1件を控えへ畳む(不変。新しい Map を返す。machineLockModel.ts の
 * applyMachineLockEvent と同じ形)。 */
export function applyMonitorRunsEvent(
  current: ReadonlyMap<string, MachineRunsEntry>,
  event: MonitorRunsEventInput,
  nowMs: number = Date.now(),
): Map<string, MachineRunsEntry> {
  const key = event.machine ?? LOCAL_MACHINE_KEY;
  const next = new Map(current);
  if (!event.observed) {
    // **控えを消さない**(machineLockModel.ts と同じ理由)。直前の一覧は残すが、observed:false の
    // 間は buildRunGroups/machineRunStatus のどちらも読まない = 表示には出ない。
    const previous = current.get(key);
    next.set(key, {
      observed: false, runs: previous?.runs ?? [], jobs: previous?.jobs ?? [], services: previous?.services ?? [],
    });
    return next;
  }
  next.set(key, {
    observed: true,
    runs: event.runs.map((run) => ({ ...run, machine: event.machine, receivedAtMs: nowMs })),
    jobs: event.jobs.map((job) => ({ ...job, machine: event.machine, receivedAtMs: nowMs })),
    services: event.services,
  });
  return next;
}

/** マシンの行に出すサーバーの1件(DS-18.10)。kind の順はそのまま表示の順。 */
export interface MachineServicesNote {
  readonly kind: "running" | "starting" | "stopping" | "orphan";
  /** "run" / "owner"(ツールチップの対処が違う) */
  readonly holder: string;
  readonly project: string;
  readonly profile: string;
  readonly pid: number;
  /** orphan のうち、監視の自動の回収が消せなかったものだけ(ツールチップで手での片付け方を出す) */
  readonly reapFailure?: { readonly root: string; readonly reason?: string };
}

/** その機械で run 以外が持つサーバー(`services up` の常駐)と、持ち主が生きていないサーバー(DS-18.10)。
 * **run が持っていて生きている控えは停止中だけ出す**(起動中・稼働中はその run の行が言う。run の行は台帳が消えた後の
 * 停止の間は無いので、出さないとサーバーを止めている機械が「空き」に見える)。観測できていない機械は空(不明を混ぜない)。
 * 並びは kind の順(稼働中 → 起動中 → 停止中 → 持ち主なし)→ 届いた順。 */
export function machineServicesNotes(
  state: ReadonlyMap<string, MachineRunsEntry>,
  machine: string,
): readonly MachineServicesNote[] {
  const entry = state.get(machine);
  if (!entry || !entry.observed) {
    return [];
  }
  const order: readonly MachineServicesNote["kind"][] = ["running", "starting", "stopping", "orphan"];
  const notes: MachineServicesNote[] = [];
  for (const lease of entry.services) {
    let kind: MachineServicesNote["kind"] | undefined;
    if (lease.orphan) {
      kind = "orphan";
    } else if (lease.phase === "tearingDown") {
      kind = "stopping";
    } else if (lease.holder === "owner") {
      kind = lease.phase === "starting" ? "starting" : "running";
    }
    if (kind !== undefined) {
      notes.push({
        kind, holder: lease.holder, project: lease.project, profile: lease.profile, pid: lease.pid,
        ...(kind === "orphan" && lease.reapFailure ? { reapFailure: lease.reapFailure } : {}),
      });
    }
  }
  return notes
    .map((note, index) => ({ note, index }))
    .sort((a, b) => order.indexOf(a.note.kind) - order.indexOf(b.note.kind) || a.index - b.index)
    .map(({ note }) => note);
}

export type MachineRunStatus = "running" | "idle" | "unknown";

/** ヘッダの機械要約(● 実行中 / ○ 空き / ? 不明)。控えが無い機械(一度も monitorRuns を
 * 受けていない)も unknown —— 「不明」と「空き」を混ぜない(観測できているが 0 本だけが idle)。 */
export function machineRunStatus(
  state: ReadonlyMap<string, MachineRunsEntry>,
  machine: string,
): MachineRunStatus {
  const entry = state.get(machine);
  if (!entry || !entry.observed) {
    return "unknown";
  }
  return entry.runs.length > 0 ? "running" : "idle";
}

export interface RunBoardGroup {
  /** runGroup → runID → `<machine>#<pid>` の順(単機 run はそれ自身で1グループ。
   * DS-18.5)。runID も省略されうる経路(--dry-run/--debug 等)があるので
   * pid まで落ちるが、**pid は機械ごとの番号なので機械名で名前空間を切る**。 */
  readonly groupKey: string;
  readonly mine: boolean;
  readonly issuer?: string;
  readonly project: string;
  /** プロファイル無し実行では省略されうる。 */
  readonly profile?: string;
  /** 束ねた run 全体の合計(機械分担の run はレーンでなく run 単位で合算する)。 */
  /** **束ねた run の中で最も進んだ段階**(1つでも走り出していれば "running")。機械分担の run は
   * 機械ごとに進みが違うので、片方が走り出したら進捗を出す。 */
  readonly phase: "building" | "preparing" | "compiling" | "running";
  /** 束ねた run の合計。**事実だけ**(判定・警告はしない。DS-18.5)。 */
  readonly requeued: number;
  readonly laneDropouts: number;
  /** 束ねた run の供給の段階の連結(machine 昇順の runs の順)。 */
  readonly supply: readonly RunBoardSupply[];
  readonly total: number;
  readonly done: number;
  readonly failed: number;
  /** 束ねた run の合計(複数マシンは足す。同じデバイスが別の機械に居ることは無い)。 */
  readonly frozenDevices: number;
  readonly blankDevices: number;
  readonly textlessDevices: number;
  /** 経過は最も長く走っている run(= 束ねた中の最大)。receivedAtMs 時点の値 —— 秒読みは
   * liveElapsedSeconds(elapsedSeconds, receivedAtMs, now) で進める。 */
  readonly elapsedSeconds: number;
  /** 全 run が動画の切り出し中のときだけ合計(1本でもシナリオを回していれば省く = 経過だけを出す)。 */
  readonly videoClips?: RunBoardVideoClips;
  /** 束ねた run のうち最も古い受信時刻(ms)。機械分担の run は各機械が別々に届くため、
   * elapsedSeconds の基準時刻として最も保守的な(= 遅れていない側の)値を使う。 */
  readonly receivedAtMs: number;
  /** 束ねた run(machine 昇順。"" が手元で必ず先頭に来る = 空文字は他のどの機械名よりも辞書順で先)。 */
  readonly runs: readonly RunBoardRun[];
}

/** observed:true の機械の run だけを runGroup で束ねる(DS-18.1/DS-18.5)。
 * unobserved の機械は丸ごと数えない・出さない(不明を実行中に混ぜない)。
 * 並びは「手元を含むグループ優先 → 先頭 run の machine 名 → groupKey」——
 * 複数 run が同時に走っているときの表示順を安定させるための判断で、設計に明記は無い。 */
export function buildRunGroups(state: ReadonlyMap<string, MachineRunsEntry>): readonly RunBoardGroup[] {
  const byGroupKey = new Map<string, RunBoardRun[]>();
  for (const entry of state.values()) {
    if (!entry.observed) {
      continue;
    }
    for (const run of entry.runs) {
      // **pid だけのときは機械名で名前空間を切る** —— pid は機械ごとに小さい数字なので、
      // 別の機械の同じ pid(41233 は両方にありうる)が1つの run に束ねられて進捗が合算される
      const key = run.runGroup ?? run.runID ?? `${run.machine ?? ""}#${run.pid}`;
      const list = byGroupKey.get(key);
      if (list) {
        list.push(run);
      } else {
        byGroupKey.set(key, [run]);
      }
    }
  }
  const groups: RunBoardGroup[] = [];
  for (const [groupKey, members] of byGroupKey) {
    const runs = [...members].sort((a, b) => (a.machine ?? "").localeCompare(b.machine ?? ""));
    // members は byGroupKey.set が要素ありで初期化するので必ず1件以上(noUncheckedIndexedAccess 対策の非null)。
    const first = runs[0]!;
    groups.push({
      groupKey,
      mine: first.mine,
      issuer: first.issuer,
      phase: mostAdvancedPhase(runs),
      requeued: sum(runs.map((run) => run.requeued)),
      laneDropouts: sum(runs.map((run) => run.laneDropouts)),
      supply: runs.flatMap((run) => run.supply),
      project: first.project,
      profile: first.profile,
      total: sum(runs.map((r) => r.total)),
      done: sum(runs.map((r) => r.done)),
      failed: sum(runs.map((r) => r.failed)),
      frozenDevices: sum(runs.map((r) => r.frozenDevices)),
      blankDevices: sum(runs.map((r) => r.blankDevices)),
      textlessDevices: sum(runs.map((r) => r.textlessDevices)),
      elapsedSeconds: Math.max(...runs.map((r) => r.elapsedSeconds)),
      videoClips: runs.every((r) => r.videoClips !== undefined)
        ? {
            done: sum(runs.map((r) => r.videoClips!.done)),
            total: sum(runs.map((r) => r.videoClips!.total)),
          }
        : undefined,
      receivedAtMs: Math.min(...runs.map((r) => r.receivedAtMs)),
      runs,
    });
  }
  return groups.sort((a, b) => {
    const aLocal = a.runs.some((r) => r.machine === undefined);
    const bLocal = b.runs.some((r) => r.machine === undefined);
    if (aLocal !== bLocal) {
      return aLocal ? -1 : 1;
    }
    // 各グループの runs も1件以上保証されている(上の groups.push と同じ不変条件)。
    const machineOrder = (a.runs[0]!.machine ?? "").localeCompare(b.runs[0]!.machine ?? "");
    if (machineOrder !== 0) {
      return machineOrder;
    }
    return a.groupKey.localeCompare(b.groupKey);
  });
}

// ---- ジョブ(run の上の1階層。ProtocolVersion 76)----------------------------------------------

export type JobRunKind = "passed" | "failed" | "running" | "canceled" | "skipped" | "pending";

/** 行の state を数え方・ホバーの状態名の種類へ。**未知の値は pending と同じ扱い**(落とさず・壊さない)。 */
export function jobRunKind(state: string): JobRunKind {
  switch (state) {
    case "passed":
    case "failed":
    case "running":
    case "canceled":
    case "skipped":
      return state;
    default:
      return "pending";
  }
}

export interface JobCounts {
  /** 全行(M)。 */
  readonly total: number;
  /** 「run N/M」の N = passed + failed + canceled + skipped。 */
  readonly finished: number;
  readonly failed: number;
  readonly running: number;
  /** 待機 = pending(未知の state を含む)。 */
  readonly pending: number;
}

export function jobCounts(job: RunBoardJob): JobCounts {
  let finished = 0;
  let failed = 0;
  let running = 0;
  let pending = 0;
  for (const run of job.runs) {
    const kind = jobRunKind(run.state);
    if (kind === "pending") {
      pending += 1;
    } else if (kind === "running") {
      running += 1;
    } else {
      finished += 1;
      if (kind === "failed") {
        failed += 1;
      }
    }
  }
  return { total: job.runs.length, finished, failed, running, pending };
}

export interface JobScenarioCounts {
  readonly done: number;
  readonly total: number;
  /** 本数が未確定(scenarios 無し)の pending / running 行の数。n・m には足さない。 */
  readonly unresolved: number;
  /** 行の番号(文字列)→ その行でこれまでに見えた生の done の最大。呼び手が控えて次の `seen` に渡す。 */
  readonly seen: ReadonlyMap<string, number>;
}

/** ジョブの「scenario n/m」。
 * - running 行の done = 控えの run(jobID・project・profile が一致する全機械の記録)の done の合計。同じ project/profile の
 *   running 行が複数あれば最初の行にだけ寄せる。
 * - **生の done は行ごとにこれまでの最大を使う**(`seen`)。子の記録は子が終わると消えるが、行を終端にして scenariosDone を
 *   書くのは親が全部の子を待った後(片付けの後)なので、その間に生の合計が下がる。鍵は行の番号(同じ鍵の行 = regress.py の
 *   証人が後で走っても前の行の値と混ぜない。行は宣言順で、足されるのは末尾だけ)。
 * - 終端の行は scenariosDone。不明なら見えた最大で埋める(分母は scenarios があればそれ・無ければ見えた最大)。
 *   canceled / skipped は分母も終えた本数だけ(もう回らない分を残さない)。
 * - 行ごとに done はその行の本数で抑える(runFinished の skipped は対象外を含むが runStarted の total は含まない経路がある)。 */
export function jobScenarioCounts(
  job: { readonly jobID: string; readonly runs: readonly RunBoardJobRun[] },
  state: ReadonlyMap<string, MachineRunsEntry>,
  seen: ReadonlyMap<string, number> = new Map(),
): JobScenarioCounts {
  let done = 0;
  let total = 0;
  let unresolved = 0;
  const nextSeen = new Map<string, number>();
  const liveTaken = new Set<string>();
  const liveDone = (row: RunBoardJobRun): number => {
    let sum = 0;
    for (const entry of state.values()) {
      if (!entry.observed) {
        continue;
      }
      for (const run of entry.runs) {
        if (run.jobID === job.jobID && run.project === row.project && (run.profile ?? "") === row.profile) {
          sum += run.done;
        }
      }
    }
    return sum;
  };
  job.runs.forEach((row, index) => {
    const key = String(index);
    const before = seen.get(key) ?? 0;
    const kind = jobRunKind(row.state);
    if (kind === "pending") {
      if (row.scenarios === undefined) {
        unresolved += 1;
      } else {
        total += row.scenarios;
      }
      return;
    }
    if (kind === "running") {
      const scope = `${row.project}\u0000${row.profile}`;
      let best = before;
      if (!liveTaken.has(scope)) {
        liveTaken.add(scope);
        best = Math.max(before, liveDone(row));
      }
      nextSeen.set(key, best);
      if (row.scenarios === undefined) {
        unresolved += 1;
        return;
      }
      total += row.scenarios;
      done += Math.min(best, row.scenarios);
      return;
    }
    if (before > 0) {
      nextSeen.set(key, before);
    }
    const rowDone = row.scenariosDone ?? before;
    const rowTotal = kind === "passed" || kind === "failed" ? (row.scenarios ?? rowDone) : rowDone;
    done += Math.min(rowDone, rowTotal);
    total += rowTotal;
  });
  return { done: Math.min(done, total), total, unresolved, seen: nextSeen };
}

/** ジョブは (machine, jobID) で識別する。見出しの行に置く要素の鍵に使う。 */
export function jobKey(job: { readonly machine?: string; readonly jobID: string }): string {
  return `${job.machine ?? LOCAL_MACHINE_KEY}\u0000${job.jobID}`;
}

/** observed:true の機械の控えからジョブの一覧を作る(run ボードの見出しの行に並べる)。
 * (machine, jobID) で一意(同じ鍵が重複して届けば最後の1件)。並びは手元 → 機械名 → 届いた順で固定。
 * observed:false の機械は出さない(不明を混ぜない)。 */
export function listJobs(state: ReadonlyMap<string, MachineRunsEntry>): readonly RunBoardJobEntry[] {
  const entries = [...state.entries()]
    .filter(([, entry]) => entry.observed)
    .sort(([a], [b]) => a.localeCompare(b));
  const byKey = new Map<string, RunBoardJobEntry>();
  for (const [, entry] of entries) {
    for (const job of entry.jobs) {
      const key = jobKey(job);
      byKey.delete(key);
      byKey.set(key, job);
    }
  }
  return [...byKey.values()];
}

/** ジョブが続いているかもしれないか(「全て終了」を止める判定。DS-18.11)。観測できている機械にジョブがある、または
 * **観測できなくなった機械が最後に知らせたジョブを持っている**(不明を空きに倒さない = 破壊的操作を誤って許さない。
 * machineLockModel.ts の `lock.held || !lock.observed` と同じ向き)。表示の一覧(listJobs)は observed の機械だけ。 */
export function jobsMayBeRunning(state: ReadonlyMap<string, MachineRunsEntry>): boolean {
  for (const entry of state.values()) {
    if (entry.jobs.length > 0) {
      return true;
    }
  }
  return false;
}

/** run が1本も走っていない機械(ボード展開時に本体へ並べる)。`machine` は
 * `LOCAL_MACHINE_KEY` = 手元。**"running" は返さない** —— run がある機械は run の行として
 * 出るので、ここに出すと同じ機械が2行になる。 */
export interface MachineWithoutRuns {
  readonly machine: string;
  readonly status: Exclude<MachineRunStatus, "running">;
  /** run が無い間に親が次の run を用意している段階(複数対象の run のジョブが運ぶ)。観測できている(idle の)機械だけ。 */
  readonly preparing?: RunBoardJobPreparing;
}

/** 機械ごとの準備中の段階(観測できている機械のジョブから。同じ機械に複数あれば先に見つけた1件)。鍵は機械名("local" は手元)。 */
function preparingByMachine(state: ReadonlyMap<string, MachineRunsEntry>): Map<string, RunBoardJobPreparing> {
  const result = new Map<string, RunBoardJobPreparing>();
  for (const entry of state.values()) {
    if (!entry.observed) {
      continue;
    }
    for (const job of entry.jobs) {
      for (const item of job.preparing) {
        const key = item.machine === "local" ? LOCAL_MACHINE_KEY : item.machine;
        if (!result.has(key)) {
          result.set(key, item);
        }
      }
    }
  }
  return result;
}

/** `machines`(フリートに居る機械の母集団)のうち、`groups` のどの run も使っていないものを
 * 状態つきで返す。並びは `machines` の順(呼び手が local を先頭に置く)。
 * **観測できていない機械も落とさない**(「不明」として並べる = 空きと混ぜないための表示)。 */
export function machinesWithoutRuns(
  state: ReadonlyMap<string, MachineRunsEntry>,
  machines: readonly string[],
  groups: readonly RunBoardGroup[],
): readonly MachineWithoutRuns[] {
  const busy = new Set<string>();
  for (const group of groups) {
    for (const run of group.runs) {
      busy.add(run.machine ?? LOCAL_MACHINE_KEY);
    }
  }
  const preparing = preparingByMachine(state);
  const result: MachineWithoutRuns[] = [];
  for (const machine of machines) {
    if (busy.has(machine)) {
      continue;
    }
    const status = machineRunStatus(state, machine);
    const idle = status === "running" ? "idle" : status;
    const activity = idle === "idle" ? preparing.get(machine) : undefined;
    result.push(activity ? { machine, status: idle, preparing: activity } : { machine, status: idle });
  }
  return result;
}

/** 束ねた run の中で最も進んだ段階。1つでも走り出していれば進捗を出したいので running が最優先。 */
function mostAdvancedPhase(runs: readonly RunBoardRun[]): "building" | "preparing" | "compiling" | "running" {
  for (const phase of ["running", "compiling", "preparing"] as const) {
    if (runs.some((run) => run.phase === phase)) {
      return phase;
    }
  }
  return "building";
}

/** 端末の段階の進む順(ready・runnerBuild・pending は含めない。pending だけなら undefined = 「デバイスの準備を開始します」)。 */
export const SUPPLY_PROGRESS_STEPS = ["booting", "bridge", "configuring", "installing"] as const;
/** "allReady" = 端末の行が全部 ready(準備中なら「テストを開始しています」。実行中は何も添えない)。 */
export type SupplyStep = "services" | "runnerBuild" | (typeof SUPPLY_PROGRESS_STEPS)[number] | "allReady";

/** 準備中に出す段階を1つ選ぶ(台数は出さない = ユーザー決定)。①共有の行(サーバーの起動・ランナーのビルド)が最優先 ②端末は**いちばん進んでいる
 * 未完了の段階**(起動中とブリッジが混ざればブリッジ)③端末の行が全部 ready なら "allReady"。未知の段階だけ・空なら undefined
 * (呼び手は従来の文言)。
 * 表示文字列は置かない(webview が組む = このファイルは i18n を import できない) */
export function currentSupplyStep(supply: readonly RunBoardSupply[]): SupplyStep | undefined {
  if (supply.some((row) => row.name === "" && row.step === "services")) {
    return "services";
  }
  if (supply.some((row) => row.name === "" && row.step === "runnerBuild")) {
    return "runnerBuild";
  }
  const devices = supply.filter((row) => row.name !== "");
  const present = new Set(devices.map((row) => row.step));
  const step = [...SUPPLY_PROGRESS_STEPS].reverse().find((s) => present.has(s));
  if (step !== undefined) {
    return step;
  }
  return devices.length > 0 && devices.every((row) => row.step === "ready") ? "allReady" : undefined;
}

function sum(values: readonly number[]): number {
  return values.reduce((total, value) => total + value, 0);
}

/** 経過秒の秒読み(webview の時計で進める。DS-18.3)。負にはならない。 */
export function liveElapsedSeconds(baseSeconds: number, receivedAtMs: number, nowMs: number): number {
  return baseSeconds + Math.max(0, (nowMs - receivedAtMs) / 1000);
}

/** ジョブ全体の進み(%)= scenario の n/m。本数が未確定の run が残る(`+`)か分母が 0 なら null(仮の分母で出すと後で下がる)。
 * 切り捨て = 全部終わるまで 100 にしない */
export function jobScenarioPercent(counts: { done: number; total: number; unresolved: number }): number | null {
  if (counts.unresolved > 0 || counts.total <= 0) return null;
  return Math.floor((Math.min(counts.done, counts.total) * 100) / counts.total);
}
