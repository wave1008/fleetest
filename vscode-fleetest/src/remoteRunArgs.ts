// remoteRunArgs.ts
// このファイルが持つのは2つ:
// (a) リモートホスト登録簿(machine/host/dir)の正規化・解決・差分計算。設定タブのホスト表
//     (マシン/ホスト/作業ベースディレクトリ)を支える。登録簿の正は CLI の LocalConfig(~/.config/fleetest/config.json。
//     `fleetest api remote-machines` 経由。remoteHostsController.ts が spawn を担う)。
// (b) DeviceCommandSource/deviceCommandArgs。「既存デバイスを追加」ダイアログで特定のマシンから
//     デバイス候補(device-catalog/installed-devices/create-device)を取得するときに使う。
//
// run のディスパッチ(その run がリモートへ出るかどうか)はここには一切関わらない ——
// 今は CLI が実行プロファイルの devices[].machine から判定する(拡張側は関与しない)。
//
// vscode 非依存の純粋関数(config.ts/remoteHostsController.ts から呼ぶ。テストは runHandler.ts を
// 経由せず直接 import する — runHandler.ts は testTree.ts 経由でトップレベル `new vscode.TestTag` を
// 実行し vscode-stub で落ちるため)。

export interface RemoteHostEntry {
  /** マシン名(設定タブで付ける名前)。プロファイルの `machine` 欄・`--runner` に書くのはこれ。
   * **JSON キーは "machine"**(CLI の --import は未知のキーを断る = 旧キー "name" も通らない)。 */
  readonly machine: string;
  readonly host: string;
  /** リモート専用ベースディレクトリ(tool/ = クローン, work/ = Projects・results・.build。
   * 空なら CLI 既定 "~/fleetest-runner"。そのマシンのローカルインストールと同じパスを
   * 指定してはならない — rsync --delete がユーザー資産を消す・SPM ビルドロックが競合する)。 */
  readonly dir: string;
  /// FM 並列枠。**0 = 未設定**(dir の "" に相当。CLI 側の契約はファイル冒頭)。
  /// 機械によっては FM を2並列以上で呼ぶと壊れるため機械ごとに絞る(RR-19)
  readonly fmConcurrency?: number;
  /** バッジ色パレットの鍵(machineColors[] の key)。**""  = 未設定**(dir/fmConcurrency と同じ
   * 「常にキーがあり空は未設定」の契約)。パレットの定義自体は持たない(CLI 側)。 */
  readonly color?: string;
  /** 「マシン有効」。false のマシンへは CLI がプロファイル駆動の振り分けで配らない
   * (FTCore.MachineEnablement)。欠落は true(CLI は常にキーを出す)。 */
  readonly enabled?: boolean;
  /** この機械で使う Xcode の pin(`.app` の絶対パス)。**""  = 未設定**(dir/color と同じ契約)。
   * **書き込みは CLI の口(`fleetest remote machines add --developer-dir`)だけ**
   * ——設定タブに入力欄は無い(ユーザー決定)。そのため常に「読んだ値をそのまま返す」だけで、
   * diffRemoteHostsForSync の比較対象には含めない(下のコメント参照)。 */
  readonly developerDir?: string;
}

/** 「+既存から選択」ダイアログ「デバイス候補のマシン」(RR-13 段2)。machine は登録簿のマシン名
 * (= この Mac だけのエイリアス。`remote exec <machine>` の第1引数で、raw な ssh 宛先ではなく
 * 登録名を渡す契約)。**ホスト名/IP ではない**(用語は RR-0)。 */
export type DeviceCommandSource =
  | { readonly kind: "local" }
  | { readonly kind: "remote"; readonly machine: string };

/**
 * device-catalog/installed-devices/create-device を取得元のマシンに応じた CLI 引数へ組み立てる
 * (RR-13「プロファイルのリモート対応」・RR-14「単発コマンドの転送は汎用化する」)。
 * リモートは既存の汎用転送 `remote exec <machine> -- <apiArgs>` を使うだけで、個別 ssh 実装は書かない。
 * ローカルは apiArgs をそのまま返す(RR-13 段2 の「ローカルの挙動を1バイトも変えない」契約 —
 * この分岐が無いと既存の spawn 引数が変わってしまう)。
 */
export function deviceCommandArgs(source: DeviceCommandSource, apiArgs: readonly string[]): string[] {
  if (source.kind === "local") {
    return [...apiArgs];
  }
  return ["remote", "exec", source.machine, "--", ...apiArgs];
}

/**
 * リモートホスト登録簿の生の値(JSON。`fleetest api remote-machines` の stdout の hosts[]。
 * 外部プロセス由来で型不定)を防御的に正規化する。machine も host も空の要素は捨てる
 * (識別もホストも持たない無意味な登録)。machine が空なら host のホスト部を流用する
 * (一意キーとして機能させるため)。host が空の要素も捨てない(壊れた登録として設定タブに
 * そのまま出す—黙って消すと利用者が編集で直す機会を失う)。dir は欠落・型不正なら
 * 空文字(CLI 契約: 未設定でもキーは必ずあり空文字)。
 */
/**
 * machine を省略したときの既定名: ssh 宛先からホスト部を採る(`user@` を落とす)。
 * **同期相手: Sources/FTRemote/RemoteHostRegistry.swift の defaultMachine(forHost:)**
 * (拡張は入力欄のウォーターマークと送信値に、CLI は `--import` の空 machine に使う。
 * remoteHostDefaultMachineSync.test.mjs が規則の食い違いを検出)。
 */
export function defaultMachineForHost(host: string): string {
  const trimmed = host.trim();
  const at = trimmed.lastIndexOf("@");
  return (at >= 0 ? trimmed.slice(at + 1) : trimmed).trim();
}

export function normalizeRemoteHosts(raw: unknown): RemoteHostEntry[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const result: RemoteHostEntry[] = [];
  for (const item of raw) {
    if (typeof item !== "object" || item === null) {
      continue;
    }
    const record = item as Record<string, unknown>;
    const host = typeof record.host === "string" ? record.host.trim() : "";
    const trimmed = typeof record.machine === "string" ? record.machine.trim() : "";
    const machine = trimmed.length > 0 ? trimmed : defaultMachineForHost(host);
    if (machine.length === 0 && host.length === 0) {
      continue;
    }
    const dir = typeof record.dir === "string" ? record.dir.trim() : "";
    // **欄を落とさない** —— ここで欠けた欄は diffRemoteHostsForSync の previous 側から消え、
    // その欄だけの編集が「変更なし」と判定されて CLI へ届かなくなる(打った値が消える)
    const fm = record.fmConcurrency;
    const fmConcurrency = typeof fm === "number" && fm > 0 ? fm : 0;
    const color = typeof record.color === "string" ? record.color : "";
    const enabled = record.enabled !== false;
    const developerDir = typeof record.developerDir === "string" ? record.developerDir : "";
    result.push({ machine, host, dir, fmConcurrency, color, enabled, developerDir });
  }
  return result;
}

/**
 * `fleetest api remote-machines` の stdout(JSON.parse 済み)から hosts[] を取り出し正規化する。
 * 形が違えば undefined(呼び出し側は CLI 呼び出し失敗と同じ扱いにする)。
 */
/**
 * `fleetest api remote-machines` が返す**未設定時の FM 枠**(CLI 側 FMCallSlots.defaultConcurrency)。
 * 拡張はこの数を GUI のウォーターマークに出すだけで、値そのものは持たない ——
 * **定数を二重に持つと片方だけ変わったときに嘘を表示する**。読めなければ undefined。
 */
/** 設定タブの固定行(この機械)。**登録簿には入らない** —— "local" は予約名で、
 *  値は CLI 側 LocalConfig.fmConcurrency に置かれる。host/machine は表示専用。 */
export interface LocalMachineEntry {
  readonly machine: "local";
  readonly host: string;
  readonly fmConcurrency: number;
  /** 「マシン有効」(CLI 側 LocalConfig.localMachineEnabled)。欠落は true */
  readonly enabled: boolean;
}

export function parseLocalMachine(json: unknown): LocalMachineEntry | undefined {
  if (typeof json !== "object" || json === null) {
    return undefined;
  }
  const local = (json as Record<string, unknown>).local;
  if (typeof local !== "object" || local === null) {
    return undefined;
  }
  const row = local as Record<string, unknown>;
  if (typeof row.host !== "string") {
    return undefined;
  }
  return {
    machine: "local",
    host: row.host,
    fmConcurrency: typeof row.fmConcurrency === "number" && row.fmConcurrency > 0 ? row.fmConcurrency : 0,
    enabled: row.enabled !== false,
  };
}

export function parseDefaultFMConcurrency(json: unknown): number | undefined {
  if (typeof json !== "object" || json === null) {
    return undefined;
  }
  const value = (json as Record<string, unknown>).defaultFMConcurrency;
  return typeof value === "number" && value > 0 ? value : undefined;
}

/** バッジ色パレットの1色(`fleetest api remote-machines` の `machineColors[]`)。表示順は配列順。 */
export interface MachineColor {
  readonly key: string;
  readonly color: string;
}

const HEX_COLOR_PATTERN = /^#[0-9a-fA-F]{6}$/;

/**
 * `fleetest api remote-machines` の `machineColors`(パレットの定義そのもの。**拡張は定数を
 * 持たない** —— FM 枠の既定値と同じ規律)。配列でなければ undefined(呼び出し側は出力の形が
 * 想定外として失敗に倒す)。
 * key/color が非空文字列でない要素・color が `#rrggbb` 形式でない要素は捨てる
 * (webview の `style.backgroundColor` へそのまま入れるためここで検証する)。
 */
export function parseMachineColors(json: unknown): MachineColor[] | undefined {
  if (typeof json !== "object" || json === null) {
    return undefined;
  }
  const raw = (json as Record<string, unknown>).machineColors;
  if (!Array.isArray(raw)) {
    return undefined;
  }
  const result: MachineColor[] = [];
  for (const item of raw) {
    if (typeof item !== "object" || item === null) {
      continue;
    }
    const record = item as Record<string, unknown>;
    const key = typeof record.key === "string" ? record.key : "";
    const color = typeof record.color === "string" ? record.color : "";
    if (key.length > 0 && HEX_COLOR_PATTERN.test(color)) {
      result.push({ key, color });
    }
  }
  return result;
}

export function parseRemoteHostsResponse(json: unknown): RemoteHostEntry[] | undefined {
  if (typeof json !== "object" || json === null) {
    return undefined;
  }
  const hosts = (json as Record<string, unknown>).hosts;
  if (!Array.isArray(hosts)) {
    return undefined;
  }
  return normalizeRemoteHosts(hosts);
}

/**
 * 設定タブが送ってくる「今の全ホスト」と、直前に把握していた登録簿を machine で突き合わせ、
 * CLI へ送る差分を計算する(純粋関数。monitorPanel.ts が呼ぶ)。
 * - removedNames: previous にあって next に無いマシン名(`--remove` する)
 * - upserts: next のうち、同名の previous と内容(host/dir)が異なる、または新規の行
 *   (`--import` は upsert なので、変わっていない行を含めて送っても副作用は無いが、
 *   変更の無いホスト操作のたびに CLI を叩かないよう絞る)
 * rename(同じ行のマシン名を変える)は「旧名が消え新名が現れる」ので両方に現れる。
 * 書き込みの組み方は planRemoteHostWrites。
 */
export function diffRemoteHostsForSync(
  previous: readonly RemoteHostEntry[],
  next: readonly RemoteHostEntry[],
): { readonly removedNames: readonly string[]; readonly upserts: readonly RemoteHostEntry[] } {
  const previousByName = new Map(previous.map((h) => [h.machine, h] as const));
  const nextNames = new Set(next.map((h) => h.machine));
  const removedNames = previous.filter((h) => !nextNames.has(h.machine)).map((h) => h.machine);
  const upserts = next.filter((h) => {
    const prev = previousByName.get(h.machine);
    // **編集できる欄はすべて比較する**。1つでも漏らすと、その欄だけを変えた編集が差分ゼロと
    // 判定されて CLI へ届かず、直後に届く remoteConfig が入力を古い値へ戻す
    // (= 打った値が消える)。欄を足したらここも足す。
    // **developerDir は比較しない** —— 設定タブに入力欄が無く、next(webview の送信値)は
    // このキー自体を持たない。持たせて比較すると、pin 済みマシンは他の欄の編集のたびに
    // 「変わった」と誤判定される(next 側は常にキー無し=消えて見える)。キーを送らなければ
    // CLI の import は pin を保つので、比較しないのがそのまま正しい往復になる
    // (`ApiRemoteHostsCommand.mergingDeveloperDir`)
    return !prev || prev.host !== h.host || prev.dir !== h.dir
      || (prev.fmConcurrency ?? 0) !== (h.fmConcurrency ?? 0)
      || (prev.color ?? "") !== (h.color ?? "")
      || (prev.enabled !== false) !== (h.enabled !== false);
  });
  return { removedNames, upserts };
}

/** CLI への書き込み1回。`removing` と `entries` は1回の保存になる(検証に落ちれば何も変わらない)。
 * `entries` が空なら削除だけ。 */
export interface RemoteHostWrite {
  readonly removing?: string;
  readonly entries: readonly RemoteHostEntry[];
}

/**
 * 差分を CLI の書き込みの列にする。順に送り、**1回でも失敗したら残りは送らない**(applyRemoteHostWrites)。
 * 追加が断られても旧登録が残るように組む:
 * - 消す行の host を使う行(改名・host の付け替え)は、その行の削除と同じ1回
 * - それ以外の追加・編集は最初の削除と同じ1回(名前と host を同時に変えた行は、旧行との対応が分からない)
 * - 残りの削除は後
 * developerDir(webview は持たない)を旧登録から引き継ぐのは、同じ host の削除と追加が1対1のときだけ。
 */
export function planRemoteHostWrites(
  previous: readonly RemoteHostEntry[],
  diff: { readonly removedNames: readonly string[]; readonly upserts: readonly RemoteHostEntry[] },
): RemoteHostWrite[] {
  const previousNames = new Set(previous.map((h) => h.machine));
  const removed = previous.filter((h) => diff.removedNames.includes(h.machine));
  // "local"(この機械の固定行)は登録簿の行ではないので、host が同じでも削除と対にしない
  const isAddition = (h: RemoteHostEntry) => h.machine !== "local" && !previousNames.has(h.machine);
  const sameHost = (a: RemoteHostEntry, b: RemoteHostEntry) => a.host.trim() === b.host.trim();
  const dependents = new Map<string, RemoteHostEntry[]>();
  const independent: RemoteHostEntry[] = [];
  for (const entry of diff.upserts) {
    const owners = entry.machine === "local" ? [] : removed.filter((r) => sameHost(r, entry));
    const owner = owners[0];
    if (!owner) {
      independent.push(entry);
      continue;
    }
    const oneToOne = owners.length === 1 && isAddition(entry)
      && diff.upserts.filter((u) => isAddition(u) && sameHost(u, owner)).length === 1;
    const list = dependents.get(owner.machine) ?? [];
    list.push(oneToOne && owner.developerDir ? { ...entry, developerDir: owner.developerDir } : entry);
    dependents.set(owner.machine, list);
  }
  // CLI は先頭から1件ずつ検査する。既存の行の編集を先にして、空いた host を追加が使えるようにする
  const editsFirst = (entries: readonly RemoteHostEntry[]) =>
    [...entries].sort((a, b) => Number(isAddition(a)) - Number(isAddition(b)));
  const ordered = [...removed.filter((r) => dependents.has(r.machine)), ...removed.filter((r) => !dependents.has(r.machine))];
  if (ordered.length === 0) {
    return independent.length > 0 ? [{ entries: editsFirst(independent) }] : [];
  }
  return ordered.map((r, index) => ({
    removing: r.machine,
    entries: editsFirst([...(dependents.get(r.machine) ?? []), ...(index === 0 ? independent : [])]),
  }));
}

/** planRemoteHostWrites の列を順に送る。失敗(hosts が返らない)したら残りは送らない。
 * 返す hosts は最後に成功した書き込みの登録簿。 */
export async function applyRemoteHostWrites<R extends { readonly hosts?: RemoteHostEntry[]; readonly error?: string }>(
  current: RemoteHostEntry[],
  writes: readonly RemoteHostWrite[],
  send: (write: RemoteHostWrite) => Promise<R>,
  note: (result: R) => void,
): Promise<{ readonly hosts: RemoteHostEntry[]; readonly error?: string }> {
  let hosts = current;
  for (const write of writes) {
    const result = await send(write);
    note(result);
    if (result.hosts === undefined) {
      return { hosts, error: result.error };
    }
    hosts = result.hosts;
  }
  return { hosts };
}

/**
 * 設定タブの行の順(next)と CLI が返した登録簿の順(current)が違えば、送る並び(マシン名の列)を返す。
 * 同じなら undefined。`diffRemoteHostsForSync` は machine で突き合わせるので**並びの違いを差分にしない** ——
 * 並べ替えだけの編集はここでしか CLI へ届かない。"local"(固定行)と、登録簿に無い名前(書き込みに失敗した行)は数えない。
 */
export function remoteHostsOrderToSync(
  current: readonly RemoteHostEntry[],
  next: readonly RemoteHostEntry[],
): readonly string[] | undefined {
  const registered = new Set(current.map((h) => h.machine));
  const desired = next.map((h) => h.machine).filter((m) => registered.has(m));
  const actual = current.map((h) => h.machine).filter((m) => desired.includes(m));
  return desired.join(",") === actual.join(",") ? undefined : desired;
}

/** `fleetest api remote-machines` の応答のうち **hosts[] 以外の欄**の控え。
 *  拡張はこれを保持し、webview へ送り返す `remoteConfig` に載せる。 */
export interface RemoteHostsSideFields {
  readonly defaultFMConcurrency?: number;
  readonly local?: LocalMachineEntry;
  /** バッジ色パレット(表示順 = 配列順)。CLI の呼び出しが失敗した回は undefined(前の値を保つ)。 */
  readonly machineColors?: readonly MachineColor[];
}

/**
 * 控えを CLI 応答で更新する。**応答に無い欄は据え置く**(消さない)。
 *
 * **読み取り(`api remote-machines`)だけでなく書き込み(`--import` / `--remove`)の応答からも通す。**
 * 読み取り時にしか控えないと、書き込み直後に webview へ送り返す `local` が古いままになり、
 * 固定行(この機械)に打った FM 枠が**打った瞬間に元の値へ戻る** = 変更できない、という
 * 症状になる(実際に踏んだ)。`diffRemoteHostsForSync` が hosts[] の欄を
 * 落として同じ症状を出したのと**同じ型** —— どちらも「往復の片道で欄が落ちる」。
 */
export function mergeRemoteHostsSideFields(
  previous: RemoteHostsSideFields,
  result: RemoteHostsSideFields,
): RemoteHostsSideFields {
  return {
    defaultFMConcurrency: result.defaultFMConcurrency ?? previous.defaultFMConcurrency,
    local: result.local ?? previous.local,
    machineColors: result.machineColors ?? previous.machineColors,
  };
}
