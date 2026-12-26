// グリッドの操作がデバイスを切り替えて宛先を取れなかった回は、撃つ口へ進まない(一覧の取り直しが2回走る)。
// MonitorLiveController はスタブでは作れないので、ソース走査で固定する

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));

test("handleGridAction: 切り替えで宛先が取れなければ、撃つ前に断る", () => {
  const source = fs.readFileSync(path.join(root, "src/monitorLiveController.ts"), "utf8");
  const start = source.indexOf("async handleGridAction(");
  const end = source.indexOf("this.runGridAction(action);", start);
  assert.ok(start >= 0 && end > start);
  assert.match(source.slice(start, end),
    /if \(switching && this\.serveTargetError !== undefined\) \{\s*this\.post\(\{ type: "gridActionError"[^}]*\}\);\s*return;/);
});
