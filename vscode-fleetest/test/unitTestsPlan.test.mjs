// Scripts/unit-tests.py の build_jobs(どのクラスを1件ずつに分け、どの順で投入するか)を実際に走らせて固定する。
// 重いクラスが1プロセスに戻ると、テストは緑のまま全体の所要だけが延びる。

import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import path from "node:path";
import { test } from "node:test";

const SCRIPT = path.join(process.cwd(), "..", "Scripts/unit-tests.py");
const CODE = `
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("unit_tests", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
a = json.load(sys.stdin)
jobs, ideal = m.build_jobs(a["classes"], {k: "b" for k in a["classes"]}, a["durations"], a["workers"])
print(json.dumps({"ideal": ideal, "jobs": [[e, s, sorted(x)] for e, _, s, x in jobs]}))
`;

/** -B: Scripts/ に __pycache__ を作らない */
function plan(classes, durations, workers = 4) {
  return JSON.parse(execFileSync("python3", ["-B", "-c", CODE, SCRIPT], {
    input: JSON.stringify({ classes, durations, workers }), encoding: "utf8",
  }));
}

const CLASSES = { "M.Heavy": ["a", "b", "c", "new"], "M.Light": ["x", "y"], "M.Other": ["z"] };
const DURATIONS = {
  "M.Heavy/a": 30, "M.Heavy/b": 9, "M.Heavy/c": 0,
  "M.Light": 2, "M.Light/x": 1, "M.Light/y": 1,
  "M.Other": 12, "M.Other/z": 12,
};
const selectorsOf = (p, cls) => p.jobs.map((j) => j[1]).filter((s) => s.split("/")[0] === cls).sort();

/** どう割り振っても、一覧の全テストがちょうど1回ずつ期待集合に入る(欠けると「終わった行が無い」を見落とす)。 */
function assertCoversAllOnce(p, classes) {
  const all = Object.entries(classes).flatMap(([k, ts]) => ts.map((t) => `${k}/${t}`)).sort();
  assert.deepEqual(p.jobs.flatMap((j) => j[2]).sort(), all);
}

test("重いクラスは、記録の無いテストが混じっても1件ずつに分ける", () => {
  const p = plan(CLASSES, DURATIONS);
  assert.deepEqual(selectorsOf(p, "M.Heavy"), ["M.Heavy/a", "M.Heavy/b", "M.Heavy/c", "M.Heavy/new"]);
  assertCoversAllOnce(p, CLASSES);
});

test("記録の無いテストは、同じクラスの既知の最長と同じ見込みで先に投入する", () => {
  const p = plan(CLASSES, DURATIONS);
  assert.equal(p.jobs.find((j) => j[1] === "M.Heavy/new")[0], 30);
  assert.deepEqual(p.jobs.slice(0, 2).map((j) => j[1]).sort(), ["M.Heavy/a", "M.Heavy/new"]);
});

test("クラスの見込みは、記録の無いテストを既知の平均で数える", () => {
  // 既知の和 39 + 平均 13 = 52。52 + 2 + 12 = 66 を 4 並列で割る
  assert.equal(plan(CLASSES, DURATIONS).ideal, 66 / 4);
});

test("軽いクラスは、記録の無いテストが混じっても分けない", () => {
  const classes = { ...CLASSES, "M.Light": ["x", "y", "new"] };
  const p = plan(classes, DURATIONS);
  assert.deepEqual(selectorsOf(p, "M.Light"), ["M.Light"]);
  assertCoversAllOnce(p, classes);
});

test("テストの記録が1件も無いクラスは、クラスの実時間の記録が重くてもクラス単位で回す", () => {
  const classes = { ...CLASSES, "M.Fresh": ["p", "q"] };
  const p = plan(classes, { ...DURATIONS, "M.Fresh": 500 });
  assert.deepEqual(selectorsOf(p, "M.Fresh"), ["M.Fresh"]);
  assertCoversAllOnce(p, classes);
});

test("記録が全く無ければ、全部クラス単位で閾値も無い", () => {
  const p = plan(CLASSES, {});
  assert.equal(p.ideal, null);
  assert.deepEqual(p.jobs.map((j) => j[1]).sort(), Object.keys(CLASSES).sort());
  assertCoversAllOnce(p, CLASSES);
});
