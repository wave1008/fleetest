import assert from "node:assert/strict";
import { test } from "node:test";
import { stepLogLines, stepNoteLine, detailLead, withStepNote, depthIndent, foldsIntoPreviousLine, isUnmetBranch, hiddenInLog } from "../src/stepDisplayText";

// Swift の StepLogLayout.lines と同じ規則(Sources/FTCore/ScenarioEvent.swift)

test("ブロックの入れ子(depth)は1段2字で字下げする", () => {
  assert.deepEqual(stepLogLines({ section: "action", comment: "中", status: "passed", depth: 2 }, "  "), ["        中"]);
  assert.equal(depthIndent({ depth: 1 }), "  ");
  assert.equal(depthIndent({}), "");
});

test("describeCommand だけの行は expectation でも ✅ を付けない", () => {
  assert.deepEqual(stepLogLines({ section: "expectation", command: "describeCommand", comment: "説明", status: "passed" }, "  "), ["    説明"]);
  assert.deepEqual(stepLogLines({ section: "expectation", command: "branch", comment: "あれば → true", status: "passed" }, "  "), ["    あれば → true"]);
  assert.deepEqual(stepLogLines({ section: "expectation", command: "exist", comment: "説明", status: "passed" }, "  "), ["    説明 ✅"]);
});

test("同じ行の続きは成功とスキップを畳み、失敗は畳まない(Swift の StepLineFolding.folds と同じ)", () => {
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "passed" }), true);
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "skipped" }), true);
  assert.equal(foldsIntoPreviousLine({ continuesLine: true, status: "failed" }), false);
  assert.equal(foldsIntoPreviousLine({ continuesLine: false, status: "skipped" }), false);
});

test("注記(note)は行の下の1段深い子の行で、depth と indent を引き継ぐ(DR-283)", () => {
  assert.equal(stepNoteLine({ section: "action", note: "fell back to XCUITest" }, "  "), "      ⚠️ fell back to XCUITest");
  assert.equal(stepNoteLine({ section: "action", note: "n", depth: 1 }, "  "), "        ⚠️ n");
  assert.equal(stepNoteLine({}, "  "), undefined);
  assert.equal(stepNoteLine({ note: "" }, "  "), undefined);
  // 子の行はステップの行より深い
  const [head] = stepLogLines({ section: "action", comment: "押す", status: "passed", depth: 1 }, "  ");
  assert.ok(stepNoteLine({ section: "action", note: "n", depth: 1 }, "  ").length - "⚠️ n".length > head.length - "押す".length);
});

test("1行で出す画面(録画・エクスポート)は注記を括弧で後ろに付ける(DR-283)", () => {
  assert.equal(withStepNote({ note: "fell back to XCUITest" }, "tap \"#a\""), "tap \"#a\"(fell back to XCUITest)");
  assert.equal(withStepNote({}, "tap"), "tap");
  assert.equal(withStepNote({ note: "" }, "tap"), "tap");
});


test("不成立の ifCanSelect は印を付けない・打ち切りの ifCanSelect と他のスキップは ⚠️(Swift の StepLogLayout.isUnmetBranch と同じ。DR-284)", () => {
  const unmet = { section: "action", command: "ifCanSelect", status: "skipped", detail: "condition not met", comment: "あれば押す → false" };
  assert.equal(isUnmetBranch(unmet), true);
  assert.deepEqual(stepLogLines(unmet, ""), ["  あれば押す → false"]);
  assert.deepEqual(stepLogLines({ ...unmet, detail: "scenario aborted" }, ""), ["  あれば押す → false ⚠️"]);
  assert.deepEqual(stepLogLines({ ...unmet, command: "select" }, ""), ["  あれば押す → false ⚠️"]);
  // procedure の中(行は procedure の名前 = `→ false` で結果を言わない)は印を残す
  assert.equal(isUnmetBranch({ ...unmet, comment: "ログイン" }), false);
  assert.deepEqual(stepLogLines({ ...unmet, comment: "ログイン" }, ""), ["  ログイン ⚠️"]);
  // condition / action / expectation の外は `→ false` を付けないので印を残す
  assert.equal(isUnmetBranch({ ...unmet, section: undefined }), false);
  assert.equal(isUnmetBranch({ ...unmet, section: "beforeAll" }), false);
});

test("condition / action / expectation の外は成功とスキップを出さず、失敗・注記つきは出す(Swift の StepLogLayout.hiddenOutsideSections と同じ)", () => {
  for (const section of [undefined, "beforeAll", "afterEach"]) {
    assert.equal(hiddenInLog({ section, status: "passed" }), true);
    assert.equal(hiddenInLog({ section, status: "skipped" }), true);
    assert.equal(hiddenInLog({ section, status: "failed" }), false);
    assert.equal(hiddenInLog({ section, status: "passed", note: "late" }), false);
  }
  assert.equal(hiddenInLog({ section: "action", status: "passed" }), false);
  assert.equal(hiddenInLog({ section: "action", status: "passed", continuesLine: true }), true, "畳む行は節の中でも出さない");
});

test("節の外(section 無し)の行・注記・理由は見出しと同じ段に置く(Swift の StepLogLayout.lines の base と同じ。DR-296)", () => {
  assert.deepEqual(stepLogLines({ section: "condition", startsSection: true, comment: "前提", status: "failed" }, "  "), ["  condition", "    前提 ❌"]);
  assert.deepEqual(stepLogLines({ comment: "外", status: "failed" }, "  "), ["  外 ❌"]);
  assert.equal(stepNoteLine({ note: "n" }, "  "), "    ⚠️ n");
  assert.equal(detailLead({ section: "action" }), "     ");
  assert.equal(detailLead({}), "   ");
});
