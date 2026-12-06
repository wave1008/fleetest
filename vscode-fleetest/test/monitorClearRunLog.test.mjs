// 実行ログの右クリック「実行ログをクリア」(webview の clearRunLog)を拡張側が受けたとき、画面へ linesCleared を返し、
// 行の控えも消す(残すと webview の作り直し = laneHydrate で行が戻る)。消すのは表示だけでファイルには触らない。
// MonitorPanelController は vscode に依存するコンストラクタを通さず、使う欄だけ差し込む(monitorRunButtonState.test.mjs と同じ)。

import assert from "node:assert/strict";
import { test } from "node:test";
import { MonitorPanelController } from "../src/monitorPanel";
import { createRunLaneState, reduceLaneEvent } from "../src/runLaneModel";

test("clearRunLog: linesCleared を返し、作り直しの laneHydrate にも行を載せない", () => {
  const posts = [];
  const panel = Object.create(MonitorPanelController.prototype);
  Object.assign(panel, { laneState: createRunLaneState(), post: (message) => posts.push(message) });
  reduceLaneEvent(panel.laneState, { kind: "log", message: "provisioning" }, 1000);
  panel.hydrateLaneUi();
  assert.ok(posts.at(-1).snapshot.linesByLane.__overall__.length > 0, "前提: 控えに行がある");

  posts.length = 0;
  panel.handleWebviewMessage({ type: "clearRunLog" });
  assert.deepEqual(posts, [{ type: "runEvent", action: { type: "linesCleared" } }]);

  posts.length = 0;
  panel.hydrateLaneUi();
  assert.deepEqual(posts.at(-1)?.snapshot.linesByLane.__overall__, []);
});
