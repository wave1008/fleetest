import { execFile } from "node:child_process";
import * as vscode from "vscode";
import { childEnv } from "./childEnv";
import { t } from "./i18n";

/** run ボードのサーバーの右クリック「サーバーを止める」。`fleetest services down --owner-pid` を撃つ(リモートの機械は
 * `remote exec <machine> --` で向こうへ回す = monitorDeviceOps.ts のデバイス操作と同じ経路)。
 * 鍵は所有者の pid —— project / profile では引けない(控えは別のクローンやランナーの発行者ごとの work にあり、
 * 打つフォルダから見えるプロジェクトと一致するとは限らない)。project / profile は表示だけ。
 * 出力は出力チャンネルへ・CLI の最後の行を通知で返す。止まっていく様子は run ボード(停止中 → 消える)が出す。
 * 上限の時間は置かない —— 待ちの上限は CLI が控えの stopGraceSeconds から決める(ServicesTeardown.teardownBudgetSeconds)。 */
// 実行中の止める依頼の鍵(machine + pid)。連打で2本目が走ると、1本目が止め終えた後に「所有者がいない」と
// エラーを出す(止まっているのに失敗に見える)ので、実行中の間は同じ鍵の依頼を捨てる
const inFlight = new Set<string>();

export function runServicesDown(
  binaryPath: string,
  cwd: string,
  target: { readonly project: string; readonly profile: string; readonly pid: number; readonly machine?: string },
  outputChannel: vscode.OutputChannel,
): Promise<void> {
  const key = `${target.machine ?? ""}\u0000${target.pid}`;
  if (inFlight.has(key)) { return Promise.resolve(); }
  inFlight.add(key);
  const down = ["services", "down", "--owner-pid", String(target.pid)];
  const args = target.machine ? ["remote", "exec", target.machine, "--", ...down] : down;
  outputChannel.appendLine(`$ fleetest ${args.join(" ")}`);
  return new Promise((resolve) => {
    execFile(binaryPath, args, { cwd, env: childEnv(), maxBuffer: 4 * 1024 * 1024 }, (error, stdout, stderr) => {
      inFlight.delete(key);
      if (stdout) { outputChannel.append(stdout); }
      if (stderr) { outputChannel.append(stderr); }
      const machine = target.machine ? `${target.machine}: ` : "";
      const scope = `${machine}${target.project} / ${target.profile}`;
      const lastLines = (text: string, count: number) => text.trim().split("\n").slice(-count).join("\n");
      if (error) {
        void vscode.window.showErrorMessage(t("panels.servicesDown.failed", {
          scope, detail: lastLines(stderr || stdout || error.message, 3),
        }));
      } else {
        void vscode.window.showInformationMessage(t("panels.servicesDown.done", { scope, detail: lastLines(stdout, 1) }));
      }
      resolve();
    });
  });
}
