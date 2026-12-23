// docs/README.md(保守者向け文書の索引と書き方)の整合検証。壊れても黙る形を落とす:
//   ① 索引と docs/ 直下の文書が食い違う(索引から辿れない文書・存在しない文書を指す行)
//   ② 節の ID(`MN-72` 等)への参照に、定義する見出しが無い / 同じ ID の見出しが2つある
//   ③ 正典・規則が名指しするコードの名前が無い(改名・撤去の後の残り)
//   ④ 正典・規則が e2e.sh 系を「絞って回す」手順として案内する(フックが必ず断る)
// 接頭辞の一覧は docs/README.md「節の ID」の表が唯一の定義元で、ここでは持たない。

import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";

const ROOT = path.join(process.cwd(), "..");
const DOCS = path.join(ROOT, "docs");
const INDEX = readFileSync(path.join(DOCS, "README.md"), "utf8");

// 参照を探す範囲。TestProjects/(ユーザー資産)と生成物は見ない
const SCAN_ROOTS = ["CLAUDE.md", "AGENTS.md", ".claude/rules", "docs", "Sources", "Tests", "Scripts",
  "vscode-fleetest/src", "vscode-fleetest/test"];
const SCAN_EXT = /\.(md|swift|ts|mjs|js|py|sh|css)$/;
const SKIP_DIR = new Set(["node_modules", ".build", "Fixtures", "fixtures"]);

function walk(rel) {
  const full = path.join(ROOT, rel);
  let st;
  try { st = statSync(full); } catch { return []; }
  if (!st.isDirectory()) return SCAN_EXT.test(rel) ? [rel] : [];
  return readdirSync(full).filter((e) => !SKIP_DIR.has(e)).flatMap((e) => walk(path.join(rel, e)));
}

/** docs/ 直下と、分割先のサブフォルダ(user-docs と images 以外)の .md。docs/ からの相対パス。 */
function maintainerDocs(dir = DOCS) {
  const out = [];
  for (const e of readdirSync(dir)) {
    const full = path.join(dir, e);
    if (statSync(full).isDirectory()) {
      if (dir === DOCS && (e === "user-docs" || e === "images")) continue;
      out.push(...maintainerDocs(full));
    } else if (e.endsWith(".md") && !(dir === DOCS && e === "README.md")) {
      out.push(path.relative(DOCS, full).split(path.sep).join("/"));
    }
  }
  return out.sort();
}

export function prefixesFrom(index) {
  const section = index.split(/^### 節の ID$/m)[1] ?? "";
  return [...section.matchAll(/^\| `([A-Z]{2,3})` \|/gm)].map((m) => m[1]);
}

export function idDefinitions(text, prefixes) {
  const re = new RegExp(`^#{2,6} ((?:${prefixes.join("|")})-\\d+(?:\\.\\d+)*) `, "gm");
  return [...text.matchAll(re)].map((m) => m[1]);
}

export function idReferences(text, prefixes) {
  const re = new RegExp(`\\b((?:${prefixes.join("|")})-\\d+(?:\\.\\d+)*)\\b`, "g");
  return [...text.matchAll(re)].map((m) => m[1]);
}

// 番号 0 は規約の例示用に予約(docs/README.md「節の ID」)
export const isExampleId = (id) => /^[A-Z]{2,3}-0(?:\.|$)/.test(id);

test("docs/README.md の索引と docs/ の保守者向け文書が一致する", () => {
  const listed = [...INDEX.split(/^## 書き方$/m)[0].matchAll(/^\| \[[^\]]+\]\(([^)#]+)\) \|/gm)].map((m) => m[1]);
  assert.deepEqual([...new Set(listed)].sort(), maintainerDocs(),
    "docs/README.md の索引(「## 書き方」より前の表。1文書1行)と docs/ の保守者向け .md(user-docs・images 以外)が食い違う。+ は索引にだけある行(文書を作るか行を消す)・- は索引に無い文書(docs/README.md の該当する種別の表へ `| [名](パス) | 種別 | … |` の行を足す)");
});

test("接頭辞の表が読める", () => {
  const prefixes = prefixesFrom(INDEX);
  assert.ok(prefixes.includes("MN") && prefixes.length >= 5, `docs/README.md「### 節の ID」の表(接頭辞ごとの行)が読めない: ${prefixes}`);
  assert.equal(new Set(prefixes).size, prefixes.length, "docs/README.md「節の ID」の表で接頭辞が重複している(1接頭辞1行)");
});

test("節の ID は1回だけ定義され、参照された ID は全部定義がある", () => {
  const prefixes = prefixesFrom(INDEX);
  const defined = new Map();
  for (const doc of maintainerDocs()) {
    for (const id of idDefinitions(readFileSync(path.join(DOCS, doc), "utf8"), prefixes)) {
      defined.set(id, [...(defined.get(id) ?? []), doc]);
    }
  }
  const duplicated = [...defined].filter(([, docs]) => docs.length > 1).map(([id, docs]) => `${id}: ${docs.join(", ")}`);
  assert.deepEqual(duplicated, [], "同じ ID を定義する見出しが複数ある(片方を未使用の番号へ振り直し、参照も直す。接頭辞と番号の規約は docs/README.md「節の ID」)");

  const dangling = [];
  // このファイル自身は検出器の入力例を持つので走査しない
  const self = "vscode-fleetest/test/docsIndex.test.mjs";
  for (const file of SCAN_ROOTS.flatMap(walk).filter((f) => f !== self)) {
    for (const id of idReferences(readFileSync(path.join(ROOT, file), "utf8"), prefixes)) {
      if (!defined.has(id) && !isExampleId(id)) dangling.push(`${file}: ${id}`);
    }
  }
  assert.deepEqual([...new Set(dangling)], [], "定義の無い ID への参照(ファイル: ID)。定義の見出しは `## MN-n …` の形で docs/ の保守者向け文書に置く。消した節への参照なら参照側を書き直す(規約は docs/README.md「節の ID」)");
});

/** H1 の直後の冒頭の表の種別(無ければ null)。 */
export function headerKind(text) {
  const m = text.match(/^# [^\n]+\n\n\| 種別 \| 範囲 \| 読む場面 \| 扱わないこと \|\n\|---\|---\|---\|---\|\n\| ([^|]+?) \|/);
  return m ? m[1] : null;
}

/** 台帳の項目(`### <ID> …`)のうち、直下に状態と確認の行を持たないもの。 */
export function ledgerItemsMissingState(text) {
  const bad = [];
  for (const m of text.matchAll(/^### ([A-Z]{2,3}-\d+)[^\n]*\n([^\n]*)\n([^\n]*)/gm)) {
    const okState = /^- 状態: (推測|経路確定|再現済み|据え置き)$/.test(m[2]);
    const okSeen = /^- 確認: \S/.test(m[3]);
    if (!okState || !okSeen) bad.push(m[1]);
  }
  return bad;
}

export function issueAttributes(text) {
  return [...text.matchAll(/^### (OI-\d+)[^\n]*\n[^\n]*\n[^\n]*\n([^\n]*)/gm)]
    .map((m) => ({ id: m[1], values: m[2].match(/^- 属性: (.+)$/)?.[1].split("・") ?? [] }));
}

// 先頭の属性が「据え置き」の項目は open-issues-deferred.md(理由が「材料が無い」のものは open-issues-no-material.md)、木に材料なし・低頻度・環境側は open-issues-waiting.md に分けてある(大きさの上限)。
// 属性の表は open-issues.md にあり4つを数える
function openIssuesText() {
  return ["open-issues.md", "open-issues-waiting.md", "open-issues-deferred.md", "open-issues-no-material.md"].map((f) => readFileSync(path.join(DOCS, f), "utf8")).join("\n");
}

test("open-issues の項目は属性の次に運用と優先度の行を持つ", () => {
  const text = openIssuesText();
  const missing = [...text.matchAll(/^### (OI-\d+)[^\n]*\n[^\n]*\n[^\n]*\n[^\n]*\n([^\n]*)\n([^\n]*)/gm)]
    .filter((m) => !/^- 運用: \S/.test(m[2]) || !/^- 優先度: [高中低] — \S/.test(m[3])).map((m) => m[1]);
  assert.ok(text.match(/^### OI-\d+/gm).length > 0, "docs/open-issues.md の項目(`### OI-n …`)が読めない");
  assert.deepEqual(missing, [], "docs/open-issues.md の項目に `- 運用: …` / `- 優先度: 高|中|低 — 理由` の行が無い(属性の行の次に置く。書式は docs/README.md「台帳の項目」)");
});

// 費用は優先度の次の行(DR-268)。据え置きの台帳は棚卸しの前の項目を含むので open-issues.md と open-issues-waiting.md だけを見る
test("open-issues の項目は優先度の次に費用の行を持つ", () => {
  const text = ["open-issues.md", "open-issues-waiting.md"].map((f) => readFileSync(path.join(DOCS, f), "utf8")).join("\n");
  const missing = [...text.matchAll(/^### (OI-\d+)[^\n]*\n(?:[^\n]*\n){5}([^\n]*)/gm)]
    .filter((m) => !/^- 費用: [軽重] — \S/.test(m[2])).map((m) => m[1]);
  assert.ok(text.match(/^### OI-\d+/gm).length > 0, "docs/open-issues.md の項目(`### OI-n …`)が読めない");
  assert.deepEqual(missing, [], "docs/open-issues.md の項目に `- 費用: 軽|重 — 見込みの根拠` の行が無い(優先度の行の次に置く。DR-268)");
});

/**
 * 属性の表の行を [属性, 副属性, 件数, 項目] で返す。列は 属性 | 副属性 | 意味 | 件数 | 項目。
 * 副属性の行は副属性の値を数え、節は属性の列で見る(要測定・据え置きは副属性の行だけ)。項目の欄は空でもよい(その属性を持つ項目が無い行)。
 * 属性のセルが空の行は直前の行の属性を引き継ぐ(同じ属性の2行目から空にして見た目をつなぐ)。
 */
function attributeRows(text) {
  let last = null;
  return [...text.matchAll(/^\| ([^|]*?) *\| ([^|]*?) *\| [^|]+ \| (\d+) \| ([^|]*?) *\|$/gm)].map((m) => {
    last = m[1] || last;
    return [last, m[2], m[3], m[4]];
  });
}

test("open-issues の項目は表にある属性を持ち、一覧の件数と項目・置かれた節が属性と一致する", () => {
  const text = openIssuesText();
  const rows = attributeRows(text).map(([attribute, sub, count, listed]) => [attribute, sub || attribute, count, listed]);
  const allowed = new Set(rows.flatMap((row) => [row[0], row[1]]));
  assert.ok(allowed.size >= 5, `属性の表が読めない: ${[...allowed]}`);
  const issues = issueAttributes(text);
  const bad = issues.filter((i) => i.values.length === 0 || i.values.some((v) => !allowed.has(v))).map((i) => i.id);
  assert.deepEqual(bad, [], "docs/open-issues.md の項目の `- 属性: A・B` の行が無い、または冒頭の属性表に無い値がある(表へ行を足すか値を直す。docs/README.md「台帳の項目」)");
  for (const [sectionAttribute, attribute, count, listed] of rows) {
    const ids = issues.filter((i) => i.values.includes(attribute)).map((i) => i.id)
      .sort((p, q) => Number(p.slice(3)) - Number(q.slice(3)));
    assert.equal(ids.length, Number(count), `docs/open-issues.md の属性表の「${attribute}」の件数 ${count} が、その属性を持つ項目の数と違う(表の件数と項目欄を直す)`);
    assert.deepEqual(listed.trim() === "" ? [] : listed.trim().split("・"), ids,
      `docs/open-issues.md の属性表の「${attribute}」の項目欄が、その属性を持つ項目(番号順)と違う(項目を足す・消す・属性を変えたら表の欄も直す)`);
    const section = text.split(new RegExp(`^## ${sectionAttribute}$`, "m"))[1]?.split(/^## /m)[0] ?? "";
    const placed = issueAttributes(section).filter((i) => i.values[0] !== sectionAttribute).map((i) => i.id);
    assert.deepEqual(placed, [], `docs/open-issues.md の「## ${sectionAttribute}」の節に、先頭の属性が違う項目がある(項目を先頭の属性の節へ移す)`);
  }
});

// 要測定・据え置きは属性の表の副属性の列で分ける。項目は2番目の属性に副属性を1つだけ付け、節の中の同じ名前の小見出しの下に置く
for (const [attribute, headingPrefix] of [["要測定", "次の一手"], ["据え置き", "据え置きの理由"]]) {
  test(`${attribute}の項目は副属性を1つ持ち、同じ名前の小見出し(### ${headingPrefix}: …)の下に置かれる`, () => {
    const text = openIssuesText();
    const subs = attributeRows(text).filter(([a, sub]) => a === attribute && sub).map(([, sub]) => sub);
    assert.ok(subs.length >= 2, `属性の表から${attribute}の副属性の行が読めない: ${subs}`);
    const section = text.split(new RegExp(`^## ${attribute}$`, "m"))[1]?.split(/^## /m)[0] ?? "";
    const bad = [];
    for (const [i, part] of section.split(new RegExp(`^### ${headingPrefix}: `, "m")).entries()) {
      const heading = i === 0 ? null : part.split("\n")[0];
      for (const issue of issueAttributes(part)) {
        const own = issue.values.filter((v) => subs.includes(v));
        if (own.length !== 1 || issue.values[1] !== own[0] || own[0] !== heading) bad.push(`${issue.id}(小見出し ${heading}・属性 ${issue.values.join("・")})`);
      }
    }
    for (const issue of issueAttributes(text)) {
      if (issue.values.some((v) => subs.includes(v)) && issue.values[0] !== attribute) bad.push(`${issue.id}(先頭が${attribute}でない・属性 ${issue.values.join("・")})`);
    }
    assert.ok(issueAttributes(section).length > 0, `docs/open-issues*.md の「## ${attribute}」の項目が読めない`);
    assert.deepEqual(bad, [], `docs/open-issues*.md の${attribute}の項目は、2番目の属性に副属性を1つ付け、\`### ${headingPrefix}: <同じ名前>\` の小見出しの下に置く(docs/README.md「台帳の項目」)`);
  });
}

test("各文書の冒頭に規約の表があり、種別が索引と一致する", () => {
  const indexKinds = new Map([...INDEX.split(/^## 書き方$/m)[0]
    .matchAll(/^\| \[[^\]]+\]\(([^)#]+)\) \| ([^|]+?) \|/gm)].map((m) => [m[1], m[2]]));
  const mismatched = [];
  for (const doc of maintainerDocs()) {
    const kind = headerKind(readFileSync(path.join(DOCS, doc), "utf8"));
    if (kind !== indexKinds.get(doc)) mismatched.push(`${doc}: 冒頭=${kind} 索引=${indexKinds.get(doc)}`);
  }
  assert.deepEqual(mismatched, [], "文書の冒頭の表(| 種別 | 範囲 | 読む場面 | 扱わないこと |)が無い、または種別が docs/README.md の索引と違う。文書の冒頭か索引の行のどちらかを直す(docs/README.md「ファイルの冒頭」)");
});

test("台帳の項目は状態と確認の行を持つ", () => {
  const ledgers = [...INDEX.split(/^## 書き方$/m)[0].matchAll(/^\| \[[^\]]+\]\(([^)#]+)\) \| 台帳 \|/gm)].map((m) => m[1]);
  assert.ok(ledgers.includes("open-issues.md"), "docs/README.md の索引から種別「台帳」の行(open-issues.md)が読めない");
  const bad = ledgers.flatMap((doc) => ledgerItemsMissingState(readFileSync(path.join(DOCS, doc), "utf8")).map((id) => `${doc}: ${id}`));
  assert.deepEqual(bad, [], "台帳の項目の見出し直下に `- 状態: 推測|経路確定|再現済み|据え置き` と `- 確認: …` の2行が無い(文書: ID。docs/README.md「台帳の項目」)");
});

/** 文書名の無い `§N`(どの文書の節か grep で決まらない。docs/README.md「節の ID」)。 */
export function bareSectionRefs(text) {
  return [...text.matchAll(/§\s?\d/g)].length;
}

/** `## 目次` の行が本文の `##` 見出しを全部載せていなければ、欠けた見出しを返す。 */
export function tocMissing(text) {
  const body = text.replace(/```[\s\S]*?```/g, "");
  const toc = body.split(/^## 目次$/m)[1]?.split(/^## /m)[0] ?? "";
  return [...body.matchAll(/^## (.+)$/gm)].map((m) => m[1])
    .filter((h) => h !== "目次" && !toc.includes(h.split(" ")[0].match(/^[A-Z]{2,3}-/) ? h.split(" ")[0] : h));
}

test("文書名の無い §N を書かない(ID で参照する)", () => {
  const roots = [...SCAN_ROOTS, ".claude/skills", "Runner", "InAppBridge", "AndroidRunner", "Package.swift"];
  const self = "vscode-fleetest/test/docsIndex.test.mjs";
  const hits = roots.flatMap(walk)
    .filter((f) => f !== self && !f.startsWith("docs/user-docs/"))
    .filter((f) => bareSectionRefs(readFileSync(path.join(ROOT, f), "utf8")) > 0);
  assert.deepEqual(hits, [], "文書名の無い §N が残っているファイル。節の ID(`MN-72` 等。表は docs/README.md「節の ID」)へ書き換える。ID の無い節なら見出しへ ID を付ける");
});

test("文書は 1600 行以内で、1000 行を超えるものは目次を持つ", () => {
  const bad = [];
  for (const doc of maintainerDocs()) {
    const text = readFileSync(path.join(DOCS, doc), "utf8");
    const n = text.split("\n").length;
    if (n > 1600) bad.push(`${doc}: ${n} 行(分割する)`);
    else if (n > 1000 && tocMissing(text).length) bad.push(`${doc}: 目次に無い見出し ${tocMissing(text).slice(0, 3).join(" / ")}`);
  }
  assert.deepEqual(bad, [], "保守者向け文書は 1600 行以内(超えたらサブフォルダへ分割しフォルダの README に目次を置く)・1000 行超は `## 目次` に全 `##` 見出しを載せる(docs/README.md「大きさ」)");
});

test("分割したフォルダの README はフォルダ内の全 ## ID を載せる", () => {
  const prefixes = prefixesFrom(INDEX);
  const folders = [...new Set(maintainerDocs().filter((d) => d.includes("/")).map((d) => d.split("/")[0]))];
  assert.ok(folders.includes("maintainer-notes"), `分割したフォルダが読めない: ${folders}`);
  const missing = [];
  for (const folder of folders) {
    const readme = readFileSync(path.join(DOCS, folder, "README.md"), "utf8");
    for (const doc of maintainerDocs().filter((d) => d.startsWith(`${folder}/`) && !d.endsWith("/README.md"))) {
      const text = readFileSync(path.join(DOCS, doc), "utf8");
      for (const m of text.matchAll(new RegExp(`^## ((?:${prefixes.join("|")})-[\\d.]+) `, "gm"))) {
        if (!new RegExp(`^- ${m[1].replace(/\./g, "\\.")} `, "m").test(readme)) missing.push(`${folder}/README.md: ${m[1]}`);
      }
    }
  }
  assert.deepEqual(missing, [], "分割フォルダの README.md に、フォルダ内の `## <ID> …` 見出しの目次行 `- <ID> …` が無い。ID ごとに1行足す(docs/README.md「大きさ」)");
});

/** 制約の節(`### `)のうち、冒頭の数行に `確認環境` の行を持たないもの(docs/README.md「正典と記録」の手順の書き方)。 */
export function constraintsMissingEnv(text) {
  const body = text.replace(/```[\s\S]*?```/g, "");
  const lines = body.split("\n");
  const missing = [];
  lines.forEach((l, i) => {
    if (!l.startsWith("### ")) return;
    if (!lines.slice(i + 1, i + 4).some((x) => x.startsWith("確認環境"))) missing.push(l.slice(4, 60));
  });
  return missing;
}

test("制約と回避の各節は確認環境の行を持つ", () => {
  const text = readFileSync(path.join(DOCS, "verification/constraints.md"), "utf8");
  assert.ok((text.match(/^### /gm) ?? []).length >= 5, "docs/verification/constraints.md の制約の節(`### `)が読めない");
  assert.deepEqual(constraintsMissingEnv(text), [], "docs/verification/constraints.md の制約の節の冒頭3行以内に `確認環境: …` の行が無い(OS・Xcode 等の版を書く。版を上げたとき見直す対象を選べない。docs/README.md「正典と記録」)");
  assert.deepEqual(constraintsMissingEnv("### A\n\n確認環境: 未記録\n### B\n本文\n"), ["B"]);
});

// ── 正典・規則が名指しするコードの名前 ──
// 改名・撤去の後に古い名前が正典に残る型を落とす。記録(種別「記録」)は過去の名前を持ってよいので見ない。
// 照合先は git 管理下のコード本文とファイル名(docs・TestProjects・reports・*.md は除く。このファイル自身も除く =
// 下の許可表が照合先に入ると素通しになる)。

/** コード外の名前(OS・外部製品・Shirates 側・経緯の文脈・書式の例)。理由ごとに並べる。 */
const EXTERNAL_CODE_NAMES = new Set([
  // OS・Apple の非公開実装・設定キー
  "ApplicationFirewall", "BootSessionIdentifier", "DiagnosticCollectionPolicy", "GenerativeExperiencesSafetyInferenceProvider",
  "JavaVirtualMachines", "MobileAsset", "ModuleCache", "RemoteVideoEncoder", "SwiftTestingInteropRecordHandler",
  "TextRecognition", "TodayFeedConfigDecoder", "V11E2EPipeline", "H14D", "ModelAssetsCache",
  "SimMetalHost", "PowerManagerInternal",
  // sshd_config のキー
  "PasswordAuthentication", "PermitRootLogin", "PermitUserEnvironment", "StrictHostKeyChecking",
  // UI フレームワーク・エージェントの名前
  "FlingBehavior", "ReactEditText", "AskUserQuestion", "AccessibilityNodeInfoCompat",
  // 他のテストツールの名前(DR の理由に挙げた慣例)
  "BeforeSuite",
  // Shirates 側の名前(shirates-parity.md の対応表)
  "InScanResults", "TestElement.swipeTo",
  // 撤去済みと明記した文脈・監査の回の記録(当時の名前)
  "FastInput", "MonitorLease", "LocalConfig.currentMachineName",
  // 書式の例(`FlowStep.defaultXxx` = 既定値の置き場の型)
  "FlowStep.defaultXxx",
]);

/** backtick 内の CamelCase の名前(と `型.メンバ`)のうち、照合先に無いもの。 */
export function unknownCodeNames(text, corpus, allow = new Set()) {
  const missing = new Set();
  for (const m of text.matchAll(/`([^`\n]+)`/g)) {
    for (const [, type, member] of m[1].matchAll(/\b([A-Z][a-z0-9]+(?:[A-Z][A-Za-z0-9]*)+)(?:\.([a-z][A-Za-z0-9]+))?/g)) {
      if (!corpus.has(type)) { if (!allow.has(type)) missing.add(type); }
      else if (member && !corpus.has(member) && !allow.has(`${type}.${member}`)) missing.add(`${type}.${member}`);
    }
  }
  return [...missing];
}

function codeCorpus() {
  const self = "vscode-fleetest/test/docsIndex.test.mjs";
  const files = execFileSync("git", ["ls-files"], { cwd: ROOT, encoding: "utf8" }).split("\n")
    .filter((f) => f && f !== self && !/^(docs|TestProjects|reports)\//.test(f) && !f.endsWith(".md")
      && !/\.(png|jpe?g|gif|mp4|mov|apk|zip|ttf|otf|ico|icns|car|a|dylib|jar)$/i.test(f));
  return identifiersOf(files.join("\n") + "\n"
    + files.map((f) => { try { return readFileSync(path.join(ROOT, f), "utf8"); } catch { return ""; } }).join("\n"));
}

/** 本文中の識別子の照合口。完全一致が無ければ識別子の一部としても探す(docs は `*RightEdge` のように
 *  名前の一部を書く)。本文全体の部分一致にしないのは速さのため(識別子の一覧だけを走査する)。 */
export function identifiersOf(text) {
  const ids = new Set(text.match(/[A-Za-z_][A-Za-z0-9_]*/g) ?? []);
  const joined = [...ids].join("\n");
  return { has: (name) => ids.has(name) || joined.includes(name) };
}

/** 正典・手順・台帳・索引の docs と、CLAUDE.md・AGENTS.md・規則ファイル(リポジトリ直下からの相対パス)。 */
function canonicalTexts() {
  const kinds = new Map([...INDEX.split(/^## 書き方$/m)[0]
    .matchAll(/^\| \[[^\]]+\]\(([^)#]+)\) \| ([^|]+?) \|/gm)].map((m) => [m[1], m[2]]));
  const docs = ["README.md", ...maintainerDocs()].filter((d) => kinds.get(d) !== "記録" && !d.startsWith("maintainer-notes/"))
    .map((d) => `docs/${d}`);
  return ["CLAUDE.md", "AGENTS.md", ...walk(".claude/rules"), ...docs];
}

test("正典と規則が名指しするコードの名前は実在する", () => {
  const corpus = codeCorpus();
  assert.ok(corpus.has("StepExecutor") && corpus.has("ScenarioSandbox"), "コードの照合先(git ls-files の本文)が読めない。git 管理下で実行しているか確かめる");
  const files = canonicalTexts();
  assert.ok(files.includes("docs/design/profiles.md") && files.includes(".claude/rules/remote.md")
    && !files.includes("docs/remote-runner/records.md"), `正典・規則の対象文書の選び方が崩れている(索引の種別「記録」を除く): ${files.length} 件`);
  const bad = files.flatMap((f) => unknownCodeNames(readFileSync(path.join(ROOT, f), "utf8"), corpus, EXTERNAL_CODE_NAMES)
    .map((n) => `${f}: ${n}`));
  assert.deepEqual(bad, [], "正典・規則が backtick で名指しするコードの名前が Sources 等に無い(ファイル: 名前)。改名・撤去の後の残りなので文書側を新しい名前へ直す。OS・外部製品・Shirates 側の名前なら、このファイルの EXTERNAL_CODE_NAMES へ理由の区分つきで足す");
});

// ── 絞った e2e.sh の案内 ──
// e2e.sh / e2ex.sh / e2ey.sh は SUT・OS・モードで絞ってもスイート全体を回し、Scripts/test-scope-guard.py が
// 引数に関係なく断る。正典・規則が「絞って回す」手順として案内すると、その手順は必ず止まる(2026-10-25 に
// CLAUDE.md・android.md・operations.md で見つかった)。絞った確認は `fleetest run --scenario`。
// 通すのは、置き場・モードの指定(全体のまま)と、全実施・実測・実例の文脈の行だけ。

/** 絞り込みの引数を付けた e2e 系スクリプトを、全実施・実測の文脈なしに案内している行。 */
export function narrowedSuiteAdvice(text) {
  const SUITE_WIDE = new Set(["--local", "--align", "--on", "--performance", "--negative", "--retrain-classifiers", "--record"]);
  const CONTEXT = /FT_FULL_TEST=1|全実施|実測|実例|再現|赤|20\d\d-\d\d-\d\d/;
  return text.split("\n").filter((line) => {
    if (CONTEXT.test(line)) return false;
    return [...line.matchAll(/e2e[xy]?\.sh((?:\s+(?:--[\w<>-]+|[A-Z][\w]*))+)/g)]
      .some((m) => m[1].trim().split(/\s+/).some((a) => a.startsWith("--") && !SUITE_WIDE.has(a)));
  });
}

test("正典と規則は e2e.sh 系を絞って回す手順として案内しない", () => {
  const bad = canonicalTexts().flatMap((f) => narrowedSuiteAdvice(readFileSync(path.join(ROOT, f), "utf8"))
    .map((l) => `${f}: ${l.trim().slice(0, 100)}`));
  assert.deepEqual(bad, [], "絞った確認は `fleetest run --project <P> --profile <prof> --scenario <クラス>` で書く(全実施の文脈なら FT_FULL_TEST=1 を添える)");
});

test("名前と絞り込みの検出器は両方向に拾う", () => {
  const corpus = identifiersOf("struct ScenarioSandbox { static let commonRules = [] }; let iosFastInput = 1");
  assert.deepEqual(unknownCodeNames("`ScenarioSandbox.baseRules` と `DockerBackend` と `ScenarioSandbox.commonRules` と `*FastInput`", corpus),
    ["ScenarioSandbox.baseRules", "DockerBackend"]);
  assert.deepEqual(unknownCodeNames("`DockerBackend`", corpus, new Set(["DockerBackend"])), []);
  assert.deepEqual(narrowedSuiteAdvice("触ったら `Scripts/e2e.sh --cmp --android` を回す\n`Scripts/e2e.sh --local` で回す\n"
    + "実測(`Scripts/e2e.sh --ios`)\nFT_FULL_TEST=1 Scripts/e2ey.sh --flutter\n`e2ex.sh --on M1Ultra`"),
    ["触ったら `Scripts/e2e.sh --cmp --android` を回す"]);
});

test("§ と目次の検出器は形の崩れを拾う", () => {
  assert.equal(bareSectionRefs("MN-72 と §3.1 と §メモ"), 1);
  assert.deepEqual(tocMissing("# T\n\n## 目次\n\n- MN-1 a\n\n## MN-1 a\n## MN-2 b\n"), ["MN-2 b"]);
  assert.deepEqual(tocMissing("# T\n\n## 目次\n\n- 見出し\n\n## 見出し\n"), []);
});

test("冒頭の表と台帳の検出器は形の崩れを拾う", () => {
  const head = "# T\n\n| 種別 | 範囲 | 読む場面 | 扱わないこと |\n|---|---|---|---|\n| 記録 | a | b | c |\n";
  assert.equal(headerKind(head), "記録");
  assert.equal(headerKind("# T\n\n本文\n"), null);
  assert.deepEqual(ledgerItemsMissingState("### OI-1 a\n- 状態: 推測\n- 確認: c87b8c8f(2026-10-07)\n"), []);
  assert.deepEqual(ledgerItemsMissingState("### OI-2 b\n- 状態: たぶん\n- 確認: x\n### OI-3 c\n本文\n"), ["OI-2", "OI-3"]);
});

test("検出器は定義・参照・重複を拾う(常に空を返す形を落とす)", () => {
  const p = ["MN", "DS"];
  assert.deepEqual(idDefinitions("## MN-7 見出し\n### DS-1.2 別\n## MN-8\n", p), ["MN-7", "DS-1.2"]);
  assert.deepEqual(idReferences("→ MN-7(x)と DS-1.2、XMN-9 は別", p), ["MN-7", "DS-1.2"]);
  assert.deepEqual(prefixesFrom("### 節の ID\n\n| `MN` | a |\n| `DS` | b |\n"), ["MN", "DS"]);
  assert.ok(isExampleId("MN-0") && isExampleId("DS-0.1") && !isExampleId("MN-07") && !isExampleId("MN-10"));
});
