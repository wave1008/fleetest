// runsCompare.js
// 「直近の実行」で利用者が選んだ2件の計測の比較(#runs-compare、monitorHtml.ts の静的スケルトン)。
// 選択の状態はこのモジュールだけが書く。行の先頭セルは selectCell() が作り、render.js /
// performance.js はそれを呼ぶだけ(render.js からここを import しない = 循環を作らない)。
// 突き合わせの判定(対象の組・並び順)は Swift 側 RunResultsQuery.scenarioDurationDeltas
// (`fleetest api results-compare`)だけが持つ。ここで並べ替え・絞り込みをしない。

import { vscode } from './vscodeApi.js';
import { t } from '../i18n.js';
import { scenarioUnitLabel } from '../../scenarioUnitKey';
import { td, tdNum } from './domUtil.js';
import { syncChildren } from '../monitor/rowSync.js';
import { deltaBadgeCell } from './render.js';
import { formatDurationHuman, formatLocalDateTime } from './format.js';

const blockEl = document.getElementById('runs-compare');
const headingEl = document.getElementById('runs-compare-heading');
const noteEl = document.getElementById('runs-compare-note');
const hostLoadEl = document.getElementById('runs-compare-hostload');
const hostLoadBodyEl = document.getElementById('table-runs-hostload-body');
const statusEl = document.getElementById('runs-compare-status');
const tableEl = document.getElementById('table-runs-compare');
const bodyEl = document.getElementById('table-runs-compare-body');

/**
 * 選択中の実行(選んだ順・最大2件)。entry = { key, runIDs, startedAt, profile, machines }。
 * key は実行の鍵(runGroup、単機 run は runID)で、「すべて」と「パフォーマンス計測のみ」の行で同じ値。
 */
let selected = [];
/** 選択を持ち越してよいプロジェクト(切り替えたら別の run を指すので捨てる)。 */
let selectedProject = null;
/** 表示中の依頼の鍵(古い応答を捨てる)。 */
let pendingKey = null;

function requestKey(previousRunIDs, latestRunIDs) {
  return previousRunIDs.join(',') + '|' + latestRunIDs.join(',');
}

function syncCheckboxes() {
  const keys = new Set(selected.map((e) => e.key));
  for (const box of document.querySelectorAll('#table-runs-body input.run-select')) {
    box.checked = keys.has(box.dataset.key);
  }
}

function label(entry) {
  return formatLocalDateTime(entry.startedAt) + '(' + (entry.profile || '–') + ' / ' + entry.machines + ')';
}

function showStatus(text, isError) {
  statusEl.textContent = text;
  statusEl.classList.toggle('status-error', isError);
  statusEl.style.display = 'block';
  tableEl.style.display = 'none';
}

function update() {
  if (selected.length < 2) {
    pendingKey = null;
    blockEl.style.display = 'none';
    hostLoadEl.style.display = 'none';
    return;
  }
  // 開始の古い側を「前回」にする(選んだ順ではない)
  const [previous, latest] = [...selected].sort((a, b) => (a.startedAt < b.startedAt ? -1 : a.startedAt > b.startedAt ? 1 : 0));
  headingEl.textContent = t('wvDashboard.perf.selectedHeading', { previous: label(previous), latest: label(latest) });
  const differs = previous.profile !== latest.profile || previous.machines !== latest.machines;
  noteEl.textContent = differs ? t('wvDashboard.perf.selectedConfigDiffers') : '';
  noteEl.style.display = differs ? 'block' : 'none';
  blockEl.style.display = 'block';
  hostLoadEl.style.display = 'none';
  showStatus(t('wvDashboard.perf.selectedLoading'), false);
  pendingKey = requestKey(previous.runIDs, latest.runIDs);
  vscode.postMessage({ type: 'compareRuns', previousRunIDs: previous.runIDs, latestRunIDs: latest.runIDs });
}

function toggle(entry, checked) {
  selected = selected.filter((e) => e.key !== entry.key);
  if (checked) {
    selected.push(entry);
    // 3件目を選んだら最も前に選んだものを外す
    if (selected.length > 2) selected = selected.slice(-2);
  }
  syncCheckboxes();
  update();
}

/** 行の先頭セル。行クリック(run 詳細)へは伝えない。 */
export function selectCell(entry) {
  const cell = td('');
  cell.className = 'select-col';
  const box = document.createElement('input');
  box.type = 'checkbox';
  box.className = 'run-select';
  box.dataset.key = entry.key;
  box.checked = selected.some((e) => e.key === entry.key);
  box.title = t('wvDashboard.perf.selectTitle');
  box.addEventListener('change', () => toggle(entry, box.checked));
  cell.addEventListener('click', (event) => event.stopPropagation());
  cell.appendChild(box);
  return cell;
}

/** データの描画ごとに呼ぶ(プロジェクトが変わったら選択を捨てる)。 */
export function syncRunsSelectionProject(project) {
  if (selectedProject === project) return;
  selectedProject = project;
  selected = [];
  // 行は描き直しで残ることがある(rowSync.js: 中身が同じなら作り直さない)。checked は属性ではなく状態なので、
  // 選択を空にしたら残った行のチェックも外す
  syncCheckboxes();
  update();
}

/** cpu/gpu は 0〜1 の比(HostMetricsSample。モニターの hostCharts.js と同じ単位) */
function formatPct(ratio) {
  return ratio === null ? '–' : (ratio * 100).toFixed(1) + '%';
}

function formatGB(bytes) {
  return bytes === null ? '–' : (bytes / 1024 ** 3).toFixed(1);
}

/** 数字だけを並べる(原因の解釈は書かない)。samples 0 は「記録なし」(事実)。 */
function hostLoadRows(hostLoad) {
  const rows = [];
  const sides = [
    [t('wvDashboard.perf.hostLoadSidePrevious'), hostLoad.previous],
    [t('wvDashboard.perf.hostLoadSideLatest'), hostLoad.latest],
  ];
  for (const [sideLabel, entries] of sides) {
    for (const entry of entries) {
      const tr = document.createElement('tr');
      if (entry.samples === 0) {
        const notRecorded = td(t('wvDashboard.perf.hostLoadNotRecorded'));
        notRecorded.colSpan = 5;
        tr.append(td(sideLabel), td(entry.machine ?? '–'), notRecorded);
      } else {
        tr.append(
          td(sideLabel),
          td(entry.machine ?? '–'),
          tdNum(formatPct(entry.cpu.median)),
          tdNum(formatPct(entry.cpu.peak)),
          tdNum(formatPct(entry.gpu.median)),
          tdNum(formatPct(entry.gpu.peak)),
          tdNum(entry.memPeakUsedBytes === null ? '–' : formatGB(entry.memPeakUsedBytes) + ' / ' + formatGB(entry.memTotalBytes) + ' GB'),
        );
      }
      rows.push(tr);
    }
  }
  return rows;
}

export function showRunsCompare(previousRunIDs, latestRunIDs, comparison, hostLoad) {
  if (requestKey(previousRunIDs, latestRunIDs) !== pendingKey) return;
  syncChildren(hostLoadBodyEl, hostLoadRows(hostLoad));
  hostLoadEl.style.display = 'block';
  if (comparison.length === 0) {
    syncChildren(bodyEl, []);
    showStatus(t('wvDashboard.perf.selectedEmpty'), false);
    return;
  }
  const rows = [];
  for (const row of comparison) {
    const tr = document.createElement('tr');
    tr.append(
      td(scenarioUnitLabel(row.scenarioID, row.variant)),
      td(row.platform),
      tdNum(formatDurationHuman(row.previousMs)),
      tdNum(formatDurationHuman(row.latestMs)),
      deltaBadgeCell(row.deltaPct),
    );
    rows.push(tr);
  }
  syncChildren(bodyEl, rows);
  statusEl.style.display = 'none';
  tableEl.style.display = 'table';
}

export function showRunsCompareError(previousRunIDs, latestRunIDs, message) {
  if (requestKey(previousRunIDs, latestRunIDs) !== pendingKey) return;
  showStatus(message, true);
}
