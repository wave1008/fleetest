import UIKit
import WebKit
import React
import React_RCTAppDelegate
import ReactAppDependencyProvider

// iOS 27 SDK は UIScene ライフサイクル未採用のアプリを起動時に落とすので、window の生成と
// startReactNative は SceneDelegate 側。Info.plist の UIApplicationSceneManifest と対。
@main
class AppDelegate: UIResponder, UIApplicationDelegate {
  var reactNativeDelegate: ReactNativeDelegate?
  var reactNativeFactory: RCTReactNativeFactory?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let delegate = ReactNativeDelegate()
    let factory = RCTReactNativeFactory(delegate: delegate)
    delegate.dependencyProvider = RCTAppDependencyProvider()

    reactNativeDelegate = delegate
    reactNativeFactory = factory
    ShellDialogs.install()

    return true
  }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else { return }
    guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }

    let window = UIWindow(windowScene: windowScene)
    // cold launch のディープリンクは launchOptions に乗らないので、JS の Linking.getInitialURL() が読む形へ詰め替える
    var launchOptions: [AnyHashable: Any] = [:]
    if let url = connectionOptions.urlContexts.first?.url {
      launchOptions[UIApplication.LaunchOptionsKey.url] = url
    }
    appDelegate.reactNativeFactory?.startReactNative(
      withModuleName: "FTE2EZRN",
      in: window,
      launchOptions: launchOptions
    )
    self.window = window
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    guard let url = URLContexts.first?.url else { return }
    ShellDialogs.cancel(forDeepLink: url)
    RCTLinkingManager.application(UIApplication.shared, open: url, options: [:])
  }
}

/// alert / confirm を「OK」「キャンセル」で出す。react-native-webview は「Ok」「Cancel」固定で差し替え口が無いので、
/// その WKUIDelegate の2メソッドの実装を入れ替える。
enum ShellDialogs {
  /// 出ているダイアログと、その返事(ページは返事が来るまで止まる)
  private static var dialog: UIAlertController?
  private static var answer: ((Bool) -> Void)?

  static func install() {
    let alert: @convention(block) (AnyObject, WKWebView, NSString, WKFrameInfo, @escaping @convention(block) () -> Void) -> Void = {
      _, webView, message, _, done in
      ask(message as String, from: webView, cancellable: false) { _ in done() }
    }
    let confirm: @convention(block) (AnyObject, WKWebView, NSString, WKFrameInfo, @escaping @convention(block) (Bool) -> Void) -> Void = {
      _, webView, message, _, done in
      ask(message as String, from: webView, cancellable: true) { done($0) }
    }
    replace("webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:", with: alert)
    replace("webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:", with: confirm)
  }

  private static func replace(_ selector: String, with block: Any) {
    // ライブラリの版でクラス名・メソッド名が変わったら、黙って既定の文言に戻さず起動で落とす
    guard let type = NSClassFromString("RNCWebViewImpl"),
          let method = class_getInstanceMethod(type, NSSelectorFromString(selector)) else {
      fatalError("RNCWebViewImpl \(selector) が無い")
    }
    method_setImplementation(method, imp_implementationWithBlock(block))
  }

  /// 正しいリンクは出ているダイアログを取り消す(判定は App.tsx の deepLinkPath と同じ)
  static func cancel(forDeepLink url: URL) {
    guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value,
          path.hasPrefix("/"), !path.hasPrefix("//") else { return }
    dialog?.dismiss(animated: false)
    reply(false, to: dialog)
  }

  /// 遅れて届いた古いダイアログのボタンが、新しいダイアログに返事をしないよう相手を確かめる
  private static func reply(_ ok: Bool, to alert: UIAlertController?) {
    guard alert === dialog else { return }
    let pending = answer
    (dialog, answer) = (nil, nil)
    pending?(ok)
  }

  private static func ask(_ message: String, from webView: WKWebView, cancellable: Bool, done: @escaping (Bool) -> Void) {
    guard let root = webView.window?.rootViewController else { return done(false) }
    reply(false, to: dialog)   // 前の返事が残っていれば返す(返さないと前のページが止まったまま)
    let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    if cancellable { alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { [unowned alert] _ in reply(false, to: alert) }) }
    alert.addAction(UIAlertAction(title: "OK", style: .default) { [unowned alert] _ in reply(true, to: alert) })
    (dialog, answer) = (alert, done)
    root.present(alert, animated: true)
  }
}

class ReactNativeDelegate: RCTDefaultReactNativeFactoryDelegate {
  override func sourceURL(for bridge: RCTBridge) -> URL? {
    self.bundleURL()
  }

  override func bundleURL() -> URL? {
#if DEBUG
    RCTBundleURLProvider.sharedSettings().jsBundleURL(forBundleRoot: "index")
#else
    Bundle.main.url(forResource: "main", withExtension: "jsbundle")
#endif
  }
}
