// 拡張が起こした run のレーン id(workersReady の worker.id = "<platform>:<プロファイルの名前>")を、モニターのタイルの id に揃える。
// プロファイルの名前とタイルの名前は Android でずれる(タイルは AVD 名)ので、名前のままだとレーンがタイルの無い id になり、
// 実行ログ・実行中の印がそのデバイスに出ない。タイルは worker.deviceKey(adb serial / UDID)と machine で monitorDevices から引く。
// 対向: Sources/fleetest/ApiRunEvents.swift の ApiWorkerInfo.deviceKey・ApiMonitorRunLog.swift(CLI の run の同じ揃え方)
import type { MonitorDevice } from "./monitorDeviceModel";
import type { RunEvent, WorkerInfo } from "./model";

/** workers のうち、タイルを1台に決められたものだけ worker.id → タイルの id。決まらない(識別子が無い・観測していない・
 * 2台以上が同じ識別子を名乗る)ワーカーは載せない = 元の id のまま(誤ったタイルへ寄せない) */
export function resolveWorkerTileIds(
  workers: readonly WorkerInfo[],
  devices: readonly MonitorDevice[],
): Map<string, string> {
  const resolved = new Map<string, string>();
  for (const worker of workers) {
    const key = worker.deviceKey;
    if (key === undefined) {
      continue;
    }
    const matches = devices.filter(
      (device) => (device.serial === key || device.udid === key) && device.machine === worker.machine,
    );
    const [only] = matches;
    if (matches.length === 1 && only !== undefined && only.id !== worker.id) {
      resolved.set(worker.id, only.id);
    }
  }
  return resolved;
}

/** event のレーン id(workersReady の workers[].id・各イベントの worker)を tileIds で置き換えた写し。載っていなければそのまま */
export function rewriteRunEventLaneIds(event: RunEvent, tileIds: ReadonlyMap<string, string>): RunEvent {
  if (tileIds.size === 0) {
    return event;
  }
  if (event.kind === "workersReady") {
    return { ...event, workers: event.workers.map((w) => ({ ...w, id: tileIds.get(w.id) ?? w.id })) };
  }
  const worker = (event as { worker?: string }).worker;
  const tileId = worker === undefined ? undefined : tileIds.get(worker);
  return tileId === undefined ? event : ({ ...event, worker: tileId } as RunEvent);
}
