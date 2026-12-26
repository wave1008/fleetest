// remoteRunArgs.test.mjs
// remoteRunArgs.ts(normalizeRemoteHosts/parseRemoteHostsResponse/diffRemoteHostsForSync/
// deviceCommandArgs)のユニットテスト。node:test で実行する。
// esbuild が "../src/remoteRunArgs"(拡張子なし)を remoteRunArgs.ts に解決してバンドルする。

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  deviceCommandArgs,
  diffRemoteHostsForSync,
  mergeRemoteHostsSideFields,
  normalizeRemoteHosts,
  parseMachineColors,
  parseRemoteHostsResponse,
  remoteHostsOrderToSync,
  planRemoteHostWrites,
  applyRemoteHostWrites,
} from "../src/remoteRunArgs";

test("normalizeRemoteHosts: 配列でない/不正要素は除去", () => {
  assert.deepEqual(normalizeRemoteHosts(undefined), []);
  assert.deepEqual(normalizeRemoteHosts(null), []);
  assert.deepEqual(
    normalizeRemoteHosts([null, "not-an-object", 42, { machine: "", host: "" }]),
    [],
  );
});

// machine 空欄は host の**ホスト部**で埋める(user@ は落とす)。丸ごと流用すると、
// 登録名に使えない文字("@")を含む名前になり CLI の validateName に弾かれる。
// 規則は remoteRunArgs.ts の defaultMachineForHost(Swift 側と対。
// remoteHostDefaultMachine.test.mjs が同期を見る)
test("normalizeRemoteHosts: machine 空なら host のホスト部を流用", () => {
  assert.deepEqual(
    normalizeRemoteHosts([{ machine: "", host: "user@mac-01", dir: "" }]),
    [{ machine: "mac-01", host: "user@mac-01", dir: "", fmConcurrency: 0, color: "", enabled: true, developerDir: "" }],
  );
});

test("normalizeRemoteHosts: host 空でも machine があれば残す(壊れた登録として設定タブにそのまま出す)", () => {
  assert.deepEqual(
    normalizeRemoteHosts([{ machine: "broken", host: "", dir: "" }]),
    [{ machine: "broken", host: "", dir: "", fmConcurrency: 0, color: "", enabled: true, developerDir: "" }],
  );
});

test("normalizeRemoteHosts: 型不正フィールドは空文字扱い(dir/host が string でない)", () => {
  assert.deepEqual(
    normalizeRemoteHosts([{ machine: "x", host: 123, dir: null }]),
    [{ machine: "x", host: "", dir: "", fmConcurrency: 0, color: "", enabled: true, developerDir: "" }],
  );
});

test("normalizeRemoteHosts: machine は CLI 契約どおり保持する(RR-13 のキャッシュ)", () => {
  assert.deepEqual(
    normalizeRemoteHosts([{ machine: "mac-02", host: "mac-02", dir: "" }]),
    [{ machine: "mac-02", host: "mac-02", dir: "", fmConcurrency: 0, color: "", enabled: true, developerDir: "" }],
  );
});

test("parseRemoteHostsResponse: {hosts:[…]} を正規化して返す", () => {
  assert.deepEqual(
    parseRemoteHostsResponse({ hosts: [{ machine: "mac-01", host: "user@mac-01", dir: "" }] }),
    [{ machine: "mac-01", host: "user@mac-01", dir: "", fmConcurrency: 0, color: "", enabled: true, developerDir: "" }],
  );
});

test("parseRemoteHostsResponse: 形が違えば undefined", () => {
  assert.equal(parseRemoteHostsResponse(null), undefined);
  assert.equal(parseRemoteHostsResponse({}), undefined);
  assert.equal(parseRemoteHostsResponse({ hosts: "not-an-array" }), undefined);
  assert.equal(parseRemoteHostsResponse("not-an-object"), undefined);
});

test("diffRemoteHostsForSync: previous に無い名前は全部 upsert 対象", () => {
  const next = [{ machine: "mac-01", host: "user@mac-01", dir: "" }];
  assert.deepEqual(diffRemoteHostsForSync([], next), { removedNames: [], upserts: next });
});

test("diffRemoteHostsForSync: next に無い名前は removedNames、内容不変なら upserts に含めない", () => {
  const previous = [
    { machine: "mac-01", host: "user@mac-01", dir: "" },
    { machine: "mac-02", host: "mac-02", dir: "" },
  ];
  const next = [{ machine: "mac-01", host: "user@mac-01", dir: "" }];
  assert.deepEqual(diffRemoteHostsForSync(previous, next), { removedNames: ["mac-02"], upserts: [] });
});

test("diffRemoteHostsForSync: 同名でも host/dir/machine が変われば upserts に入る", () => {
  const previous = [{ machine: "mac-01", host: "user@mac-01", dir: "" }];
  const next = [{ machine: "mac-01", host: "user@mac-01", dir: "/tmp/runner" }];
  assert.deepEqual(diffRemoteHostsForSync(previous, next), { removedNames: [], upserts: next });
});

test("diffRemoteHostsForSync: rename は旧名の removedNames + 新名の upserts の両方に現れる", () => {
  const previous = [{ machine: "old", host: "user@mac-01", dir: "" }];
  const next = [{ machine: "new", host: "user@mac-01", dir: "" }];
  assert.deepEqual(diffRemoteHostsForSync(previous, next), { removedNames: ["old"], upserts: next });
});

const planFor = (previous, next) => planRemoteHostWrites(previous, diffRemoteHostsForSync(previous, next));

// CLI(ApiRemoteHostsCommand.applyWrites)の写し: --remove → --import を1件ずつ検査し、1件でも落ちれば何も保存しない
function fakeRegistry(initial, reject = () => false) {
  const state = { hosts: initial };
  return {
    state,
    send: async ({ removing, entries }) => {
      let hosts = state.hosts.filter((h) => h.machine !== removing);
      for (const entry of entries) {
        if (entry.machine === "local") continue;
        if (reject(entry) || hosts.some((h) => h.machine !== entry.machine && h.host === entry.host)) {
          return { error: `rejected ${entry.machine}` };
        }
        const index = hosts.findIndex((h) => h.machine === entry.machine);
        hosts = index < 0 ? [...hosts, entry] : hosts.map((h, i) => (i === index ? entry : h));
      }
      state.hosts = hosts;
      return { hosts };
    },
  };
}

const apply = (registry, previous, next) =>
  applyRemoteHostWrites(previous, planFor(previous, next), registry.send, () => {});

test("planRemoteHostWrites: 改名は削除と追加の1回になり、developerDir を旧登録から引き継ぐ", () => {
  const previous = [
    { machine: "old", host: "user@mac-01", dir: "", developerDir: "/Applications/Xcode.app" },
    { machine: "gone", host: "mac-02", dir: "" },
  ];
  const next = [{ machine: "new", host: "user@mac-01", dir: "" }];
  assert.deepEqual(planFor(previous, next), [
    { removing: "old", entries: [{ ...next[0], developerDir: "/Applications/Xcode.app" }] },
    { removing: "gone", entries: [] },
  ]);
});

test("planRemoteHostWrites: 名前と host を同時に変えた行は、削除と追加が1回で developerDir は引き継がない", () => {
  const previous = [{ machine: "a", host: "h1", dir: "", developerDir: "/Applications/Xcode.app" }];
  const next = [{ machine: "b", host: "h2", dir: "" }];
  assert.deepEqual(planFor(previous, next), [{ removing: "a", entries: next }]);
});

test("planRemoteHostWrites: 純粋な削除は削除だけ・編集だけは追加だけ", () => {
  const previous = [{ machine: "a", host: "h1", dir: "" }, { machine: "b", host: "h2", dir: "" }];
  assert.deepEqual(planFor(previous, [previous[0]]), [{ removing: "b", entries: [] }]);
  const edited = [previous[0], { ...previous[1], dir: "/tmp/r" }];
  assert.deepEqual(planFor(previous, edited), [{ entries: [edited[1]] }]);
  assert.deepEqual(planFor(previous, previous), []);
});

test("planRemoteHostWrites: host の同じ削除・追加が1対1でなければ developerDir を引き継がない", () => {
  const previous = [{ machine: "a", host: "h", dir: "", developerDir: "/A.app" }, { machine: "b", host: "h", dir: "" }];
  const writes = planFor(previous, [{ machine: "c", host: "h", dir: "" }]);
  assert.equal(writes.flatMap((w) => w.entries).some((e) => e.developerDir !== undefined), false);
});

test("applyRemoteHostWrites: 追加が断られたら旧登録が残る(名前と host の同時変更・改名・host の付け替え)", async () => {
  const previous = [{ machine: "a", host: "h1", dir: "" }, { machine: "b", host: "h2", dir: "" }];
  const cases = [
    [{ machine: "x", host: "h9", dir: "bad" }, previous[1]],
    [{ machine: "x", host: "h1", dir: "bad" }, previous[1]],
    [{ machine: "b", host: "h1", dir: "bad" }],
    // 2行同時: 追加が断られたら、どちらの旧行も消さない
    [{ machine: "x", host: "h9", dir: "bad" }],
  ];
  for (const next of cases) {
    const registry = fakeRegistry(previous, (entry) => entry.dir === "bad");
    const result = await apply(registry, previous, next);
    assert.deepEqual(registry.state.hosts, previous, JSON.stringify(next));
    assert.match(result.error, /^rejected/);
  }
});

test("applyRemoteHostWrites: 消した行の host を別の既存の行へ移せる・固定行が混じっても削除できる", async () => {
  const previous = [{ machine: "a", host: "h1", dir: "" }, { machine: "b", host: "h2", dir: "" }];
  const moved = [{ machine: "local", host: "me", dir: "" }, { machine: "b", host: "h1", dir: "" }];
  const registry = fakeRegistry(previous);
  assert.equal((await apply(registry, previous, moved)).error, undefined);
  assert.deepEqual(registry.state.hosts, [moved[1]]);
  const removal = fakeRegistry(previous);
  await apply(removal, previous, [moved[0], previous[0]]);
  assert.deepEqual(removal.state.hosts, [previous[0]]);
});

test("applyRemoteHostWrites: 既存の行が手放した host を、同じ回に足す行が使える(並びは足す行が先でも)", async () => {
  const previous = [{ machine: "a", host: "h1", dir: "" }];
  const next = [{ machine: "c", host: "h1", dir: "" }, { machine: "a", host: "h3", dir: "" }];
  const registry = fakeRegistry(previous);
  assert.equal((await apply(registry, previous, next)).error, undefined);
  assert.deepEqual(registry.state.hosts, [next[1], next[0]]);
});

test("deviceCommandArgs: local は apiArgs をそのまま返す(1バイトも変えない契約)", () => {
  assert.deepEqual(
    deviceCommandArgs({ kind: "local" }, ["api", "installed-devices"]),
    ["api", "installed-devices"],
  );
  assert.deepEqual(
    deviceCommandArgs({ kind: "local" }, ["api", "device-catalog"]),
    ["api", "device-catalog"],
  );
});

test("deviceCommandArgs: remote は `remote exec <machine> -- <apiArgs>` へ包む", () => {
  assert.deepEqual(
    deviceCommandArgs({ kind: "remote", machine: "M1Max" }, ["api", "installed-devices"]),
    ["remote", "exec", "M1Max", "--", "api", "installed-devices"],
  );
  assert.deepEqual(
    deviceCommandArgs({ kind: "remote", machine: "M1Max" }, ["api", "device-catalog"]),
    ["remote", "exec", "M1Max", "--", "api", "device-catalog"],
  );
});

test("deviceCommandArgs: remote は apiArgs を変更しない(呼び出し側の配列を書き換えない)", () => {
  const apiArgs = ["api", "create-device", "--name", "foo"];
  const result = deviceCommandArgs({ kind: "remote", machine: "studio" }, apiArgs);
  assert.deepEqual(apiArgs, ["api", "create-device", "--name", "foo"], "元の配列は不変");
  assert.deepEqual(result, ["remote", "exec", "studio", "--", "api", "create-device", "--name", "foo"]);
});

// FM 並列枠だけを変えた編集が「変更なし」と判定されると、CLI へ届かないまま直後の
// remoteConfig が入力を古い値へ戻す = **打った値が消える**(2026-09-02 の実害)
test("diffRemoteHostsForSync: FM 並列枠だけの変更も upsert 対象", () => {
  const previous = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 0 }];
  const next = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 1 }];
  const { upserts, removedNames } = diffRemoteHostsForSync(previous, next);
  assert.equal(removedNames.length, 0);
  assert.deepEqual(upserts.map((h) => h.fmConcurrency), [1]);
});

test("diffRemoteHostsForSync: 何も変わっていなければ upsert しない", () => {
  const same = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 1 }];
  assert.equal(diffRemoteHostsForSync(same, same).upserts.length, 0);
});

// normalizeRemoteHosts が欄を落とすと、diff の previous 側が常に未設定になり上と同じ実害が出る
test("normalizeRemoteHosts: fmConcurrency を落とさない", () => {
  const [row] = normalizeRemoteHosts([{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 2 }]);
  assert.equal(row.fmConcurrency, 2);
  const [unset] = normalizeRemoteHosts([{ machine: "M1Max", host: "user@h", dir: "" }]);
  assert.equal(unset.fmConcurrency, 0, "未設定は 0");
});

// 応答の欄の据え置き。**書き込み(--import/--remove)の応答からも控えを更新する**のが要点 ——
// 読み取り時にしか控えないと、書き込み直後に webview へ送り返す local が古いままになり、
// 固定行(この機械)に打った FM 枠が打った瞬間に元へ戻る(= 変更できない)
test("mergeRemoteHostsSideFields: 応答の欄で更新し、無い欄は据え置く", () => {
  const previous = { defaultFMConcurrency: 5,
                     local: { machine: "local", host: "wave1008@localhost", fmConcurrency: 0 } };

  const written = mergeRemoteHostsSideFields(previous, {
    defaultFMConcurrency: 5,
    local: { machine: "local", host: "wave1008@localhost", fmConcurrency: 3 },
  });
  assert.equal(written.local.fmConcurrency, 3, "書き込み後の値を控える");

  // 失敗応答(欄が無い)で控えを消さない —— 消すと固定行が画面から消える
  const failed = mergeRemoteHostsSideFields(previous, {});
  assert.equal(failed.local.fmConcurrency, 0);
  assert.equal(failed.defaultFMConcurrency, 5);
});

// ---- バッジ色パレット(machineColors[])。パレットの定義自体は CLI が持つ(拡張は定数を持たない) ----

// normalizeRemoteHosts が color を落とすと、diff の previous 側が常に未設定になり、色だけの
// 編集が「変更なし」と判定されて CLI へ届かない(fmConcurrency で実際に踏んだのと同じ型)
test("normalizeRemoteHosts: color を読み、欠落は空文字(未設定)", () => {
  const [withColor] = normalizeRemoteHosts([{ machine: "M1Ultra", host: "user@h", dir: "", color: "rose" }]);
  assert.equal(withColor.color, "rose");
  const [unset] = normalizeRemoteHosts([{ machine: "M1Max", host: "user@h", dir: "" }]);
  assert.equal(unset.color, "", "未設定は空文字");
  const [nonString] = normalizeRemoteHosts([{ machine: "M1Max", host: "user@h", dir: "", color: 42 }]);
  assert.equal(nonString.color, "", "非文字列は空文字扱い");
});

test("diffRemoteHostsForSync: 色だけの変更も upsert 対象", () => {
  const previous = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 0, color: "" }];
  const next = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 0, color: "rose" }];
  const { upserts, removedNames } = diffRemoteHostsForSync(previous, next);
  assert.equal(removedNames.length, 0);
  assert.deepEqual(upserts.map((h) => h.color), ["rose"]);
});

test("diffRemoteHostsForSync: 色を含め何も変わっていなければ upsert しない", () => {
  const same = [{ machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 1, color: "sky" }];
  assert.equal(diffRemoteHostsForSync(same, same).upserts.length, 0);
});

test("parseMachineColors: 配列を key/color で採り、不正 hex・空鍵は捨てる", () => {
  assert.deepEqual(
    parseMachineColors({
      machineColors: [
        { key: "rose", color: "#f6c1cc" },
        { key: "sky", color: "#BCD6F5" },       // 大文字 hex も許容
        { key: "bad-hex", color: "not-a-color" }, // 捨てる
        { key: "", color: "#ffffff" },            // 鍵が空 → 捨てる
        { key: "short", color: "#fff" },          // 3桁 hex は不可 → 捨てる
        "not-an-object",
        null,
      ],
    }),
    [{ key: "rose", color: "#f6c1cc" }, { key: "sky", color: "#BCD6F5" }],
  );
});

test("parseMachineColors: 配列でない/欠落は undefined(古い CLI は色機能を黙って無効にする)", () => {
  assert.equal(parseMachineColors({}), undefined);
  assert.equal(parseMachineColors({ machineColors: "not-an-array" }), undefined);
  assert.equal(parseMachineColors(null), undefined);
});

test("mergeRemoteHostsSideFields: machineColors も応答で更新し、無ければ据え置く", () => {
  const previous = { machineColors: [{ key: "rose", color: "#f6c1cc" }] };
  const written = mergeRemoteHostsSideFields(previous, {
    machineColors: [{ key: "sky", color: "#bcd6f5" }],
  });
  assert.deepEqual(written.machineColors, [{ key: "sky", color: "#bcd6f5" }]);

  // 古い CLI・失敗応答(欄が無い)では据え置く —— 消すとパレットが不安定に消えたり戻ったりする
  const kept = mergeRemoteHostsSideFields(previous, {});
  assert.deepEqual(kept.machineColors, [{ key: "rose", color: "#f6c1cc" }]);
});

test("マシン有効: normalize は欠落を true に・diff は enabled だけの変更を upsert する", () => {
  const [missing, off] = normalizeRemoteHosts([
    { machine: "A", host: "u@a", dir: "" },
    { machine: "B", host: "u@b", dir: "", enabled: false },
  ]);
  assert.equal(missing.enabled, true);
  assert.equal(off.enabled, false);
  const { upserts } = diffRemoteHostsForSync([missing], [{ ...missing, enabled: false }]);
  assert.deepEqual(upserts.map((h) => h.machine), ["A"]);
  assert.equal(diffRemoteHostsForSync([missing], [{ ...missing, enabled: true }]).upserts.length, 0);
});

test("normalizeRemoteHosts: developerDir(Xcode pin)を読み、欠落は空文字(未設定)", () => {
  const [pinned] = normalizeRemoteHosts([
    { machine: "M1Ultra", host: "user@h", dir: "", developerDir: "/Applications/Xcode_27.app" },
  ]);
  assert.equal(pinned.developerDir, "/Applications/Xcode_27.app");
  const [unset] = normalizeRemoteHosts([{ machine: "M1Max", host: "user@h", dir: "" }]);
  assert.equal(unset.developerDir, "", "未設定は空文字");
  const [nonString] = normalizeRemoteHosts([{ machine: "M1Max", host: "user@h", dir: "", developerDir: 42 }]);
  assert.equal(nonString.developerDir, "", "非文字列は空文字扱い");
});

// developerDir には設定タブの入力欄が無い(CLI の口だけが書く)。次の2本は「拡張がこの欄を
// 知らずに往復させても pin を消さない」契約を固定する(--set-remote-machines-pin の実害の再現防止)。
test("diffRemoteHostsForSync: developerDir は比較対象にしない(pin だけを理由に upsert しない)", () => {
  const pinned = { machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 0, color: "",
                   enabled: true, developerDir: "/Applications/Xcode_27.app" };
  // webview(next側)は developerDir のキー自体を持たない(currentHostsPayload と同じ形)
  const { host, dir, fmConcurrency, color, enabled, machine } = pinned;
  const nextFromWebview = { machine, host, dir, fmConcurrency, color, enabled };
  assert.equal(diffRemoteHostsForSync([pinned], [nextFromWebview]).upserts.length, 0,
    "developerDir だけの見かけ上の差では upsert しない");
});

test("diffRemoteHostsForSync: pin 済みマシンの他欄編集は upsert に developerDir キーを含まない", () => {
  const pinned = { machine: "M1Ultra", host: "user@h", dir: "", fmConcurrency: 0, color: "",
                   enabled: true, developerDir: "/Applications/Xcode_27.app" };
  // dir だけ編集。webview からの送信値は developerDir のキーを持たない
  const nextFromWebview = { machine: "M1Ultra", host: "user@h", dir: "/new/base", fmConcurrency: 0,
                            color: "", enabled: true };
  const { upserts } = diffRemoteHostsForSync([pinned], [nextFromWebview]);
  assert.equal(upserts.length, 1);
  assert.equal("developerDir" in upserts[0], false,
    "developerDir キーが無ければ CLI の import は既存の pin を保つ(ApiRemoteHostsCommand.mergingDeveloperDir)");
  assert.equal(JSON.stringify(upserts[0]).includes("developerDir"), false);
});

const hostsNamed = (...names) => names.map((machine) => ({ machine, host: `u@${machine}`, dir: "" }));

test("remoteHostsOrderToSync: 並びが同じなら undefined", () => {
  assert.equal(remoteHostsOrderToSync(hostsNamed("a", "b"), hostsNamed("a", "b")), undefined);
});

test("remoteHostsOrderToSync: 並びが違えば設定タブの順を返す", () => {
  assert.deepEqual(remoteHostsOrderToSync(hostsNamed("a", "b", "c"), hostsNamed("a", "c", "b")), ["a", "c", "b"]);
});

test("remoteHostsOrderToSync: local と登録簿に無い名前(書き込み失敗)は数えない", () => {
  assert.equal(remoteHostsOrderToSync(hostsNamed("a", "b"), hostsNamed("local", "a", "x", "b")), undefined);
  assert.deepEqual(remoteHostsOrderToSync(hostsNamed("a", "b"), hostsNamed("local", "b", "x", "a")), ["b", "a"]);
});
