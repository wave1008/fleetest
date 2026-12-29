// Scripts/replay.py はケースの後始末を必ず撃つ(端末の向き・文字サイズ等が後ろのケースに残らない)。

import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { test } from "node:test";

const ROOT = resolve(import.meta.dirname, "../..");
const CASES = join(ROOT, "Scripts/replay-cases");

/** 偽の MCP で run_forms を回し、撃ったツール名と結果を返す。failOn のツールは失敗を答える */
function run(caseObject, failOn = null) {
  const code = [
    "import json, sys",
    "sys.dont_write_bytecode = True",
    `sys.path.insert(0, ${JSON.stringify(join(ROOT, "Scripts"))})`,
    "import replay",
    "calls = []",
    "class Fake:",
    "    def tool(self, name, arguments):",
    "        calls.append(name)",
    `        return ("text", name == ${failOn === null ? "None" : JSON.stringify(failOn)})`,
    'target = replay.Target("local", None, "android", "serial", "x")',
    `case = json.loads(${JSON.stringify(JSON.stringify(caseObject))})`,
    "try:",
    "    replay.run_forms(Fake(), target, case, None, lambda line: None)",
    '    result = "ok"',
    "except replay.CannotRun:",
    '    result = "cannot"',
    'print(json.dumps({"calls": calls, "result": result}))',
  ].join("\n");
  return JSON.parse(execFileSync("python3", ["-B", "-c", code], { encoding: "utf8" }));
}

const base = { id: "c", resetSeconds: 0, rounds: 1, forms: [{ name: "f", replyOnly: true, settleSeconds: 0, steps: [["ft_tap", {}]] }] };

test("teardown は緑の後にも、準備で抜けた後にも撃つ", () => {
  const withTeardown = { ...base, setup: [["ft_launch", {}]], teardown: [["ft_terminate", {}]] };
  assert.deepEqual(run(withTeardown), { calls: ["ft_launch", "ft_tap", "ft_terminate"], result: "ok" });
  assert.deepEqual(run(withTeardown, "ft_launch"), { calls: ["ft_launch", "ft_terminate"], result: "cannot" });
  assert.equal(run(withTeardown, "ft_terminate").result, "cannot");
});

test("横向きにするケースは縦へ戻して終わる", () => {
  const rotated = { ...base, setup: [["ft_rotate", { orientation: "landscape" }]] };
  assert.deepEqual(run(rotated).calls, ["ft_rotate", "ft_tap", "ft_rotate"]);
  assert.deepEqual(run(base).calls, ["ft_tap"]);
});

test("端末の設定を変えるケースは戻す手を持つ", () => {
  let seen = 0;
  for (const name of readdirSync(CASES).filter((n) => n.endsWith(".json"))) {
    const spec = JSON.parse(readFileSync(join(CASES, name), "utf8"));
    const body = JSON.stringify([spec.setup, spec.reset, spec.forms]);
    for (const [changes, restore] of [['"font_scale"', '"font_scale","1.0"'], ['"set-app-locales"', '"--locales"]'], ['"wm","size","1', '"wm","size","reset"']]) {
      if (!body.includes(changes)) continue;
      seen += 1;
      assert.ok(JSON.stringify(spec.teardown ?? []).includes(restore), `${name}: ${changes} を戻す teardown が無い`);
    }
  }
  assert.ok(seen >= 4, `走査がケースに届いていない: ${seen}`);
});

test("スクロール画面の要素を撃つケースは、そこへ移る手を持つ", () => {
  const spec = JSON.parse(readFileSync(join(CASES, "dsl-emu-F2.json"), "utf8"));
  assert.match(JSON.stringify(spec.reset), /#nav_scroll/);
  assert.ok(!JSON.stringify(spec.reset).includes("resume"));
});
