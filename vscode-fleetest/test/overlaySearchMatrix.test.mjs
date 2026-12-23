// 前面の覆いと探索の払いの形の表(docs/verification/overlay-search.md)が穴を持たないか。覆いの関所は1つの OS・1つの向きで直して閉じると
// 別の形を取りこぼす(経緯は表の文書)ので、形の行・OS の列を固定し、各欄が実在する証拠(再生ケース・シナリオ)か台帳の項目か
// 「未確認」のどれかであることを落とす
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const doc = path.join(repo, "docs/verification/overlay-search.md");

/** 表が持つべき行(覆いの形 × 向き)。形を足したら両方を足す */
export const requiredShapes = ["アプリのダイアログ", "背面を操作できる半分のシート", "暗幕つきのモーダルのシート", "メニュー・ポップアップ"];
export const requiredOrientations = ["縦", "横"];
export const requiredColumns = ["iOS", "Android"];

/** 表の行を { shape, orientation, cells: { 列名: 値 } } で返す */
export function matrixRows(source) {
  const lines = source.split("\n").filter((l) => l.startsWith("|"));
  const headerAt = lines.findIndex((l) => /^\|\s*覆いの形\s*\|/.test(l));
  if (headerAt < 0) return { columns: [], rows: [] };
  const split = (l) => l.split("|").slice(1, -1).map((c) => c.trim());
  const header = split(lines[headerAt]);
  const columns = header.slice(2);
  const rows = lines.slice(headerAt + 2).map(split).map((c) => ({
    shape: c[0], orientation: c[1], cells: Object.fromEntries(columns.map((name, i) => [name, c[i + 2] ?? ""])),
  }));
  return { columns, rows };
}

function replayIDs() {
  const dir = path.join(repo, "Scripts/replay-cases");
  return new Set(fs.readdirSync(dir).filter((f) => f.endsWith(".json"))
    .map((f) => JSON.parse(fs.readFileSync(path.join(dir, f), "utf8")).id));
}

function ledgerIDs() {
  const text = ["docs/open-issues.md", "docs/open-issues-waiting.md", "docs/open-issues-deferred.md", "docs/open-issues-no-material.md"].map((f) => fs.readFileSync(path.join(repo, f), "utf8")).join("\n");
  return new Set([...text.matchAll(/^### (OI-\d+)\b/gm)].map((m) => m[1]));
}

/** 1つの欄の誤り(空なら []) */
export function cellProblems(value, { replay, ledger, exists }) {
  if (!value) return ["空欄(未確認なら「未確認」と書く)"];
  if (value === "未確認") return [];
  const problems = [];
  // 区切りの「・」は次の参照の頭の前だけ(パスの中の「・」で切らない)。末尾の括弧書き(全角・半角)はモードの注記
  for (const raw of value.split(/・(?=(?:replay:|e2e:|OI-))/)) {
    const item = raw.replace(/[(（][^()（）]*[)）]$/, "").trim();
    let m;
    if ((m = item.match(/^replay:(\S+)$/))) { if (!replay.has(m[1])) problems.push(`再生ケース ${m[1]} が Scripts/replay-cases に無い`); }
    else if ((m = item.match(/^e2e:(\S+)$/))) { if (!exists(m[1])) problems.push(`シナリオ ${m[1]} が無い`); }
    else if (/^OI-\d+$/.test(item)) { if (!ledger.has(item)) problems.push(`${item} が台帳に無い(直したなら証拠を書く・消したなら未確認へ)`); }
    else problems.push(`読めない値「${item}」(replay: / e2e: / OI-n / 未確認)`);
  }
  return problems;
}

test("覆いと探索の表は全部の形 × 向き × OS を持ち、各欄が実在する証拠か台帳の項目か「未確認」", () => {
  const { columns, rows } = matrixRows(fs.readFileSync(doc, "utf8"));
  assert.deepEqual(columns, requiredColumns, "列は OS ごと");
  const keys = rows.map((r) => `${r.shape}/${r.orientation}`);
  const expected = requiredShapes.flatMap((s) => requiredOrientations.map((o) => `${s}/${o}`));
  assert.deepEqual([...keys].sort(), [...expected].sort(), "形 × 向きの行が過不足なく1つずつ");
  const context = { replay: replayIDs(), ledger: ledgerIDs(), exists: (p) => fs.existsSync(path.join(repo, p)) };
  const problems = rows.flatMap((r) => columns.flatMap((c) => cellProblems(r.cells[c], context).map((p) => `${r.shape}/${r.orientation}/${c}: ${p}`)));
  assert.deepEqual(problems, []);
});

test("欄の検査は空欄・実在しない参照・読めない値を落とす(素通しの検査でない)", () => {
  const context = { replay: new Set(["oi565"]), ledger: new Set(["OI-58"]), exists: (p) => p === "a.swift" };
  assert.deepEqual(cellProblems("replay:oi565・e2e:a.swift(inapp-boost)・OI-58", context), []);
  assert.deepEqual(cellProblems("replay:oi565(Android)・e2e:a・b.swift", { ...context, exists: (p) => p === "a・b.swift" }), [], "全角の括弧・パスの中の「・」");
  assert.deepEqual(cellProblems("未確認", context), []);
  assert.equal(cellProblems("", context).length, 1);
  assert.equal(cellProblems("replay:nope", context).length, 1);
  assert.equal(cellProblems("e2e:b.swift", context).length, 1);
  assert.equal(cellProblems(["OI", "999999"].join("-"), context).length, 1);
  assert.equal(cellProblems("済み", context).length, 1);
});
