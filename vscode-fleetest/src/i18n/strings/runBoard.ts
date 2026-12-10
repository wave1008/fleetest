// 辞書(webview 側)。namespace: runBoard.
// 対象ソース: webview/monitor/runBoard.js(デバイスモニターの「run ボード」。DS-18)。
// webview バンドル(src/webview/i18n.js)から import される。**vscode 非依存**を保つこと。
// キーは "runBoard." 始まり。
import type { MessageDict } from "../core";

export const runBoardStrings = {
  "runBoard.title": { ja: "実行状況", en: "Run status" },
  // ツールチップと aria-label が共有。**ON/OFF で入れ替えない**(ユーザー決定)——
  // このボタンは「いま開く」ではなく「開いた状態を保つ」モードのスイッチ
  "runBoard.expandAll": { ja: "全て展開を維持", en: "Keep all expanded" },
  "runBoard.runningDevicesTip": { ja: "シナリオを実行中のデバイスの数", en: "Devices running a scenario" },
  "runBoard.toggleTachometer": { ja: "タコメーターを表示", en: "Show the tachometer" },
  "runBoard.collapse": { ja: "run ボードを閉じる", en: "Collapse run board" },
  "runBoard.expand": { ja: "run ボードを開く", en: "Expand run board" },
  "runBoard.expandLanes": { ja: "デバイスごとの内訳を開く", en: "Show per-device lanes" },
  "runBoard.collapseLanes": { ja: "デバイスごとの内訳を閉じる", en: "Hide per-device lanes" },
  "runBoard.machineIdle": { ja: "空き", en: "Free" },
  "runBoard.machinePreparing": {
    ja: "{stage}({project} / {profile})",
    en: "{stage} ({project} / {profile})",
  },
  "runBoard.preparingStage.collectingResults": { ja: "結果を回収中", en: "Collecting the results" },
  "runBoard.preparingStage.waitingForRunner": { ja: "ランナーの順番待ち", en: "Waiting for the runner" },
  "runBoard.preparingStage.checkingRunner": { ja: "ランナーを確認中", en: "Checking the runner" },
  "runBoard.preparingStage.transferringProject": { ja: "プロジェクトを転送中", en: "Transferring the project" },
  "runBoard.preparingStage.sendingScenarios": { ja: "シナリオを送信中", en: "Sending the scenarios" },
  "runBoard.preparingStage.startingRun": { ja: "実行を開始中", en: "Starting the run" },
  "runBoard.machineUnknown": { ja: "実行状況を観測できていません", en: "Run status not observed" },
  "runBoard.issuerRun": { ja: "{issuer} の run", en: "{issuer}'s run" },
  // ジョブ(run の上の1階層。ProtocolVersion 76)。見出しの行の数・経過と、数のホバーの一覧
  "runBoard.jobDone": { ja: "run {done}/{total}", en: "run {done}/{total}" },
  "runBoard.jobPercent": { ja: "{percent}%", en: "{percent}%" },
  "runBoard.jobPercentUnknown": { ja: "—%", en: "—%" },
  "runBoard.jobPercentTip": { ja: "ジョブ全体の進み(終えたシナリオの本数/予定の本数)", en: "Progress of the whole job (scenarios done / planned)" },
  "runBoard.jobPercentNoScenariosTip": { ja: "予定のシナリオがありません", en: "No scenarios are planned" },
  "runBoard.jobPercentUnknownTip": {
    ja: "本数が未確定の run があるので、全体の進みはまだ出せません",
    en: "Some runs have no scenario count yet, so the overall progress is not known",
  },
  "runBoard.jobScenarios": { ja: "scenario {done}/{total}", en: "scenario {done}/{total}" },
  "runBoard.jobScenariosUnresolved": { ja: "scenario {done}/{total}+", en: "scenario {done}/{total}+" },
  "runBoard.jobScenariosNoTotal": { ja: "scenario —+", en: "scenario —+" },
  "runBoard.jobScenariosTip": { ja: "ジョブ全体のシナリオ本数(終えた本数/予定の本数)", en: "Scenarios in the whole job (done / planned)" },
  "runBoard.jobScenariosUnresolvedTip": {
    ja: "本数が未確定の run が {count} 本あります(始まると分母に加わります)",
    en: "{count} runs have no scenario count yet (they are added to the total once they start)",
  },
  "runBoard.jobRunning": { ja: "実行中 {count}", en: "{count} running" },
  "runBoard.jobPending": { ja: "待機中 {count}", en: "{count} waiting" },
  "runBoard.jobFailedTip": { ja: "失敗した run の数", en: "Failed runs" },
  "runBoard.jobPendingTip": { ja: "待機中の run({count} 本)", en: "Waiting runs ({count})" },
  "runBoard.jobAllTip": { ja: "run の一覧({count} 本・済 {done})", en: "All runs ({count}, {done} done)" },
  "runBoard.jobTipOmittedDone": { ja: "…済の {count} 本を省略", en: "…{count} finished runs omitted" },
  "runBoard.jobTipMore": { ja: "…ほか {count} 本", en: "…and {count} more" },
  "runBoard.jobRunningTip": { ja: "実行中の run({count} 本)", en: "Running runs ({count})" },
  "runBoard.jobRunWithMachines": { ja: "{scope}({machines})", en: "{scope} ({machines})" },
  "runBoard.jobState.passed": { ja: "成功", en: "passed" },
  "runBoard.jobState.failed": { ja: "失敗", en: "failed" },
  "runBoard.jobState.running": { ja: "実行中", en: "running" },
  "runBoard.jobState.pending": { ja: "待機", en: "waiting" },
  "runBoard.jobState.canceled": { ja: "中止", en: "canceled" },
  "runBoard.jobState.skipped": { ja: "スキップ", en: "skipped" },
  "runBoard.building": { ja: "シナリオをビルド中", en: "Building scenarios…" },
  "runBoard.requeued": { ja: "⟳{count}", en: "⟳{count}" },
  "runBoard.requeuedTip": {
    ja: "再実行 {count} 件: デバイス側の不調(画面の凍結・ブリッジに届かない等)で結果を捨て、シナリオを実行待ちへ戻した回数(同じデバイスで再実行することもある)",
    en: "Re-queued {count}: times a scenario's result was discarded because of a device-side problem (frozen screen, bridge unreachable, …) and the scenario went back to the queue (it may run again on the same device)",
  },
  "runBoard.laneDropouts": { ja: "レーン離脱 {count}", en: "{count} lane(s) dropped" },
  "runBoard.laneDropoutsTip": {
    ja: "デバイスが途中で実行から外れた回数(復帰して戻ることもある。外れている間のシナリオは他のデバイスが回す)",
    en: "Times a device left the run partway (it may rejoin; meanwhile the other devices run the scenarios)",
  },
  "runBoard.preparing": { ja: "デバイスの準備を開始します", en: "Starting device preparation…" },
  // 準備中の端末ごとの供給の段階(台帳の supply)。1つだけ出す(選び方は runBoardModel.currentSupplyStep・台数は出さない)
  "runBoard.supplyServices": { ja: "サーバーを起動中", en: "Starting the servers…" },
  "runBoard.supplyRunnerBuild": { ja: "ランナーをビルド中", en: "Building the runner…" },
  "runBoard.supplyBooting": { ja: "デバイスを起動中", en: "Booting devices…" },
  "runBoard.supplyBridge": { ja: "ブリッジを起動中", en: "Starting the bridge…" },
  "runBoard.supplyInstalling": { ja: "アプリをインストール中", en: "Installing the app…" },
  "runBoard.supplyConfiguring": { ja: "デバイスを設定しています", en: "Configuring devices…" },
  // 全台の準備が終わり、実行が始まる直前(準備中のときだけ。実行中には添えない)
  "runBoard.supplyStarting": { ja: "テストを開始しています", en: "Starting tests…" },
  "runBoard.compiling": { ja: "Vision コンパイル中", en: "Compiling Vision…" },
  "runBoard.laneIdle": { ja: "⏹ 待機", en: "⏹ Waiting" },
  "runBoard.remainingUnknown": { ja: "—", en: "—" },
  "runBoard.encodingVideo": { ja: "動画を編集中 {done}/{total}", en: "Encoding videos {done}/{total}" },
  // アクション/秒メーター(見出し「実行状況」の右)。ja の「マシン」は利用者向け表記
  "runBoard.tachometerUnit": { ja: "アクション/秒", en: "actions/s" },
  "runBoard.tachometerAria": { ja: "タコメーター {value} アクション/秒", en: "Tachometer {value} actions/s" },
  "runBoard.tachometerTipTotal": { ja: "{value} アクション/秒", en: "{value} actions/s" },
  "runBoard.tachometerTipMachine": { ja: "{machine}: {value}", en: "{machine}: {value}" },
  "runBoard.tachometerTipUnobserved": { ja: "観測できていないマシン: {machines}", en: "Not observed: {machines}" },
  "runBoard.tachometerTipDefinition": {
    ja: "直近 3 秒にデバイスへ送った操作の数 ÷ 3(メーターと連動)",
    en: "Operations sent to devices in the last 3 seconds ÷ 3 (follows the meter)",
  },
  "runBoard.tachometerTipScale": {
    ja: "1目盛り = 1アクション/秒",
    en: "One segment = 1 action/s",
  },
  // マシンの行のサーバー(DS-18.10)。{projects} はプロジェクト名を servicesProjectSeparator でつないだもの
  "runBoard.servicesProjectSeparator": { ja: "・", en: ", " },
  "runBoard.servicesRunning": { ja: "サーバー稼働中 {projects}", en: "Servers up: {projects}" },
  "runBoard.servicesStarting": { ja: "サーバーを起動中 {projects}", en: "Servers starting: {projects}" },
  "runBoard.servicesStopping": { ja: "サーバーを停止中 {projects}", en: "Servers stopping: {projects}" },
  "runBoard.servicesOrphan": { ja: "サーバー(持ち主なし) {projects}", en: "Servers without owner: {projects}" },
  "runBoard.servicesOwnerTip": {
    ja: "{project} / {profile}: fleetest services up で常駐しています(pid {pid})",
    en: "{project} / {profile}: kept up by fleetest services up (pid {pid})",
  },
  // 常駐(servicesOwnerTip のもの)だけに出す右クリックメニュー。実行するのは servicesDown.ts
  "runBoard.servicesStopMenu": { ja: "サーバーを止める({project} / {profile})", en: "Stop servers ({project} / {profile})" },
  "runBoard.servicesRunStoppingTip": {
    ja: "{project} / {profile}: 終わった run(pid {pid})がサーバーを止めています",
    en: "{project} / {profile}: the finished run (pid {pid}) is stopping the servers",
  },
  // 持ち主なしのうち、監視の自動の回収が消せなかったものだけ(DR-279)。reason が無いときは ReasonUnknown
  // コマンド(services down)を案内しない理由は DR-279
  "runBoard.servicesReapFailedTip": {
    ja: "{project} / {profile}: 起動したプロセス(pid {pid})は終了しています。自動で片付けられませんでした({reason})。原因を取り除いてからこのウィンドウを再読み込みすると、もう一度片付けます(データのボリュームは残ります)",
    en: "{project} / {profile}: the process that started them (pid {pid}) has exited. They could not be removed automatically ({reason}). Fix the cause and reload this window to try again (data volumes are kept)",
  },
  "runBoard.servicesReapFailedTipReasonUnknown": {
    ja: "{project} / {profile}: 起動したプロセス(pid {pid})は終了しています。自動で片付けられませんでした。原因を取り除いてからこのウィンドウを再読み込みすると、もう一度片付けます(データのボリュームは残ります)",
    en: "{project} / {profile}: the process that started them (pid {pid}) has exited. They could not be removed automatically. Fix the cause and reload this window to try again (data volumes are kept)",
  },
} satisfies MessageDict;
