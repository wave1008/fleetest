// last-results(シナリオ毎の最終結果)の読み取り。vscode 非依存(テストは vscode-stub が
// 空 Proxy のため、runHandler.ts から import すると module top-level の TestTag 等で落ちる)。
// 書き手は Swift 側 LastResultsStore.swift(1シナリオ=1ファイル、内容 "passed"|"failed")。
//
// **レイアウトは (project, profile) 単位**: `.fleetest/last-results/<project>/`
// の直下はプロファイルごとのサブディレクトリ(profile-less は `_no-profile`。
// `LastResultsStore.noProfileKey` と一致させること)で、その中に `<シナリオID>` ファイルが並ぶ。
// Test Explorer のアイコンはプロファイルを跨いだ1つの合否表示なので、**複数プロファイルの記録は
// 「どれか1つでも failed なら failed」に畳んで1つの状態へ集約する**(別プロファイルの緑が
// 赤を隠す形を UI 側で作らないため)。

import fs from "node:fs";
import path from "node:path";

/** .fleetest/last-results/<project>/ の絶対パス(LastResultsStore.swift stateDir と同一規則。
 * workspaceRoot = Package.swift のあるフォルダ = CLI 実行時の cwd なので packageRoot() と一致する)。
 * 直下はプロファイルごとのサブディレクトリ(readAllResults 参照)。 */
export function lastResultsDir(workspaceRoot: string, project: string): string {
  return path.join(workspaceRoot, ".fleetest", "last-results", project);
}

export type ResultState = "passed" | "failed";

type ProfileEntries = ReadonlyArray<readonly [id: string, state: ResultState]>;

/** プロファイルのディレクトリ(絶対パス)→ 前回読んだ中身。CodeLens が入力の切れ目ごとに読むので、変わっていなければ読み直さない。
 * 鍵が更新時刻で足りるのは、書き手が ID の記録を必ず rename で置き換えるから(LastResultsStore.swift。
 * その場の上書きではディレクトリの更新時刻が動かない)。サイズは鍵にならない(passed と failed は同じ6バイト)。 */
const profileCache = new Map<string, { mtimeNs: bigint; ino: bigint; entries: ProfileEntries }>();

/** 1プロファイル分の記録。ディレクトリを読めなければ undefined。 */
function readProfileEntries(profileDir: string): ProfileEntries | undefined {
  try {
    // 列挙より先に取る。後に取ると、読んでいる間の書き込みを「読んだ」ことにして取りこぼす
    const { mtimeNs, ino } = fs.statSync(profileDir, { bigint: true });
    const cached = profileCache.get(profileDir);
    if (cached !== undefined && cached.mtimeNs === mtimeNs && cached.ino === ino) {
      return cached.entries;
    }
    const entries: Array<readonly [string, ResultState]> = [];
    let complete = true;
    for (const entry of fs.readdirSync(profileDir, { withFileTypes: true })) {
      // `variants/`(単位の記録。ID の記録はそこから集約済み)と、"." 始まり(`.lock` / `.<ID>.run`)は
      // ID の記録ではない(LastResultsStore.recordFiles と同じ規則)
      if (entry.isDirectory() || entry.name.startsWith(".")) {
        continue;
      }
      try {
        const content = fs.readFileSync(path.join(profileDir, entry.name), "utf8").trim();
        if (content === "passed" || content === "failed") {
          entries.push([entry.name.normalize("NFC"), content]);
        }
      } catch {
        complete = false; // 競合中のファイルは飛ばし、欠けたままの中身を控えない
      }
    }
    if (complete) {
      profileCache.set(profileDir, { mtimeNs, ino, entries });
    } else {
      profileCache.delete(profileDir);
    }
    return entries;
  } catch {
    profileCache.delete(profileDir);
    return undefined;
  }
}

/** last-results ディレクトリ(`<project>/`)直下の**プロファイルごとのサブディレクトリ**
 * を横断してシナリオID(NFC 正規化済み、理由は readFailedScenarioIds 参照)→ 状態の Map を作る。
 * 複数プロファイルに同じシナリオIDの記録があれば、**どれか1つでも "failed" なら "failed"**
 * (別プロファイルの緑で赤を隠さない)。ディレクトリ無し/読み取り不可は空 Map。
 * Map は毎回新しく作る(lastResultsSync.ts は受け取った Map をその場で書き換える)。 */
export function readAllResults(dir: string): Map<string, ResultState> {
  const result = new Map<string, ResultState>();
  let profileDirs: string[];
  try {
    profileDirs = fs.readdirSync(dir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name);
  } catch {
    return result;
  }
  for (const profileDir of profileDirs) {
    for (const [key, state] of readProfileEntries(path.join(dir, profileDir)) ?? []) {
      if (state === "failed" || result.get(key) !== "failed") {
        result.set(key, state);
      }
    }
  }
  return result;
}

/** last-results ディレクトリを読み、内容が "failed" のファイル名(=シナリオID)集合を返す。
 * ディレクトリ無し/読み取り不可は空集合(LastResultsStore.failedIDs と同じ方針)。
 * 集合は NFC 正規化済み — macOS の readdir は日本語名を NFD で返すことがあり、
 * TestItem id(NFC)との JS 完全一致比較が全滅する(Swift の == は正準等価なので CLI は無関係)。
 * 照合側も lookupKey() を通すこと。 */
export function readFailedScenarioIds(dir: string): Set<string> {
  const result = new Set<string>();
  for (const [id, state] of readAllResults(dir)) {
    if (state === "failed") {
      result.add(id);
    }
  }
  return result;
}

/** readFailedScenarioIds の集合を引くためのキー正規化(NFC)。 */
export function lookupKey(scenarioId: string): string {
  return scenarioId.normalize("NFC");
}
