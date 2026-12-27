import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { EventEmitter } from "node:events";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  findMarkedStoppingPids,
  findSignalledPids,
  noteSignalledChild,
  noteSignalledPid,
  parseStartTimes,
  readStartTimes,
  terminateChildOnce,
} from "../src/signalledRuns";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const noRead = async () => new Map();

test("findSignalledPids: 起こした子は exit まで含め、exit の後は含めない", async () => {
  const child = Object.assign(new EventEmitter(), { pid: 910001 });
  noteSignalledChild(child);
  assert.deepEqual([...await findSignalledPids([910001, 910002], noRead)], [910001]);
  child.emit("exit");
  assert.deepEqual([...await findSignalledPids([910001], noRead)], []);
});

test("findSignalledPids: pid で控えた相手は起動時刻が同じときだけ(使い回し・読めないは含めない)", async () => {
  noteSignalledPid(910003, "Sat Dec 26 10:00:00 2026");
  noteSignalledPid(910004, "Sat Dec 26 10:00:00 2026");
  noteSignalledPid(910005, "Sat Dec 26 10:00:00 2026");
  const read = async () => new Map([[910003, "Sat Dec 26 10:00:00 2026"], [910004, "Sat Dec 26 11:00:00 2026"]]);
  assert.deepEqual([...await findSignalledPids([910003, 910004, 910005, 910006], read)], [910003]);
});

function fakeChild(pid) {
  const kills = [];
  return Object.assign(new EventEmitter(), {
    pid, exitCode: null, signalCode: null, kills,
    kill(signal) { kills.push(signal); return true; },
  });
}

test("terminateChildOnce: 2度目は送らない。exit の後に同じ pid を使う別の子へは送る", () => {
  const child = fakeChild(910010);
  terminateChildOnce(child);
  terminateChildOnce(child);
  assert.deepEqual(child.kills, ["SIGTERM"]);
  child.emit("exit");
  const next = fakeChild(910010);
  terminateChildOnce(next);
  assert.deepEqual(next.kills, ["SIGTERM"]);
});

test("terminateChildOnce: 「すべて終了」が先に送った run へは送らず、pid の使い回しへは送る", async () => {
  noteSignalledPid(910011, "Sat Dec 26 10:00:00 2026");
  const same = fakeChild(910011);
  terminateChildOnce(same, async () => new Map([[910011, "Sat Dec 26 10:00:00 2026"]]));
  await new Promise(setImmediate);
  assert.deepEqual(same.kills, []);
  const reused = fakeChild(910011);
  terminateChildOnce(reused, async () => new Map([[910011, "Sat Dec 26 12:00:00 2026"]]));
  await new Promise(setImmediate);
  assert.deepEqual(reused.kills, ["SIGTERM"]);
});

test("parseStartTimes / readStartTimes: ps の pid と lstart を読む", async () => {
  assert.deepEqual([...parseStartTimes("  12 Sat Dec 26 10:00:00 2026   \n\n")], [[12, "Sat Dec 26 10:00:00 2026"]]);
  const child = spawn(process.execPath, ["-e", "setInterval(() => {}, 1000)"]);
  try {
    const first = await readStartTimes([child.pid, process.pid]);
    assert.ok(first.get(child.pid));
    assert.equal((await readStartTimes([child.pid])).get(child.pid), first.get(child.pid));
  } finally {
    child.kill("SIGKILL");
  }
});

test("配線: 拡張が run へ SIGTERM を送る口は控え、「すべて終了」は控えを除く", () => {
  const read = (file) => fs.readFileSync(path.join(root, "src", file), "utf8");
  for (const file of ["cli.ts", "debugAdapter.ts"]) {
    assert.match(read(file), /terminateChildOnce\(/);
    assert.doesNotMatch(read(file), /\.kill\("SIGTERM"\)/, `${file}: 控えを見ずに送っている`);
  }
  const panel = read("monitorPanel.ts");
  assert.match(panel, /findSignalledPids\([\s\S]*?stoppingRunPids\.add\([\s\S]*?planResidentKill\(/);
  assert.match(panel, /findMarkedStoppingPids\(await readStartTimes\(runPids\)\)[\s\S]*?planResidentKill\(/);
  assert.match(panel, /process\.kill\(target\.pid, target\.signal\);[\s\S]{0,300}noteSignalledPid\(target\.pid/);
});

test("findMarkedStoppingPids: 印がプロセスの起動より後のときだけ(前の run の残り・印なしは含めない)", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "run-stopping-"));
  try {
    const at = new Date("2026-12-26T10:00:05");
    for (const pid of ["12", "13"]) {
      fs.writeFileSync(path.join(dir, pid), "");
      fs.utimesSync(path.join(dir, pid), at, at);
    }
    const starts = new Map([[12, "Sat Dec 26 10:00:00 2026"], [13, "Sat Dec 26 10:01:00 2026"], [14, "Sat Dec 26 10:00:00 2026"]]);
    assert.deepEqual([...findMarkedStoppingPids(starts, dir)], [12]);
  } finally {
    fs.rmSync(dir, { recursive: true });
  }
});
