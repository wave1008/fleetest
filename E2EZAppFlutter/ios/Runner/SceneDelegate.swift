import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                       options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let controller = window?.rootViewController as? FlutterViewController {
      FTShell.attach(to: controller)
    }
    if let url = connectionOptions.urlContexts.first?.url {
      FTShell.pendingInitialURL = url
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    if let url = URLContexts.first?.url {
      FTShell.open(url)
    }
  }
}

/// 殻のうちネイティブが要る分(ディープリンク・alert / confirm)。相手は lib/main.dart。
enum FTShell {
  static var pendingInitialURL: URL?
  private static var channel: FlutterMethodChannel?
  /// 出ているダイアログと、その返事(ページは返事が来るまで止まる)
  private static var dialog: UIAlertController?
  private static var answer: FlutterResult?

  static func attach(to controller: FlutterViewController) {
    let ch = FlutterMethodChannel(name: "com.ftester.e2ez.flutter/shell", binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { [weak controller] call, result in
      switch call.method {
      case "getInitialUrl":
        result(pendingInitialURL?.absoluteString)
        pendingInitialURL = nil
      case "ask":
        guard let controller, let args = call.arguments as? [String: Any],
              let message = args["message"] as? String, let cancellable = args["cancellable"] as? Bool
        else { return result(false) }
        ask(message, cancellable: cancellable, from: controller, result: result)
      case "cancelDialog":
        dialog?.dismiss(animated: false)
        reply(false, to: dialog)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  static func open(_ url: URL) {
    channel?.invokeMethod("onNewUrl", arguments: url.absoluteString)
  }

  /// 遅れて届いた古いダイアログのボタンが、新しいダイアログに返事をしないよう相手を確かめる
  private static func reply(_ ok: Bool, to alert: UIAlertController?) {
    guard alert === dialog else { return }
    let pending = answer
    (dialog, answer) = (nil, nil)
    pending?(ok)
  }

  private static func ask(_ message: String, cancellable: Bool, from root: UIViewController, result: @escaping FlutterResult) {
    reply(false, to: dialog)  // 前の返事が残っていれば返す(返さないと前のページが止まったまま)
    let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    if cancellable {
      alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { [unowned alert] _ in reply(false, to: alert) })
    }
    alert.addAction(UIAlertAction(title: "OK", style: .default) { [unowned alert] _ in reply(true, to: alert) })
    (dialog, answer) = (alert, result)
    root.present(alert, animated: true)
  }
}
