// 拡張が起こした run のレーン id(workersReady の worker.id = "<platform>:<プロファイルの名前>")を、モニターのタイルの id に揃える。
// プロファイルの名前とタイルの名前は Android でずれる(タイルは AVD 名)ので、名前のままだとレーンがタイルの無い id になる。
// **誤ったタイルへは寄せない**(決められないときは名前のレーンのまま):
// - タイルは worker.deviceKey(adb serial / UDID)・platform・machine が一致し、connected のものが**ちょうど1台**のときだけ
// - **ワーカーごとに最初の判断(揃えない、も含む)を run の間変えない** —— workersReady は累積で送り直されるので、後から揃えると
//   途中でレーンの id が変わり、それまでの行と実行中の印が古い id に取り残される
// - 揃え先が別のワーカーのレーンの id と重なるなら揃えない(2台のログ・印が1つのタイルに混ざる)。逆向き(後から来たワーカーの
//   元の id が先に揃えた先と同じ)は先の判断を変えられないので防げない —— 揃えるのは手元の台だけで、手元のワーカーの id と
//   手元のタイルの id は同じ「<platform>:<名前>」の形なので、プロファイルの名前がタイル(AVD)の名前と一致する別の台が後から
//   加わる場合に限られる(1台の機械の run の workersReady は1回なので、後から加わるのは複数機械の run だけ)
// リモートの台は揃えない: リモートへ出した run は中継で deviceKey が外れて届く(1台のリモートへ丸ごと出すと machine が付かない
// = 残すと手元の同じ serial のタイルへ寄せる。RemoteRelay.strippingWorkerDeviceKeys)。machine の付いたワーカーもここで飛ばす。対向: Sources/fleetest/ApiRunEvents.swift の ApiWorkerInfo.deviceKey
import type { MonitorDevice } from "./monitorDeviceModel";
import type { RunEvent, WorkerInfo } from "./model";

/** worker.id → 判断(タイルの id = 揃える / null = 揃えない)。run の間ずっと持つ */
export type WorkerTileDecisions = Map<string, string | null>;

/** まだ判断していないワーカーだけ判断して decisions に足す(判断済みは変えない) */
export function decideWorkerTileIds(
  workers: readonly WorkerInfo[],
  devices: readonly MonitorDevice[],
  decisions: WorkerTileDecisions,
): void {
  const fresh = workers.filter((worker) => !decisions.has(worker.id));
  const candidates = new Map<string, string>();
  for (const worker of fresh) {
    const key = worker.deviceKey;
    // リモートの台は揃えない(中継が deviceKey を外すのと二重に守る = 別の中継の経路が足されても寄せない)
    if (key === undefined || worker.machine !== undefined) {
      continue;
    }
    const matches = devices.filter(
      (device) =>
        device.platform === worker.platform && device.state === "connected" && device.machine === worker.machine
        && (device.serial === key || device.udid === key),
    );
    const [only] = matches;
    if (matches.length === 1 && only !== undefined && only.id !== worker.id) {
      candidates.set(worker.id, only.id);
    }
  }
  // 重なる候補を外す。**外すと元の id に戻るので、外した結果がまた別の候補と重なりうる** —— 動かなくなるまで繰り返してから書く
  // (1回の走査で書くと、後で外れて元の id に残ったワーカーと、先に揃えたワーカーが同じレーンになる)。
  // 判断済みの null(揃えない)は「元の id のまま」= 断った揃え先ではない
  const allIds = [...new Set([...decisions.keys(), ...workers.map((w) => w.id)])];
  const finalIdOf = (id: string): string =>
    decisions.has(id) ? (decisions.get(id) ?? id) : (candidates.get(id) ?? id);
  let changed = true;
  while (changed) {
    changed = false;
    for (const [workerId, target] of [...candidates]) {
      if (allIds.some((other) => other !== workerId && finalIdOf(other) === target)) {
        candidates.delete(workerId);
        changed = true;
      }
    }
  }
  for (const worker of fresh) {
    decisions.set(worker.id, candidates.get(worker.id) ?? null);
  }
}

/** event のレーン id(workersReady の workers[].id・各イベントの worker)を揃えた写し。揃えないものはそのまま */
export function rewriteRunEventLaneIds(event: RunEvent, decisions: ReadonlyMap<string, string | null>): RunEvent {
  const tileOf = (id: string): string => decisions.get(id) ?? id;
  if (event.kind === "workersReady") {
    return { ...event, workers: event.workers.map((w) => ({ ...w, id: tileOf(w.id) })) };
  }
  const worker = (event as { worker?: string }).worker;
  if (worker === undefined || tileOf(worker) === worker) {
    return event;
  }
  return { ...event, worker: tileOf(worker) } as RunEvent;
}
