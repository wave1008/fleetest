// 実行ログの行の中のレポートのパスをリンクにする(実行ログビューのレーンと、グリッドビューの「実行ログ」タブの写しで共用)。
// パスは拡張が構造で受け取ったもの(runLaneModel.ts の reportLinked)。行の書式では探さず、パスの文字列を含む最後の行だけに付ける
// (書式を変えてもパスはそのまま含まれる)。押すと拡張へ openReport(拡張は自分が受け取ったパスだけ開く)

import { vscode } from './vscodeApi.js';

/** container の行(.lane-line)を後ろから見て、path を含みまだリンクの無い最初の行のパスをリンクにする。付けたら true */
export function linkifyReportPath(container, path) {
  const lines = container.querySelectorAll('.lane-line');
  for (let index = lines.length - 1; index >= 0; index -= 1) {
    const line = lines[index];
    if (line.querySelector('.report-link')) { continue; }
    const text = line.textContent;
    const at = text.lastIndexOf(path);
    if (at < 0) { continue; }
    const link = document.createElement('a');
    link.className = 'report-link';
    link.href = '#';
    link.dataset.reportPath = path;
    link.textContent = path;
    line.replaceChildren(text.slice(0, at), link, text.slice(at + path.length));
    return true;
  }
  return false;
}

/** container の中のリンクの押下を拡張へ渡す(行は足し直されるので container に1回だけ張る) */
export function listenReportLinks(container) {
  container.addEventListener('click', (event) => {
    const link = event.target instanceof Element ? event.target.closest('.report-link') : null;
    if (!link) { return; }
    event.preventDefault();
    vscode.postMessage({ type: 'openReport', path: link.dataset.reportPath });
  });
}
