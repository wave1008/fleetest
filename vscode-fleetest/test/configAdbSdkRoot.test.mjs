// resolveAdb の候補順は Sources/FTCore/AdbPolicy.swift の AdbLocator と同じ(ANDROID_HOME → ANDROID_SDK_ROOT)。
// 結果はプロセス内に控えるので、このファイルは1件だけ。
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { resolveAdb } from "../src/config.ts";

test("resolveAdb: ANDROID_HOME が無ければ ANDROID_SDK_ROOT の adb を使う", (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "ft-adb-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const adb = path.join(root, "platform-tools", "adb");
  fs.mkdirSync(path.dirname(adb), { recursive: true });
  fs.writeFileSync(adb, "#!/bin/sh\n", { mode: 0o755 });
  delete process.env.ANDROID_HOME;
  process.env.ANDROID_SDK_ROOT = root;
  assert.equal(resolveAdb(), adb);
});
