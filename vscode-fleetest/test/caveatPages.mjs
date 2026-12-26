// 利用者向けの文書から注意事項を数える関数。knownCaveatsIndex.test.mjs と frameworkCaveatsIndex.test.mjs が使う(数え方の説明は前者の先頭)。
import fs from "node:fs";
import path from "node:path";

/** GitHub の見出しのアンカー(小文字・文字/数字/結合文字/下線/空白/ハイフン以外を落とす・空白をハイフンに) */
export function slug(heading) {
  return heading.trim().toLowerCase().replace(/[^\p{L}\p{M}\p{N}\p{Pc} -]/gu, "").replace(/ /g, "-");
}

/** 1ページの注意事項を、属する節の見出し・アンカーと本文(箇条書きは続きの行まで・段落は空行まで・表は1行)の列で返す。コードブロックの中は見ない */
export function caveatItems(source, lang) {
  const notesHeading = lang === "ja" ? /^## 注意点\s*$/ : /^## Notes\s*$/;
  const marker = lang === "ja" ? "**現時点の制約**" : "**Current limitation**";
  const lines = source.replace(/```[\s\S]*?```/g, (block) => block.replace(/[^\n]/g, "")).split("\n");
  const items = [];
  let anchor = null;
  let title = "";
  const bulletText = (at) => {
    let end = at + 1;
    while (end < lines.length && (lines[end].trim() === "" || /^\s+\S/.test(lines[end]))) end++;
    return lines.slice(at, end).join("\n").trim();
  };
  const paragraphText = (at) => {
    if (/^- /.test(lines[at])) return bulletText(at);
    let end = at + 1;
    while (end < lines.length && lines[end].trim() !== "" && !/^\s*([-#|]|\d+\. )/.test(lines[end])) end++;
    return lines.slice(at, end).join("\n").trim();
  };
  let inNotes = false;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const heading = line.match(/^#{2,6}\s+(.+?)\s*$/);
    if (heading) {
      title = heading[1];
      anchor = slug(title);
      inNotes = notesHeading.test(line);
      continue;
    }
    if (inNotes) {
      if (/^- /.test(line)) items.push({ anchor, heading: title, text: bulletText(i) });
      continue;
    }
    const at = line.indexOf(marker);
    if (at < 0) continue;
    const rest = line.slice(at + marker.length).replace(/^\s*[:：]\s*/, "").trim();
    if (rest !== "") {
      items.push({ anchor, heading: title, text: paragraphText(i) });
      continue;
    }
    // 見出し語だけの行: 直後の箇条書きの項目ごとに1件(継続行・空行・消したコードブロックは読み飛ばす。段落か見出しで終わる)
    let found = 0;
    for (let j = i + 1; j < lines.length; j++) {
      const next = lines[j];
      if (/^- /.test(next)) {
        found++;
        items.push({ anchor, heading: title, text: bulletText(j) });
      } else if (next.trim() === "" || /^\s+\S/.test(next)) continue;
      else break;
    }
    if (found === 0) items.push({ anchor, heading: title, text: line });
  }
  return items;
}

/** 1ページの注意事項を、属する節のアンカーの列で返す(1件 = 1要素) */
export function caveatAnchors(source, lang) {
  return caveatItems(source, lang).map((item) => item.anchor);
}

/** 一覧の項目(「- [..](相対パス#アンカー)」)を、user-docs からのパス#アンカーの列で返す */
export function indexTargets(source, indexDir) {
  const targets = [];
  for (const line of source.split("\n")) {
    if (!/^- /.test(line)) continue;
    const link = line.match(/\]\(([^)\s#]+\.md)#([^)\s]+)\)/);
    if (!link) continue;
    targets.push(`${path.posix.normalize(path.posix.join(indexDir, link[1]))}#${decodeURIComponent(link[2])}`);
  }
  return targets;
}

export function walk(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(path.join(dir, entry.name)) : entry.name.endsWith(".md") ? [path.join(dir, entry.name)] : []);
}

export function counts(keys) {
  const map = new Map();
  for (const key of keys) map.set(key, (map.get(key) ?? 0) + 1);
  return map;
}
