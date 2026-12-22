// CLAUDE.md の領域固有の規律は `.claude/rules/<領域>.md`(パス限定の規則)にある
// (MN-52)。壊れても**黙る**形が2つあるので、ここで落とす:
//   ① CLAUDE.md の索引と実際の規則ファイルが食い違う(索引から辿れない規則・存在しない規則を指す索引)
//   ② 規則の `paths:` が実在のファイルに1つも当たらない —— Claude Code は書き誤ったパターンを
//      黙って無視するので、ファイルの改名でその規則が二度と読み込まれなくなっても誰も気づかない
// あわせて、AGENTS.md(Codex など向けの入口)が規則の本文を持たず CLAUDE.md へ誘導することを見る。

import assert from "node:assert/strict";
import { globSync, readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";

const ROOT = path.join(process.cwd(), "..");
const RULES = path.join(ROOT, ".claude/rules");
const ruleFiles = readdirSync(RULES).filter((f) => f.endsWith(".md")).sort();

function paths(file) {
  const text = readFileSync(path.join(RULES, file), "utf8");
  const fm = text.match(/^---\n([\s\S]*?)\n---\n/);
  assert.ok(fm, `${file} に frontmatter が無い`);
  return [...fm[1].matchAll(/^\s*-\s*"([^"]+)"/gm)].map((m) => m[1]);
}

test("CLAUDE.md の索引と .claude/rules/ の規則ファイルが一致する", () => {
  const claude = readFileSync(path.join(ROOT, "CLAUDE.md"), "utf8");
  const indexed = [...claude.matchAll(/^\| `([a-z0-9-]+\.md)` \|/gm)].map((m) => m[1]);
  assert.deepEqual([...indexed].sort(), ruleFiles, "索引の表(1規則1行)と規則ファイルが食い違う");
});

// 規則を分けた・改名したときの直し漏れ。`.claude/rules/<名>.md` は規則として、「(executor.md)」のような裸の名前は
// 文書(docs・スキル・Bench・SUT の docs)のどれかの名前としてディスク上に実在すること。小文字始まりの名前だけ見る(中身が別の規則へ移っただけの古い名指しは検出できない)
test("CLAUDE.md と規則ファイルが名指す .md は実在する", () => {
  const known = new Set(["docs/**/*.md", ".claude/**/*.md", "Bench/**/*.md", "*/docs/**/*.md"]
    .flatMap((p) => globSync(p, { cwd: ROOT })).map((f) => path.basename(f)));
  const missing = [];
  for (const file of ["CLAUDE.md", ...ruleFiles.map((f) => `.claude/rules/${f}`)]) {
    const text = readFileSync(path.join(ROOT, file), "utf8").replace(/^---\n[\s\S]*?\n---\n/, "");
    for (const [, name] of text.matchAll(/\.claude\/rules\/([a-z0-9-]+\.md)/g)) {
      if (!ruleFiles.includes(name)) missing.push(`${file}: .claude/rules/${name}`);
    }
    for (const [, name] of text.matchAll(/(?<![\w>)-])([a-z][a-z0-9_-]*\.md)/g)) {
      if (!known.has(name)) missing.push(`${file}: ${name}`);
    }
  }
  assert.deepEqual(missing, []);
});

test("規則ファイルの paths: は全部、実在のファイルに当たる(書き誤りは黙って無視されるため)", () => {
  const dead = [];
  for (const file of ruleFiles) {
    const list = paths(file);
    assert.ok(list.length > 0, `${file} に paths: が無い(全セッションで常に読み込まれてしまう)`);
    for (const pattern of list) {
      if (globSync(pattern, { cwd: ROOT }).length === 0) dead.push(`${file}: ${pattern}`);
    }
  }
  assert.deepEqual(dead, [], "実在のファイルに当たらないパターン(改名なら新しい名前へ直す)");
});

test("AGENTS.md は規則の本文を持たず、CLAUDE.md と規則ファイルへ誘導する", () => {
  const agents = readFileSync(path.join(ROOT, "AGENTS.md"), "utf8");
  assert.ok(agents.includes("CLAUDE.md"));
  assert.ok(agents.includes(".claude/rules/"));
  // 本文を写し始めたら膨らむ(規則は CLAUDE.md と規則ファイルの側にだけ置く)
  assert.ok(Buffer.byteLength(agents) < 4096, `AGENTS.md が ${Buffer.byteLength(agents)} バイトある`);
});

// CLAUDE.md は全セッション・全サブエージェントが毎回読む(MN-52。文章だけの「肥大させない」では 151KB まで膨らんだ)。
// 上限はラチェット: 超えたら領域の規則を .claude/rules/ へ移して収める・減ったら上限を下げる。数字を上げて通さない。
const CLAUDE_MD_MAX_BYTES = 45_000;

test("CLAUDE.md は上限のバイト数を超えない(超えたら領域の規則を .claude/rules/ へ移す)", () => {
  const bytes = Buffer.byteLength(readFileSync(path.join(ROOT, "CLAUDE.md"), "utf8"));
  assert.ok(bytes <= CLAUDE_MD_MAX_BYTES, `CLAUDE.md が ${bytes} バイトある(上限 ${CLAUDE_MD_MAX_BYTES})`);
});
