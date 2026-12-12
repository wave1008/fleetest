// ライブ操作の「操作記録」をデバイスごとの NDJSON ファイルへ書く(vscode 非依存 = テスト可能)。
// **読み手は Swift の MCP(ft_draft_scenario source: "live")。形はここと Sources/fleetest/LiveOperation*.swift で同期**:
//   <workspaceRoot>/.fleetest/live-oplog/<platform>-<id>.ndjson(id = udid / serial、他の機械のデバイスは `<udid|serial>@<機械>`。[A-Za-z0-9._-] 以外を `_` に)
//   1行 = 操作記録の1行(古い順): {device,platform,at,label,ok,error,app,step}。step は serve が組んだ FlowStep をそのまま(解釈しない)
// 失敗しても呼び手(ライブ操作)を止めない: 例外は onError へ流すだけ。
// **ファイルは画面の操作記録と同じ中身に保つ**(持ち主・クリア・webview の読み込みで消す = 下の各メソッド)。
// 既知の制約: 同じ作業フォルダを2つの VS Code ウィンドウで開くと、互いの読み込みが相手のファイルを消す(ウィンドウ間の調停は持たない)。

import * as fs from "node:fs";
import * as path from "node:path";

/** 1デバイスの上限行数。webview の OPLOG_MAX_ROWS(gridLivePanel.js・liveListViews.js)と揃える */
export const LIVE_OPLOG_MAX_LINES = 200;

export interface LiveOplogDevice {
  readonly platform: "ios" | "android";
  readonly udid: string | null;
  readonly serial: string | null;
  /** 他の機械のデバイスなら機械名(LiveDeviceOption.machine)。手元は省略 */
  readonly machine?: string;
}

export interface LiveOplogRow {
  readonly label: string;
  readonly ok: boolean;
  readonly error: string | null;
  readonly app: string | null;
  readonly step: Record<string, unknown> | null;
}

/** 書けるデバイスの鍵(`ios:<udid>` / `android:<serial>`、他の機械のデバイスは末尾に `@<機械>`)。id が無ければ undefined(書かない)。
 * **機械を含める**: Emulator の serial は機械ごとに emulator-5554 から振られ、同じ実機を手元とリモートのタイルで開ける */
export function liveOplogDeviceKey(device: LiveOplogDevice): string | undefined {
  const id = device.platform === "ios" ? device.udid : device.serial;
  return id ? `${device.platform}:${id}${device.machine ? `@${device.machine}` : ""}` : undefined;
}

export function liveOplogFilePath(workspaceRoot: string, device: LiveOplogDevice): string | undefined {
  const key = liveOplogDeviceKey(device);
  if (!key) {
    return undefined;
  }
  const id = key.slice(device.platform.length + 1).replace(/[^A-Za-z0-9._-]/g, "_");
  return path.join(workspaceRoot, ".fleetest", "live-oplog", `${device.platform}-${id}.ndjson`);
}

export class LiveOperationLogFile {
  /** ファイルごとの直列化(完了順に追記する。並行の読み書きで行が混ざらない) */
  private readonly chains = new Map<string, Promise<void>>();
  /** 画面のデバイス id → そのデバイスの行を書いたファイルと鍵。**クリア・依頼文はここから引く** —— 一覧の今の
   * udid / serial から組み直すと、Emulator を止めて serial が消えた後のクリアでファイルが残る */
  private readonly written = new Map<string, { readonly file: string; readonly key: string }>();
  /** ファイル → 今そこへ書いている画面のデバイス id。**持ち主が変わった最初の1行は前の中身を捨てる**
   * (Android の serial は AVD を替えると使い回される・同じ実機を手元とリモートの2つのタイルで開ける =
   * 画面では別々の記録が1つのファイルに混ざる)。新しい実体は誰も持ち主でないので最初の1行で捨てる */
  private readonly ownerOf = new Map<string, string>();

  constructor(
    private readonly workspaceRoot: string,
    private readonly onError: (message: string) => void,
    private readonly now: () => Date = () => new Date(),
  ) {}

  /** id = 画面(webview)のデバイス id(operationLog の deviceId) */
  append(id: string, device: LiveOplogDevice, row: LiveOplogRow): Promise<void> {
    const file = liveOplogFilePath(this.workspaceRoot, device);
    const key = liveOplogDeviceKey(device);
    if (!file || !key) {
      return Promise.resolve();
    }
    const fresh = this.ownerOf.get(file) !== id;
    const previous = this.written.get(id);
    if (fresh) {
      // 前の持ち主の記録はもうこのファイルに無い
      const formerOwner = this.ownerOf.get(file);
      if (formerOwner !== undefined) {
        this.written.delete(formerOwner);
      }
    }
    if (previous && previous.file !== file) {
      // 同じデバイスの鍵が変わった(serial の付け替え)。古いファイルはこのデバイスのものなので消す
      this.ownerOf.delete(previous.file);
      void this.enqueue(previous.file, () => fs.promises.rm(previous.file, { force: true }));
    }
    this.ownerOf.set(file, id);
    this.written.set(id, { file, key });
    const line = JSON.stringify({
      device: key, platform: device.platform, at: this.now().toISOString(),
      label: row.label, ok: row.ok, error: row.error, app: row.app, step: row.step,
    });
    return this.enqueue(file, async () => {
      let lines: string[] = [];
      if (!fresh) {
        try {
          lines = (await fs.promises.readFile(file, "utf8")).split("\n").filter((l) => l !== "");
        } catch {
          // 無ければ新規
        }
      }
      lines.push(line);
      if (lines.length > LIVE_OPLOG_MAX_LINES) {
        lines.splice(0, lines.length - LIVE_OPLOG_MAX_LINES);
      }
      await fs.promises.mkdir(path.dirname(file), { recursive: true });
      await fs.promises.writeFile(file, `${lines.join("\n")}\n`, "utf8");
    });
  }

  /** 画面の「クリア」。そのデバイスの行を書いたファイルを消す(書いていなければ何もしない) */
  clear(id: string): Promise<void> {
    const entry = this.written.get(id);
    if (!entry) {
      return Promise.resolve();
    }
    this.written.delete(id);
    if (this.ownerOf.get(entry.file) === id) {
      this.ownerOf.delete(entry.file);
    }
    return this.enqueue(entry.file, () => fs.promises.rm(entry.file, { force: true }));
  }

  /** そのデバイスの行を書いたファイルの鍵(`liveOplogDeviceKey` の形)。書いていなければ undefined */
  keyFor(id: string): string | undefined {
    return this.written.get(id)?.key;
  }

  /** webview が読み込まれた(開き直し・言語の切り替え = 画面の操作記録が空から始まる)。置き場の記録を全部消す。
   * **一覧は同期で読む** —— 非同期にすると、読み終える前に足された行が消す側の後ろではなく前に並び、新しい行を消す */
  resetAll(): Promise<void> {
    // まだディスクに無い(最初の書き込みが列で待っている)ファイルも消す = 書いた・書きかけのファイルは chains に載っている
    const files = new Set(this.chains.keys());
    this.written.clear();
    this.ownerOf.clear();
    const directory = path.join(this.workspaceRoot, ".fleetest", "live-oplog");
    try {
      for (const name of fs.readdirSync(directory)) {
        if (name.endsWith(".ndjson")) {
          files.add(path.join(directory, name));
        }
      }
    } catch {
      // 置き場が無い
    }
    return Promise.all([...files].map((file) => this.enqueue(file, () => fs.promises.rm(file, { force: true }))))
      .then(() => undefined);
  }

  private enqueue(file: string, job: () => Promise<void>): Promise<void> {
    const previous = this.chains.get(file) ?? Promise.resolve();
    const next = previous.then(job).catch((error: unknown) => {
      this.onError(`[live] operation log file: ${error instanceof Error ? error.message : String(error)}`);
    });
    this.chains.set(file, next);
    return next;
  }
}
