import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { RunResultLedger } from "../src/runResultLedger";

function make() {
  const ledger = new RunResultLedger();
  const applied = [];
  const fail = (scenario, variant, worker, discarded = false) =>
    ledger.failed(scenario, variant, { worker, discarded, apply: () => applied.push(scenario) });
  return { ledger, applied, fail };
}

test("回し直しで成功した失敗は適用しない(requeued あり・結果を捨てた終了の両方)", () => {
  const { ledger, applied, fail } = make();
  ledger.started("A", undefined, "w1");
  fail("A", undefined, "w1");
  ledger.requeued("A", undefined);
  ledger.started("B", undefined, "w1");
  fail("B", undefined, "w1", true);
  ledger.started("C", undefined, "w1"); // 捨てた終了は別の単位の開始では適用しない
  ledger.started("B", undefined, "w2");
  ledger.passed("B", undefined);
  ledger.started("A", undefined, "w2");
  ledger.passed("A", undefined);
  ledger.flush();
  assert.deepEqual(applied, []);
  assert.equal(ledger.hasFailure("A"), false);
});

test("ただの失敗は同じデバイスが次を始めた時点で適用し、残りは flush で適用する", () => {
  const { ledger, applied, fail } = make();
  fail("A", undefined, "w1");
  ledger.started("B", undefined, "w2");
  assert.deepEqual(applied, []);
  ledger.started("C", undefined, "w1");
  assert.deepEqual(applied, ["A"]);
  fail("C", undefined, "w1");
  ledger.flush();
  assert.deepEqual(applied, ["A", "C"]);
});

test("途中で死んだ run: 走り切っていないバリアントのある項目は未完了", () => {
  const { ledger, fail } = make();
  ledger.passed("onlyOneVariant", "light");
  ledger.passed("running", "light");
  ledger.started("running", "dark", "w1");
  ledger.passed("plain", undefined);
  fail("red", "light", "w1");
  ledger.started("red", "dark", "w1");
  assert.equal(ledger.isUnfinished("onlyOneVariant", false), true);
  assert.equal(ledger.isUnfinished("onlyOneVariant", true), false);
  assert.equal(ledger.isUnfinished("running", true), true);
  assert.equal(ledger.isUnfinished("plain", false), false);
  assert.equal(ledger.isUnfinished("red", false), false);
  assert.equal(ledger.isUnfinished("never", true), true);
});

// executeRun は vscode.TestRun が要るので、配線はソースで固定する
test("runHandler: 失敗は控えに預け、終了時に flush してから未完了を errored にする", () => {
  const src = fs.readFileSync(path.resolve(process.cwd(), "src", "runHandler.ts"), "utf8");
  assert.match(src, /ledger\.failed\(action\.scenario, action\.variant, \{/);
  assert.equal((src.match(/run\.failed\(item, messages, durationMs\)/g) ?? []).length, 1);
  assert.match(src, /apply: \(\) => run\.failed\(item, messages, durationMs\)/);
  assert.match(src, /ledger\.flush\(\);\s*for \(const \[id, item\] of targets\) \{\s*if \(ledger\.isUnfinished\(id, sawEnd\)\)/);
});
