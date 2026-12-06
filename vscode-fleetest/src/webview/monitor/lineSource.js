// 実行ログの行に、行を出したステップのソースの位置(runLaneModel.ts の LaneSource)と run の鍵(runKey)を持たせる。
// 実行ログビューのレーン(laneLog.js)と、グリッドビューの「実行ログ」タブの写し(gridLivePanel.js)で共用。
// 右クリックの「テストコードを表示」「テストセッションを開く」が使う(拡張は自分が受け取った位置・鍵だけ開く =
// runLaneModel.ts isKnownLaneSource / resolveLaneRun)

/** 行の要素に位置と run の鍵を付ける(無いものは付けない) */
export function setLineSource(lineEl, source, runKey) {
  if (source) {
    lineEl.dataset.sourceFile = source.file;
    lineEl.dataset.sourceLine = String(source.line);
  }
  if (runKey) {
    lineEl.dataset.runKey = runKey;
  }
}

/** 行の要素の位置。無ければ null */
export function lineSourceOf(lineEl) {
  const file = lineEl?.dataset?.sourceFile;
  const line = Number(lineEl?.dataset?.sourceLine);
  return file && Number.isInteger(line) && line > 0 ? { file, line } : null;
}

/** 行の要素の run の鍵。無ければ null */
export function lineRunKeyOf(lineEl) {
  return lineEl?.dataset?.runKey || null;
}

/** 右クリックで使う行の値: 右クリックした行に値があればそれ。無ければ(onlyClickedLine のときは行の外だけ)、右クリックした欄(containers = 出ているレーン。
 * 外側の要素でもよい)の最後の値のある行(= その欄でいちばん新しい行)。どの欄の中でもない(見出し・余白)ときは、
 * 値のある欄が1つだけならその欄から取り、2つ以上なら null(別のデバイスの run を開かない) */
// onlyClickedLine: 行の上の右クリックはその行の値だけ使う(無ければ null)。run は行ごとに別の run でありうる
// (リモート・鍵の無い run の行の後に手元の run が続く)ので、いちばん新しい run へ落とすと押した行と別の run を開く
function valueForContextMenu(target, containers, selector, read, onlyClickedLine = false) {
  const clicked = target instanceof Element ? target.closest('.lane-line') : null;
  const own = read(clicked);
  if (own) { return own; }
  if (clicked && onlyClickedLine) { return null; }
  const latestIn = (container) => {
    const lines = container.querySelectorAll(selector);
    return lines.length > 0 ? read(lines[lines.length - 1]) : null;
  };
  const inside = containers.find((container) => target instanceof Node && container.contains(target));
  if (inside) { return latestIn(inside); }
  const found = containers.map(latestIn).filter(Boolean);
  return found.length === 1 ? found[0] : null;
}

/** 「テストコードを表示」が開く位置 */
export function sourceForContextMenu(target, containers) {
  return valueForContextMenu(target, containers, '.lane-line[data-source-file]', lineSourceOf);
}

/** 「テストセッションを開く」が開く run の鍵 */
export function runKeyForContextMenu(target, containers) {
  return valueForContextMenu(target, containers, '.lane-line[data-run-key]', lineRunKeyOf, true);
}
