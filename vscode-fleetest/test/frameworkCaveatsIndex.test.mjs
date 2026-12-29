// フレームワーク別の注意事項(docs/user-docs/reference/writing/framework_caveats*.md)が、元の文書とずれていないか。
// 「注意事項」の節: 元の文書の注意事項(数え方は knownCaveatsIndex.test.mjs)のうち、本文か節の見出しにそのフレームワーク名が出るものを、節ごとに同じ件数だけ指す。
// 「部品の書き方」の節: 選んで載せているので件数は見ず、リンク先の節の実在だけを見る。
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { caveatItems, counts, indexTargets, slug, walk } from "./caveatPages.mjs";

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const userDocs = path.join(repo, "docs/user-docs");
const pageRel = { ja: "reference/writing/framework_caveats_ja.md", en: "reference/writing/framework_caveats.md" };
const indexPages = /^reference\/writing\/(known|framework)_caveats(_ja)?\.md$/;

/** ページの ## の見出しの順。pattern は元の文書の本文(英日共通)に出る名前 */
const frameworks = [
  { name: "Compose", pattern: /Compose|\bCMP\b|Material ?3/ },
  { name: "Flutter", pattern: /Flutter/ },
  { name: "React Native", pattern: /React Native|\bRN\b/ },
  { name: "SwiftUI", pattern: /SwiftUI|UIKit/ },
  {
    name: "Android",
    pattern: /Android ?(\(View\)| の View| Views?\b)|\bView[・ ]|\bView か|View\((View\/)?XML\)|RecyclerView|EditText|\bViews\b|\bView (and|or)|MaterialAuto|SearchView|TextInputLayout/,
  },
  { name: "WebView", pattern: /[Ww]eb ?[Vv]iew|Chrome|Safari|ブラウザ|[Bb]rowser/ },
];

/** 名前は出るが、そのフレームワークに固有でない注意事項(理由つき)。1行 = ちょうど1件(固有の注意事項まで黙って外さない) */
const anyFramework = /UI フレームワークを問わず|whatever the UI framework/;
const notSpecific = [
  { framework: "Compose", page: "commands/clear_input", text: anyFramework },
  { framework: "Flutter", page: "commands/clear_input", text: anyFramework },
  { framework: "Compose", page: "commands/type", text: anyFramework },
  { framework: "Flutter", page: "commands/type", text: anyFramework },
  // ツールが報告の違いを吸収するので、書き方は変わらない
  { framework: "React Native", page: "commands/state_assertion", text: /checkbox, checked/ },
  // 注記の一覧の説明で、SwiftUI / UIKit の書き方は変わらない(注記が付かないことが多い Compose・Flutter だけに載せている)
  { framework: "SwiftUI", page: "commands/navigation", text: /back-closed-layer/ },
  // 括弧の例外(ページ上の欄では失敗しない)で名前が出るだけ
  { framework: "WebView", page: "writing/ui_component_patterns", text: /ACTION_SET_TEXT/ },
];

/** ページを ## ごとに { heading, caveats, components }(どちらもリンク先の列)へ分ける */
export function sections(source, pageDir) {
  return source.split(/^(?=## )/m).slice(1).map((part) => {
    const [caveats = "", components = ""] = part.split(/^(?=### )/m).slice(1).filter((sub) => !/^### Link\s*$/m.test(sub));
    return {
      heading: part.match(/^## (.+)$/m)[1],
      caveats: indexTargets(caveats, pageDir),
      components: indexTargets(components, pageDir),
    };
  });
}

/** 注意事項(caveatItems の1件)の見出しか本文に名前が出るフレームワーク */
function mentioned({ heading, text }) {
  return frameworks.filter(({ pattern }) => pattern.test(`${heading}\n${text}`)).map(({ name }) => name);
}

function read(lang) {
  const source = fs.readFileSync(path.join(userDocs, pageRel[lang]), "utf8");
  return sections(source, path.posix.dirname(pageRel[lang]));
}

function headingSlugs(rel) {
  const source = fs.readFileSync(path.join(userDocs, rel), "utf8").replace(/```[\s\S]*?```/g, "");
  return [...source.matchAll(/^#{2,6}\s+(.+?)\s*$/gm)].map((m) => slug(m[1]));
}

for (const lang of ["ja", "en"]) {
  test(`フレームワーク別の注意事項(${lang})が、名前の出る注意事項を節ごとに同じ件数だけ指す`, () => {
    const expected = new Map(frameworks.map((f) => [f.name, []]));
    const used = new Map(notSpecific.map((e) => [e, 0]));
    for (const file of walk(userDocs)) {
      const rel = path.relative(userDocs, file).split(path.sep).join("/");
      if (indexPages.test(rel) || rel.endsWith("_ja.md") !== (lang === "ja")) continue;
      for (const item of caveatItems(fs.readFileSync(file, "utf8"), lang)) {
        for (const name of mentioned(item)) {
          const skip = notSpecific.find((e) => e.framework === name && rel.replace(/(_ja)?\.md$/, "") === `reference/${e.page}` && e.text.test(item.text));
          if (skip) used.set(skip, used.get(skip) + 1);
          else expected.get(name).push(`${rel}#${item.anchor}`);
        }
      }
    }
    const actual = read(lang);
    assert.equal(actual.length, frameworks.length, "フレームワークの節の数が合わない");
    const problems = [];
    frameworks.forEach(({ name }, i) => {
      assert.ok(actual[i].heading.includes(name), `${i + 1} 番目の節が ${name} でない: ${actual[i].heading}`);
      assert.ok(expected.get(name).length > 0, `${name} の注意事項を1件も数えていない(走査が文書に届いていない)`);
      const want = counts(expected.get(name));
      const got = counts(actual[i].caveats);
      for (const key of new Set([...want.keys(), ...got.keys()])) {
        const [w, g] = [want.get(key) ?? 0, got.get(key) ?? 0];
        if (w !== g) problems.push(`${name}: ${key}: 元の文書 ${w} 件・この一覧 ${g} 件`);
      }
    });
    for (const [e, n] of used) if (n !== 1) problems.push(`notSpecific の ${e.framework} / ${e.page} に当たる注意事項が ${n} 件(ちょうど1件にする)`);
    assert.deepEqual(problems, [], `フレームワーク名の出る注意事項を足した・消したら ${pageRel[lang]} も直す(固有でなければ notSpecific へ):\n${problems.join("\n")}`);
  });
}

test("リンク先の節が実在し、英日で同じ節を同じ順に指す", () => {
  const position = {};
  for (const lang of ["ja", "en"]) {
    position[lang] = read(lang).map(({ caveats, components }) => [caveats, components].map((targets) => targets.map((target) => {
      const [rel, anchor] = target.split("#");
      const at = headingSlugs(rel).indexOf(anchor);
      assert.ok(at >= 0, `${pageRel[lang]}: リンク先の節が無い: ${target}`);
      // コマンドのページは節の並びが英日で同じ(userDocsIntegrity)。部品のページも見出しは同じ順
      return `${rel.replace(/(_ja)?\.md$/, "")}#${at}`;
    })));
  }
  assert.deepEqual(position.ja, position.en);
  assert.ok(position.ja.flat(2).length > 100, "リンクを数えられていない");
});

test("節の分け方: 注意事項と部品の書き方を分け、Link の節は数えない", () => {
  const source = "# T\n前置き\n\n## A\n\n### A の注意事項\n- [x](../a.md#p)\n\n### A の部品\n- [y](b.md#q) — z\n\n## B\n\n### B の注意事項\n- [z](b.md#r)\n\n### Link\n- [index](../i.md)\n";
  assert.deepEqual(sections(source, "r/w"), [
    { heading: "A", caveats: ["r/a.md#p"], components: ["r/w/b.md#q"] },
    { heading: "B", caveats: ["r/w/b.md#r"], components: [] },
  ]);
});

test("本文の切り出し: 節の外の箇条書きは続きの行まで・表は1行・見出しも返す", () => {
  const source = "# T\n## Flutter の部品\n- **現時点の制約**: あ\n  続き\n- 別の項目\n\n| A | **現時点の制約**: 表 |\n| B | 次の行 |\n";
  assert.deepEqual(caveatItems(source, "ja"), [
    { anchor: "flutter-の部品", heading: "Flutter の部品", text: "- **現時点の制約**: あ\n  続き" },
    { anchor: "flutter-の部品", heading: "Flutter の部品", text: "| A | **現時点の制約**: 表 |" },
  ]);
});

test("名前の判定: 見出しだけに出る名前も拾う", () => {
  assert.deepEqual(mentioned({ heading: "Flutter の部品", text: "- 押せないことがある" }), ["Flutter"]);
  assert.deepEqual(mentioned({ heading: "注意点", text: "- RN と CMP で確認" }), ["Compose", "React Native"]);
  assert.deepEqual(mentioned({ heading: "注意点", text: "- 名前なし" }), []);
});
