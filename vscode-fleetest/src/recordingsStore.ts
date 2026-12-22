// recordingsStore.ts
// テストセッション(同名タブの一覧。recordings/index.json のある run と、録画しなかった完了済みの run)の列挙・読み込み。fs 直読みのみで vscode 非依存
// (monitorRecordingsController.ts から呼ぶ。テストは test/recordingsStore.test.mjs)。
//
// レイアウト: <workspaceRoot>/TestProjects/<project>/results/runs/<YYYY-MM>/<runID>/
//   recordings/index.json(録画があった run のみ) / run.json / scenarios/<name>.json

import * as fs from "node:fs/promises";
import * as path from "node:path";
import { isRecordingIndex, type RecordingIndex } from "./recordingsModel";
import { isRecord } from "./guards";

export interface RecordingSessionSummary {
  readonly project: string;
  /** 代表 runID(束ねたセッションでは最初の run。recordingsOpen はこれを送る)。 */
  readonly runID: string;
  /** このセッションを構成する run(単機なら1件。runID 昇順)。 */
  readonly runIDs: readonly string[];
  readonly startedAt: string;
  /** 表示用のマシン名(登録名へ読み替え済み。sessionMachineLabel)。古い/壊れた run.json では null。 */
  readonly machine: string | null;
  /** 束ねたセッションの全マシン(初出順・重複排除。読めないものは除く)。 */
  readonly machines: readonly string[];
  readonly passed: number | null;
  readonly failed: number | null;
  /** recordings/index.json がある(録画した)セッション。束ねたセッションは1つでもあれば true。
   *  false = 録画しなかった run(clipsAttempted・clipsFailed・sourcesFailed は null)。 */
  readonly recorded: boolean;
  /** recordings/index.json の同名フィールド(任意。無ければ null)。 */
  readonly clipsAttempted: number | null;
  readonly clipsFailed: number | null;
  /** 録画ソースが1本も使えなかったワーカー数(RecordingIndex.sourcesFailed)。 */
  readonly sourcesFailed: number | null;
  /** 束ね鍵(sessionGroup)。束に入らない run では null。 */
  readonly runGroup: string | null;
}

/** 一覧の表示上限(新しい順)。 */
const SESSION_LIMIT = 50;

async function readJson(filePath: string): Promise<unknown | null> {
  try {
    return JSON.parse(await fs.readFile(filePath, "utf8"));
  } catch {
    return null; // 存在しない/壊れた JSON は「無い」として扱う
  }
}

async function listDirNames(dir: string): Promise<string[]> {
  try {
    return (await fs.readdir(dir, { withFileTypes: true })).filter((e) => e.isDirectory()).map((e) => e.name);
  } catch {
    return [];
  }
}

function stringField(obj: Record<string, unknown> | null, key: string): string | undefined {
  const v = obj?.[key];
  return typeof v === "string" ? v : undefined;
}

function numberField(obj: Record<string, unknown> | null, key: string): number | undefined {
  const v = obj?.[key];
  return typeof v === "number" ? v : undefined;
}

/**
 * run.json 配置規則(Sources/FTCore/RunResultsStore.swift の runDir(resultsDir:runID:)と同じ導出。
 * 変更時は両方揃えること)。runID 先頭6桁が yyyyMM で無い(不正な runID)場合は "unknown" 配下。
 */
/**
 * **ホスト名 → 設定タブで付けたマシン名(ローカルエイリアス)**の読み替え表
 * (ユーザー決定: 記録側はエイリアスを持たず、読み手が読み替える)。
 * 供給元は CLI が書く `.fleetest/remote-hosts/<ホスト>.json` の `host`(ホスト名)と
 * `machineAlias`(表示用のエイリアス)。**ファイル名=鍵はホスト**で、エイリアスは欄として
 * 持つだけ(Sources/FTRemote/RemoteHostFacts.swift)。ディスパッチのたびに更新される。
 * **読み替えは表示だけ**で、LPT の同一マシン判定など記録側の照合は run.json の host のまま。
 * 表に無いホスト名はそのまま出す(まだディスパッチしていない機械・別の人の機械)。
 */
async function readMachineAliases(workspaceRoot: string): Promise<Map<string, string>> {
  const dir = path.join(workspaceRoot, ".fleetest", "remote-hosts");
  let files: string[];
  try {
    files = (await fs.readdir(dir)).filter((f) => f.endsWith(".json")).sort();
  } catch {
    return new Map();
  }
  const aliases = new Map<string, string>();
  for (const file of files) {
    const raw = await readJson(path.join(dir, file));
    const record = isRecord(raw) ? raw : null;
    const host = stringField(record, "host");
    const alias = stringField(record, "machineAlias");
    if (host === undefined || host === "" || alias === undefined || alias === "") {
      continue;
    }
    // 同じ機械に複数のエイリアスが向いていたら **手元("local")を優先**し、他は先勝ち
    // (ファイル名昇順)。手元をリモート名で呼ぶと、同じ機械の run が2つの名前で並ぶ
    if (!aliases.has(host) || alias === "local") {
      aliases.set(host, alias);
    }
  }
  return aliases;
}

/** セッションのマシン表示名。run.json の `host`(ホスト名)を
 *  マシン名(エイリアス)へ読み替える。表に無ければホスト名のまま出す。 */
function sessionMachineLabel(
  meta: Record<string, unknown> | null, aliases: ReadonlyMap<string, string>,
): string | null {
  const host = stringField(meta, "host");
  if (host === undefined || host === "") {
    return null;
  }
  return aliases.get(host) ?? host;
}

function runDirFor(workspaceRoot: string, project: string, runID: string): string {
  const runsDir = path.join(workspaceRoot, "TestProjects", project, "results", "runs");
  if (runID.length < 6) {
    return path.join(runsDir, "unknown", runID);
  }
  const month = `${runID.slice(0, 4)}-${runID.slice(4, 6)}`;
  return path.join(runsDir, month, runID);
}

/**
 * run がセッションになるかを判定し、録画の索引を返す。
 * - index.json が有効 → 録画あり
 * - index.json が**無く** run.json に finishedAt がある → 録画なし(空の索引)。finishedAt の無い
 *   run は実行中か異常終了で、録画あり run も index.json は全ワーカー終了後に書かれるので揃う
 * - index.json が**あるのに読めない**(壊れた・v1)→ 対象外。録画なしと誤って見せない
 */
async function readSessionIndex(
  runDir: string, meta: Record<string, unknown> | null,
): Promise<{ index: RecordingIndex; recorded: boolean } | null> {
  const indexPath = path.join(runDir, "recordings", "index.json");
  const indexRaw = await readJson(indexPath);
  if (isRecordingIndex(indexRaw)) {
    return { index: indexRaw, recorded: true };
  }
  if (await pathExists(indexPath)) {
    return null;
  }
  if (stringField(meta, "finishedAt") === undefined) {
    return null;
  }
  return { index: { schemaVersion: 2, recordings: [] }, recorded: false };
}

async function pathExists(filePath: string): Promise<boolean> {
  try {
    await fs.access(filePath);
    return true;
  } catch {
    return false;
  }
}

/** 1度に並列で読む run の数。読みは拡張ホスト全体で共有の libuv スレッドプール(既定4本)に並ぶので、増やしても速くならず
 *  他の拡張を待たせ、一覧が埋まった後に捨てる読みも増える。
 *  32 自体は比べて決めた値ではない(最適は未計測)。 */
const READ_CHUNK = 32;

/** 束の鍵より前まで探す幅。鍵は親の機械・runID は run を回した機械の時計なので、遅れた時計の機械の run は鍵より前に並ぶ。
 *  これより大きくずれた機械の run は束に入らず、単独のセッションになる。
 *  1時間は時計のずれの余裕で、必要な量は未計測(手元の記録では鍵より前の runID は0件)。大きくすると読み進める run が増える。 */
const GROUP_CLOCK_SLACK_MS = 60 * 60 * 1000;

/** その束の run があり得る最小の runID の先頭(これより小さい runID は束に入らない)。鍵の形は runID と同じ
 *  (RunRecorder.makeRunGroupID)。形が違えば空文字 = 下限なし(全件を見る)。 */
function groupFloor(group: string): string {
  const m = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})Z/.exec(group);
  if (m === null) {
    return "";
  }
  const at = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]));
  // ISO 8601(ミリ秒・Z 付き)→ runID の先頭と同じ yyyyMMdd-HHmmss
  return new Date(at - GROUP_CLOCK_SLACK_MS).toISOString().replace(/[-:]/g, "").replace("T", "-").slice(0, 15);
}

/** この runID はこの鍵の束に入り得るか。**一覧の束ね・読み進めの停止・開くときの解決が同じ答えを使う**
 *  (割れると、一覧に出ている run を開いた結果にその run が居なくなる)。 */
function canBelongToGroup(runID: string, group: string): boolean {
  return runID >= groupFloor(group);
}

/** run が入る束の鍵。鍵が無い・空・束に入り得ない(canBelongToGroup)run は null = 単独のセッション。 */
function sessionGroup(meta: Record<string, unknown> | null, runID: string): string | null {
  const group = stringField(meta, "runGroup");
  return group === undefined || group === "" || !canBelongToGroup(runID, group) ? null : group;
}

interface RunRef {
  readonly project: string;
  readonly runID: string;
  readonly runDir: string;
}

/** 名前だけを集めて新しい順(runID 降順)に並べる(run の中は読まない)。 */
async function listRunRefs(workspaceRoot: string, projects: readonly string[]): Promise<RunRef[]> {
  const refs: RunRef[] = [];
  for (const project of projects) {
    const runsDir = path.join(workspaceRoot, "TestProjects", project, "results", "runs");
    for (const month of await listDirNames(runsDir)) {
      const monthDir = path.join(runsDir, month);
      for (const runID of await listDirNames(monthDir)) {
        refs.push({ project, runID, runDir: path.join(monthDir, runID) });
      }
    }
  }
  return refs.sort((a, b) => (a.runID < b.runID ? 1 : a.runID > b.runID ? -1 : 0));
}

async function readSessionSummary(
  ref: RunRef, aliases: ReadonlyMap<string, string>,
): Promise<RecordingSessionSummary | null> {
  const metaRaw = await readJson(path.join(ref.runDir, "run.json"));
  const meta = isRecord(metaRaw) ? metaRaw : null;
  const session = await readSessionIndex(ref.runDir, meta);
  if (session === null) {
    return null;
  }
  // isRecordingIndex は clipsAttempted/clipsFailed の型を検証しない(型不一致でも
  // index 全体は有効なまま)ため、ここで record として再取得し stringField/numberField と同じ
  // 寛容さで読む。
  const indexRecord = session.index as unknown as Record<string, unknown>;
  const machine = sessionMachineLabel(meta, aliases);
  return {
    project: ref.project,
    runID: ref.runID,
    runIDs: [ref.runID],
    startedAt: stringField(meta, "startedAt") ?? ref.runID,
    machine,
    machines: machine === null ? [] : [machine],
    passed: numberField(meta, "passed") ?? null,
    failed: numberField(meta, "failed") ?? null,
    recorded: session.recorded,
    clipsAttempted: numberField(indexRecord, "clipsAttempted") ?? null,
    clipsFailed: numberField(indexRecord, "clipsFailed") ?? null,
    sourcesFailed: numberField(indexRecord, "sourcesFailed") ?? null,
    runGroup: sessionGroup(meta, ref.runID),
  };
}

/** セッションになる run(readSessionIndex)を新しい順(runID 降順)に列挙する。上限 SESSION_LIMIT 件。
 *  onlyProject を渡すとそのプロジェクトだけ(上限はそのプロジェクト内で数える)。省略で全プロジェクト横断。
 *  **上限に届いても、表示する束の残りの run があり得る間は読み進める**(止めると束の件数と代表の runID が欠ける)。 */
export async function listRecordingSessions(
  workspaceRoot: string, onlyProject?: string,
): Promise<RecordingSessionSummary[]> {
  const aliases = await readMachineAliases(workspaceRoot);
  const projects = onlyProject === undefined
    ? await listDirNames(path.join(workspaceRoot, "TestProjects")) : [onlyProject];
  const refs = await listRunRefs(workspaceRoot, projects);
  const sessions: RecordingSessionSummary[] = [];
  let top: RecordingSessionSummary[] = [];
  for (let at = 0; at < refs.length; at += READ_CHUNK) {
    const chunk = await Promise.all(
      refs.slice(at, at + READ_CHUNK).map((ref) => readSessionSummary(ref, aliases)));
    sessions.push(...chunk.filter((s) => s !== null));
    top = mergeSessionsByRunGroup(sessions).slice(0, SESSION_LIMIT);
    const next = refs[at + READ_CHUNK];
    if (next !== undefined && top.length === SESSION_LIMIT
        && top.every((s) => s.runGroup === null || !canBelongToGroup(next.runID, s.runGroup))) {
      break;
    }
  }
  return top;
}

/**
 * **同じ実行から分かれた run を1セッションに束ねる**(docs/results-json.md の runGroup)。
 * デバイスが複数の機械にまたがるプロファイルは機械ごとに別 run になるため、束ねないと
 * 「Mac ごとにセッションが並ぶ」。束に入らない run(`sessionGroup` が null)は
 * **束ねない** —— profile 名と開始時刻からの推測は、同じプロファイルの連続実行や
 * 機械間の時計ずれで別の実行を混ぜるので採らない。
 * 入力は runID 降順。代表は**最も古い run**(親が最初に起こした = 一覧の並びと同じ基準)。
 */
function mergeSessionsByRunGroup(sessions: readonly RecordingSessionSummary[]): RecordingSessionSummary[] {
  const merged: RecordingSessionSummary[] = [];
  const indexByGroup = new Map<string, number>();
  for (const session of sessions) {
    // 鍵はプロジェクトを跨がない(同じ鍵が別プロジェクトに出ることはないが、束ねる単位は
    // あくまで1プロジェクト内の run なので鍵に project を含める)
    const key = session.runGroup === null ? null : `${session.project}\u0000${session.runGroup}`;
    const at = key === null ? undefined : indexByGroup.get(key);
    if (key === null || at === undefined) {
      if (key !== null) {
        indexByGroup.set(key, merged.length);
      }
      merged.push(session);
      continue;
    }
    merged[at] = combineSessions(merged[at]!, session);
  }
  return merged;
}

/** 束ねた1件。件数は合計・開始時刻は最も早いもの・デバイスとマシンは初出順で重複排除。 */
function combineSessions(
  first: RecordingSessionSummary,
  next: RecordingSessionSummary,
): RecordingSessionSummary {
  const sum = (a: number | null, b: number | null): number | null =>
    a === null && b === null ? null : (a ?? 0) + (b ?? 0);
  // 入力は runID 降順なので next のほうが古い。代表と開始時刻は古い側に寄せる
  const machines = [...first.machines];
  for (const machine of next.machines) {
    if (!machines.includes(machine)) {
      machines.push(machine);
    }
  }
  return {
    project: first.project,
    runID: next.runID,
    runIDs: [...first.runIDs, next.runID].sort(),
    startedAt: next.startedAt < first.startedAt ? next.startedAt : first.startedAt,
    machine: next.machine ?? first.machine,
    machines,
    passed: sum(first.passed, next.passed),
    failed: sum(first.failed, next.failed),
    recorded: first.recorded || next.recorded,
    clipsAttempted: sum(first.clipsAttempted, next.clipsAttempted),
    clipsFailed: sum(first.clipsFailed, next.clipsFailed),
    sourcesFailed: sum(first.sourcesFailed, next.sourcesFailed),
    runGroup: first.runGroup,
  };
}

/**
 * runID と同じセッション(= 同じ sessionGroup)を構成する run をすべて返す(runID 昇順)。
 * 束に入らない run はその run 単体。**再生ビューを開くときの解決はここだけ** —— webview から
 * 受け取った一覧を信じずにディスクから引き直す(一覧は古くなりうる)。
 */
export async function resolveSessionRunIDs(
  workspaceRoot: string, project: string, runID: string,
): Promise<string[]> {
  const meta = await readJson(path.join(runDirFor(workspaceRoot, project, runID), "run.json"));
  const group = sessionGroup(isRecord(meta) ? meta : null, runID);
  if (group === null) {
    return [runID];
  }
  const refs = (await listRunRefs(workspaceRoot, [project])).filter((ref) => canBelongToGroup(ref.runID, group));
  const found: string[] = [];
  for (let at = 0; at < refs.length; at += READ_CHUNK) {
    const chunk = refs.slice(at, at + READ_CHUNK);
    const metas = await Promise.all(chunk.map((ref) => readJson(path.join(ref.runDir, "run.json"))));
    metas.forEach((candidate, i) => {
      if (sessionGroup(isRecord(candidate) ? candidate : null, chunk[i]!.runID) === group) {
        found.push(chunk[i]!.runID);
      }
    });
  }
  return found.length === 0 ? [runID] : found.sort();
}

export interface RecordingSessionDetailRaw {
  readonly runDir: string;
  /** 録画しなかった run(recorded=false)では recordings が空の索引。 */
  readonly index: RecordingIndex;
  readonly recorded: boolean;
  /** 表示用のマシン名(登録名へ読み替え済み。sessionMachineLabel)。読めなければ null。 */
  readonly machine: string | null;
  /** scenarios/*.json の生 JSON(ScenarioRunRecord 相当)。検証・変換は呼び出し側
   * (recordingsModel.ts の extractScenarioFailureSource)が行う。 */
  readonly scenarios: readonly unknown[];
}

/** セッション詳細(index.json + scenarios/*.json)を読む。セッションにならない run(readSessionIndex)は null。 */
export async function loadRecordingSessionDetail(
  workspaceRoot: string,
  project: string,
  runID: string,
): Promise<RecordingSessionDetailRaw | null> {
  const runDir = runDirFor(workspaceRoot, project, runID);
  const metaRaw = await readJson(path.join(runDir, "run.json"));
  const meta = isRecord(metaRaw) ? metaRaw : null;
  const session = await readSessionIndex(runDir, meta);
  if (session === null) {
    return null;
  }
  const scenariosDir = path.join(runDir, "scenarios");
  let files: string[] = [];
  try {
    files = (await fs.readdir(scenariosDir)).filter((f) => f.endsWith(".json"));
  } catch {
    files = [];
  }
  const scenarios = (await Promise.all(files.map((f) => readJson(path.join(scenariosDir, f))))).filter(
    (s) => s !== null,
  );
  const machine = sessionMachineLabel(meta, await readMachineAliases(workspaceRoot));
  return { runDir, index: session.index, recorded: session.recorded, machine, scenarios };
}

/** run.json の effectiveSettings(docs/results-json.md)。寛容に読む(欠落した欄は null)。 */
export interface RunMetaEffectiveSettings {
  readonly heal: boolean | null;
  readonly fmTextVisibilityCheck: boolean | null;
  readonly screenLooksLike: boolean | null;
  readonly ocrTextVisibilityCheck: boolean | null;
}

/** エクスポート(resultsExportModel.ts)が使う run.json の断片。host/profile は生の
 *  (エイリアス変換前の)値のまま返す —— シナリオ側(scenarios/*.json 自身の host/profile)が
 *  欠けているときのフォールバックにしか使わないため、表示用のマシン名読み替え
 *  (sessionMachineLabel)は不要。 */
export interface RunMetaFragment {
  readonly profile: string | null;
  readonly host: string | null;
  readonly startedAt: string | null;
  readonly finishedAt: string | null;
  readonly trigger: string | null;
  readonly issuer: string | null;
  readonly effectiveSettings: RunMetaEffectiveSettings | null;
}

function booleanField(obj: Record<string, unknown> | null, key: string): boolean | null {
  const v = obj?.[key];
  return typeof v === "boolean" ? v : null;
}

/** run.json を寛容に読む(欠落・壊れたファイルは全欄 null)。 */
export async function loadRunMeta(runDir: string): Promise<RunMetaFragment> {
  const metaRaw = await readJson(path.join(runDir, "run.json"));
  const meta = isRecord(metaRaw) ? metaRaw : null;
  const effectiveSettingsRaw = isRecord(meta?.effectiveSettings) ? meta.effectiveSettings : null;
  const effectiveSettings: RunMetaEffectiveSettings | null = effectiveSettingsRaw === null ? null : {
    heal: booleanField(effectiveSettingsRaw, "heal"),
    fmTextVisibilityCheck: booleanField(effectiveSettingsRaw, "fmTextVisibilityCheck"),
    screenLooksLike: booleanField(effectiveSettingsRaw, "screenLooksLike"),
    ocrTextVisibilityCheck: booleanField(effectiveSettingsRaw, "ocrTextVisibilityCheck"),
  };
  return {
    profile: stringField(meta, "profile") ?? null,
    host: stringField(meta, "host") ?? stringField(meta, "machine") ?? null,
    startedAt: stringField(meta, "startedAt") ?? null,
    finishedAt: stringField(meta, "finishedAt") ?? null,
    trigger: stringField(meta, "trigger") ?? null,
    issuer: stringField(meta, "issuer") ?? null,
    effectiveSettings,
  };
}
