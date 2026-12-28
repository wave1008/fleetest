// 拡張が SIGTERM を送った相手の控え。fleetest は2回目の SIGTERM で後始末を打ち切る(RunInterruptState の
// forceExit)ので、「すべて終了」はここに在る run へ送らない。run を止める口(cli.ts / debugAdapter.ts)は terminateChildOnce を通す。
// pid の使い回しで別のプロセスを除外しないこと: 起こした子は exit で控えを消し、それ以外は起動時刻の一致を見る。
import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { childEnv } from "./childEnv";

const liveChildren = new Set<number>();
const startTimeByPid = new Map<number, string>();

export function noteSignalledChild(child: {
  readonly pid?: number;
  once(event: "exit", listener: () => void): unknown;
}): void {
  const pid = child.pid;
  if (pid === undefined) {
    return;
  }
  liveChildren.add(pid);
  child.once("exit", () => liveChildren.delete(pid));
}

export function noteSignalledPid(pid: number, startedAt: string): void {
  startTimeByPid.set(pid, startedAt);
}

export function parseStartTimes(psOutput: string): Map<number, string> {
  const out = new Map<number, string>();
  for (const line of psOutput.split("\n")) {
    const m = line.match(/^\s*(\d+)\s+(\S.*?)\s*$/);
    if (m) {
      out.set(Number(m[1]), m[2] ?? "");
    }
  }
  return out;
}

/** 読めなかった pid は欠ける。ps は対象が1つも無いと非 0 で終わるので、終了コードは見ず出た行だけ使う。 */
export function readStartTimes(pids: readonly number[]): Promise<Map<number, string>> {
  if (pids.length === 0) {
    return Promise.resolve(new Map());
  }
  return new Promise((resolve) => {
    execFile("ps", ["-o", "pid=,lstart=", "-p", pids.join(",")],
      { env: childEnv({ LC_ALL: "C" }), timeout: 5000 },
      (_err, out) => resolve(parseStartTimes(String(out ?? ""))));
  });
}

/** 端末の Ctrl+C や別のウィンドウが止め始めた run(印は Sources/fleetest/RunStoppingMark.swift)。
 * 印の時刻がプロセスの起動より前なら、前に同じ pid を使った run の残り。ps の時刻は秒までなので秒に揃える。 */
export function findMarkedStoppingPids(
  startTimes: ReadonlyMap<number, string>,
  directory: string = path.join(os.homedir(), ".fleetest", "run-stopping"),
): Set<number> {
  const out = new Set<number>();
  for (const [pid, startedAt] of startTimes) {
    const started = Date.parse(startedAt);
    let marked: number;
    try {
      marked = fs.statSync(path.join(directory, String(pid))).mtimeMs;
    } catch {
      continue;
    }
    if (Number.isFinite(started) && marked >= started) {
      out.add(pid);
    }
  }
  return out;
}

/** pids のうち、SIGTERM を送ってまだ同じプロセスのもの。 */
export async function findSignalledPids(
  pids: readonly number[],
  read: (pids: readonly number[]) => Promise<ReadonlyMap<number, string>> = readStartTimes,
): Promise<Set<number>> {
  const out = new Set(pids.filter((pid) => liveChildren.has(pid)));
  const recorded = pids.filter((pid) => !out.has(pid) && startTimeByPid.has(pid));
  const current = await read(recorded);
  for (const pid of recorded) {
    if (current.get(pid) === startTimeByPid.get(pid)) {
      out.add(pid);
    }
  }
  return out;
}

/** 子へ SIGTERM を1度だけ送る(「すべて終了」が先に送っていれば送らない)。残った子を止める口は呼び手の強制終了。 */
export function terminateChildOnce(
  child: {
    readonly pid?: number;
    readonly exitCode: number | null;
    readonly signalCode: NodeJS.Signals | null;
    kill(signal: "SIGTERM"): boolean;
    once(event: "exit", listener: () => void): unknown;
  },
  read?: (pids: readonly number[]) => Promise<ReadonlyMap<number, string>>,
): void {
  const pid = child.pid;
  if (pid !== undefined && liveChildren.has(pid)) {
    return;
  }
  const send = (): void => {
    if (child.exitCode !== null || child.signalCode !== null) {
      return;
    }
    child.kill("SIGTERM");
    noteSignalledChild(child);
  };
  if (pid === undefined || !startTimeByPid.has(pid)) {
    send();
    return;
  }
  void findSignalledPids([pid], read).then((signalled) => {
    if (!signalled.has(pid)) {
      send();
    }
  });
}
