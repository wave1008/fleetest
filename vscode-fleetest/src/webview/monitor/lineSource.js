// 実行ログの行を出したステップのソースの位置(runLaneModel.ts の LaneSource)を行の要素に持たせる。
// 実行ログビューのレーン(laneLog.js)と、グリッドビューの「実行ログ」タブの写し(gridLivePanel.js)で共用。
// 右クリックの「テストコードを表示」が使う(拡張は自分が受け取った位置だけ開く = runLaneModel.ts isKnownLaneSource)

/** 行の要素に位置を付ける(source が無ければ何もしない) */
export function setLineSource(lineEl, source) {
  if (!source) { return; }
  lineEl.dataset.sourceFile = source.file;
  lineEl.dataset.sourceLine = String(source.line);
}

/** 行の要素の位置。無ければ null */
export function lineSourceOf(lineEl) {
  const file = lineEl?.dataset?.sourceFile;
  const line = Number(lineEl?.dataset?.sourceLine);
  return file && Number.isInteger(line) && line > 0 ? { file, line } : null;
}

/** 右クリックで開く位置: 右クリックした行に位置があればそれ。無ければ、右クリックした欄(containers = 出ているレーンの本文。
 * 外側の要素でもよい)の最後の位置のある行(= その欄でいちばん新しいステップ)。どの欄の中でもない(見出し・余白)ときは、
 * 位置のある欄が1つだけならその欄から取り、2つ以上なら null(別のデバイスのシナリオを開かない) */
export function sourceForContextMenu(target, containers) {
  const clicked = target instanceof Element ? target.closest('.lane-line') : null;
  const own = lineSourceOf(clicked);
  if (own) { return own; }
  const latestIn = (container) => {
    const lines = container.querySelectorAll('.lane-line[data-source-file]');
    return lines.length > 0 ? lineSourceOf(lines[lines.length - 1]) : null;
  };
  const inside = containers.find((container) => target instanceof Node && container.contains(target));
  if (inside) { return latestIn(inside); }
  const found = containers.map(latestIn).filter(Boolean);
  return found.length === 1 ? found[0] : null;
}
