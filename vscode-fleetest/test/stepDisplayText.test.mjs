import assert from "node:assert/strict";
import { test } from "node:test";
import { stepLogLines, depthIndent, foldsIntoPreviousLine } from "../src/stepDisplayText";

// Swift の StepLogLayout.lines と同じ規則(Sources/FTCore/ScenarioEvent.swift)

test("ブロックの入れ子(depth)は1段2字で字下げする", () => {
  assert.deepEqual(stepLogLines({ section: "action", comment: "中", status: "passed", depth: 2 }, "  "), ["        中"]);
  assert.equal(depthIndent({ depth: 1 }), "  ");
  assert.equal(depthIndent({}), "");
});

test("describeCommand だけの行は expectation でも ✅ を付けない", () => {
  assert.deepEqual(stepLogLines({ section: "expectation", command: "describeCommand", comment: "説明", status: "passed" }, "  "), ["    説明"]);
  assert.deepEqual(stepLogLines({ section: "expectation", command: "exist", comment: "説明", status: "passed" }, "  "), ["    説明 ✅"]);
});

test("同じ行の続きは成功とスキップを畳み、失敗は畳まない(Swift の StepLineFolding.folds と同じ)", () => {
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "passed" }), true);
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "skipped" }), true);
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "failed" }), false);
  assert.equal(foldsIntoPreviousLine({ continuesLine: false, status: "skipped" }), false);
});
