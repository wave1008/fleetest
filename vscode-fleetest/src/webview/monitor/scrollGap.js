// グリッドビューの操作カラムの「▼下へ / ▲上へ」の上の間(gridLiveControls.js の syncScrollGap が測った値を渡す)。

/** 軌跡の下端から scroll の行までに足す margin-top[px](「再起動の下端 → ホームの上端」から、margin を 0 にしたときの
 * 「軌跡の下端 → 行の上端」を引く)。測れない・負なら 0 */
export function scrollGapMargin(restartBottom, homeTop, traceBottom, rowTopWithoutMargin) {
  const wanted = homeTop - restartBottom;
  const base = rowTopWithoutMargin - traceBottom;
  if (!Number.isFinite(wanted) || !Number.isFinite(base)) { return 0; }
  return Math.max(0, Math.round(wanted - base));
}
