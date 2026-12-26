// orphanSweep.test.mjs
// orphanSweep.ts(parseOrphanPids)のユニットテスト。node:test で実行する。
// esbuild が "../src/orphanSweep"(拡張子なし)を orphanSweep.ts に解決してバンドルする。

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  parseOrphanPids,
  parseOrphanCandidates,
  orphanSignal,
  isSpawnedByFleetest,
  sweepOrphans,
  findStoppingOrphanRuns,
} from "../src/orphanSweep";
import { parseResidentProcesses } from "../src/residentProcesses";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));

test("parseOrphanPids: PPID=1 の live serve / host-metrics / monitor を抽出する", () => {
  const psOutput = [
    "  111     1 .build/debug/fleetest api live serve --platform ios --port 8127",
    "  222     1 .build/debug/fleetest api host-metrics --interval 1",
    "  333     1 .build/debug/fleetest api monitor --project SampleApp --interval 1 --max-width 800",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), [111, 222, 333]);
});

test("parseOrphanPids: PPID が 1 でない同コマンドは除外する", () => {
  const psOutput = [
    "  111  4321 .build/debug/fleetest api live serve --platform ios --port 8127",
    "  222  4321 .build/debug/fleetest api host-metrics --interval 1",
    "  333  4321 .build/debug/fleetest api monitor --project SampleApp --interval 1",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), []);
});

test("parseOrphanPids: PPID=1 の api run はデバイス占有解除のため対象に含める", () => {
  const psOutput = "  111     1 .build/debug/fleetest api run --project SampleApp --scenario Foo";
  assert.deepEqual(parseOrphanPids(psOutput), [111]);
});

test("parseOrphanPids: PPID=1 の api recorder-watch は候補にしない(親の run より長生きするのが目的の見張り)", () => {
  const out = "  4242     1 /Users/w/proj/.build/debug/fleetest api recorder-watch --pid 100 --started-us 1 --file /r/src.mov\n";
  assert.deepEqual(parseOrphanPids(out), []);
});

test("parseOrphanPids: PPID=1 でも api run 以外の非常駐コマンド(api list-devices 等)は除外する", () => {
  const psOutput = "  222     1 .build/debug/fleetest api list-devices --project SampleApp";
  assert.deepEqual(parseOrphanPids(psOutput), []);
});

test("parseOrphanPids: PPID=1 でも無関係コマンドは除外する(grep 引数中の fleetest/monitor に誤爆しない)", () => {
  const psOutput = [
    "  111     1 grep fleetest api monitor",
    "  222     1 /usr/bin/vim notes.txt",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), []);
});

test("parseOrphanPids: 相対パス(.build/debug/fleetest)を抽出する", () => {
  const psOutput = "  111     1 .build/debug/fleetest api monitor --project SampleApp --interval 1";
  assert.deepEqual(parseOrphanPids(psOutput), [111]);
});

test("parseOrphanPids: 絶対パス(/Users/x/fleetest/.build/debug/fleetest)を抽出する", () => {
  const psOutput =
    "  111     1 /Users/x/fleetest/.build/debug/fleetest api live serve --platform android --serial emulator-5554";
  assert.deepEqual(parseOrphanPids(psOutput), [111]);
});

test("parseOrphanPids: 空出力は空配列", () => {
  assert.deepEqual(parseOrphanPids(""), []);
});

test("parseOrphanPids: PPID=1 の `remote exec <machine> -- api device-stream` を抽出する", () => {
  const psOutput =
    "  555     1 .build/debug/fleetest remote exec M1Max -- api device-stream --device-machine local --platform ios --name iPhone-01";
  assert.deepEqual(parseOrphanPids(psOutput), [555]);
});

test("parseOrphanPids: PPID=1 の fleetest-androidstream(絶対パス前置)を抽出する", () => {
  const psOutput =
    "  666     1 /Users/x/fleetest/.build/debug/fleetest-androidstream --serial emulator-5554 --fps 8 --max-width 800";
  assert.deepEqual(parseOrphanPids(psOutput), [666]);
});

test("parseOrphanPids: PPID=1 の fleetest-devicepoll / fleetest-simstream(パス前置無し)を抽出する", () => {
  const psOutput = [
    "  777     1 fleetest-devicepoll --platform ios --host 127.0.0.1 --port 8127 --fps 8 --max-width 800",
    "  888     1 fleetest-simstream --udid ABCDEF01-1234-1234-1234-1234567890AB --fps 8 --max-width 800",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), [777, 888]);
});

test("parseOrphanPids: PPID が 1 でない配信プロセスは除外する", () => {
  const psOutput = [
    "  555  4321 .build/debug/fleetest remote exec M1Max -- api device-stream --device-machine local --platform ios --name iPhone-01",
    "  666  4321 /Users/x/fleetest/.build/debug/fleetest-androidstream --serial emulator-5554",
    "  777  4321 fleetest-devicepoll --platform ios --port 8127",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), []);
});

test("parseOrphanPids: PPID=1 でも `api list-devices --name monitor` は除外する(引数中の語に誤爆しない)", () => {
  const psOutput = "  999     1 .build/debug/fleetest api list-devices --name monitor";
  assert.deepEqual(parseOrphanPids(psOutput), []);
});

test("parseOrphanPids: 不正行(数値でない PID/PPID・ヘッダ行)はスキップする", () => {
  const psOutput = [
    "PID PPID COMMAND",
    "  abc     1 .build/debug/fleetest api monitor --project SampleApp",
    "",
    "   ",
    "  444     1 .build/debug/fleetest api live serve --platform ios",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), [444]);
});

test("isSpawnedByFleetest: FT_PARENT_PID=<pid> の印がある環境だけ true(似た名前・部分一致は false)", () => {
  assert.equal(isSpawnedByFleetest("fleetest api monitor --project X PATH=/usr/bin FT_PARENT_PID=4242 HOME=/Users/x"), true);
  assert.equal(isSpawnedByFleetest("fleetest api monitor --project X PATH=/usr/bin HOME=/Users/x"), false);
  assert.equal(isSpawnedByFleetest("fleetest api monitor FT_PARENT_PID_X=1 XFT_PARENT_PID=2"), false);
  assert.equal(isSpawnedByFleetest(""), false);
});

test("sweepOrphans: 印のある孤児だけ SIGKILL し、印の無い同名プロセス(手で起こした検証用 monitor 等)は見送って報告する", async () => {
  const psOutput = [
    "111 1 /x/.build/debug/fleetest api monitor --project A",
    "222 1 /x/.build/debug/fleetest api monitor --project B",
    "333 1 /x/.build/debug/fleetest-androidstream --serial emulator-5554",
  ].join("\n");
  const envs = {
    111: "fleetest api monitor --project A FT_PARENT_PID=9999 HOME=/Users/x",
    222: "fleetest api monitor --project B HOME=/Users/x",
    333: "",
  };
  const killed = [];
  const logs = [];
  await sweepOrphans((m) => logs.push(m), {
    listProcesses: async () => psOutput,
    readEnvironment: async (pid) => envs[pid] ?? "",
    kill: (pid) => { killed.push(pid); },
  });
  assert.deepEqual(killed, [111]);
  assert.equal(logs.some((m) => m.includes("111")), true, logs.join("\n"));
  assert.equal(logs.some((m) => m.includes("2")), true, "見送った 2 件を報告する: " + logs.join("\n"));
});

// `api run` は親の死を見て後始末中のことがあり、SIGTERM でも2回目の中断になる(DR-385)。
test("orphanSignal: api run には送らない・他の常駐種別は SIGKILL", () => {
  assert.equal(orphanSignal(".build/debug/fleetest api run --project A --scenario Foo"), null);
  assert.equal(orphanSignal("/x/My Folder/.build/debug/fleetest api run --profile Nightly"), null);
  assert.equal(orphanSignal(".build/debug/fleetest api monitor --project A"), "SIGKILL");
  assert.equal(orphanSignal(".build/debug/fleetest api host-metrics"), "SIGKILL");
  assert.equal(orphanSignal(".build/debug/fleetest api live serve --platform ios"), "SIGKILL");
  assert.equal(orphanSignal(".build/debug/fleetest api device-stream --platform ios"), "SIGKILL");
  assert.equal(orphanSignal("/x/.build/debug/fleetest-androidstream --serial emulator-5554"), "SIGKILL");
});

test("parseOrphanPids: 実行ファイルでない位置の fleetest は候補にしない", () => {
  const psOutput = [
    "111 1 /usr/bin/git -C /Users/x/fleetest log --grep api run",
    "222 1 /usr/bin/tail -f /Users/x/logs/fleetest-devicepoll",
    "333 1 /Users/x/My Folder/fleetest/.build/debug/fleetest api monitor --project A",
  ].join("\n");
  assert.deepEqual(parseOrphanPids(psOutput), [333]);
});

test("parseOrphanCandidates: pid と command を両方返す(parseOrphanPids は pid だけの派生)", () => {
  const psOutput = "111 1 .build/debug/fleetest api run --project A --scenario Foo";
  assert.deepEqual(parseOrphanCandidates(psOutput), [
    { pid: 111, command: ".build/debug/fleetest api run --project A --scenario Foo" },
  ]);
  assert.deepEqual(parseOrphanPids(psOutput), [111]);
});

test("sweepOrphans: 孤児の api run には合図を送らず、残っていることを知らせる", async () => {
  const psOutput = [
    "111 1 /x/.build/debug/fleetest api run --project A --scenario Foo",
    "222 1 /x/.build/debug/fleetest api monitor --project B",
  ].join("\n");
  const envs = {
    111: "fleetest api run --project A FT_PARENT_PID=9999 HOME=/Users/x",
    222: "fleetest api monitor --project B FT_PARENT_PID=9999 HOME=/Users/x",
  };
  const killedWith = [];
  const logs = [];
  await sweepOrphans((m) => logs.push(m), {
    listProcesses: async () => psOutput,
    readEnvironment: async (pid) => envs[pid] ?? "",
    kill: (pid, signal) => { killedWith.push([pid, signal]); },
  });
  assert.deepEqual(killedWith, [[222, "SIGKILL"]]);
  assert.equal(logs.some((m) => m.includes("api run") && m.includes("111")), true, logs.join("\n"));
});

test("sweepOrphans: 空白入りの置き場の孤児も binaryDirs で見分け、api run には送らない", async () => {
  const dir = "/Users/w/bin/My Folder/debug";
  const killed = [];
  await sweepOrphans(() => {}, {
    listProcesses: async () => `10 1 ${dir}/fleetest api monitor --interval 1\n11 1 ${dir}/fleetest api run --project P\n`,
    readEnvironment: async () => "x FT_PARENT_PID=1 ",
    kill: (pid, signal) => killed.push([pid, signal]),
  }, [dir]);
  assert.deepEqual(killed, [[10, "SIGKILL"]]);
  const activate = fs.readFileSync(path.join(root, "src/extension.ts"), "utf8");
  assert.match(activate, /sweepOrphans\([\s\S]{0,120}binaryDirs\(readConfig\(workspaceRoot\)\.binaryPath\)/);
});

test("findStoppingOrphanRuns: PPID=1 で印のある run だけ(生きた親の run・手で起こした run・他の常駐は含めない)", async () => {
  const bin = "/x/.build/debug";
  const processes = parseResidentProcesses([
    `10 1 S ${bin}/fleetest api run --project A`,
    `11 1 S ${bin}/fleetest run --profile P`,
    `12 4321 S ${bin}/fleetest api run --project A`,
    `13 1 S ${bin}/fleetest api run --project B`, // 印なし
    `14 1 S ${bin}/fleetest api monitor --project A`,
  ].join("\n"), { binaryDir: bin });
  const stopping = await findStoppingOrphanRuns(processes, [bin],
    async (pid) => (pid === 13 ? "x HOME=/Users/x" : "x FT_PARENT_PID=9999 "));
  assert.deepEqual([...stopping].sort(), [10, 11]);
  const panel = fs.readFileSync(path.join(root, "src/monitorPanel.ts"), "utf8");
  assert.match(panel, /findStoppingOrphanRuns\([\s\S]*?planResidentKill\([\s\S]{0,300}stoppingRunPids/);
  assert.match(panel, /t\("monitor\.residentKillClose\.runLeft"[\s\S]{0,200}showWarningMessage\(message\)/);
});
