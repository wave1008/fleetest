import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// E2EZWeb を開くだけの殻。契約は E2EZWeb/docs/ui-contract.md「殻」。画面の中身はここに足さない(Web 側だけを直す)。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 常時 ON にしないと、ブリッジから Flutter の要素が1つも見えない
  SemanticsBinding.instance.ensureSemantics();
  // fleetest が Android の DOM を読むのに要る
  if (Platform.isAndroid) await AndroidWebViewController.enableDebugging(true);
  runApp(
    const MaterialApp(
      title: 'FT E2EZ Flutter',
      debugShowCheckedModeBanner: false,
      home: ShellScreen(),
    ),
  );
}

final String _base = Platform.isAndroid
    ? 'http://10.0.2.2:18090'
    : 'http://127.0.0.1:18090';

/// MainActivity.kt / SceneDelegate.swift と同じ名前・同じメソッド
const _native = MethodChannel('com.ftester.e2ez.flutter/shell');

/// webview_flutter は2枚目の窓を Dart に渡さない(自分の中で開く)ので、ページ側で横取りして URL を受け取る。
/// 空文字は window.close
const _windowHook = '''
if (!window.__ftShell) {
  window.__ftShell = true;
  window.open = (url) => { FTShell.postMessage(new URL(url, location.href).href); return null; };
  window.close = () => FTShell.postMessage('');
  document.addEventListener('click', (event) => {
    const link = event.target.closest && event.target.closest('a[target="_blank"]');
    if (!link || event.defaultPrevented) return;
    event.preventDefault();
    FTShell.postMessage(link.href);
  });
}
''';

/// 1枚のページ。状態はページごとに持つ(1つにまとめると、閉じた窓の loading / failed が本体の表示に残る)
class _Page {
  final controller = WebViewController();

  /// loading は開始の通知を待たずに出す(待つと、前のページの loaded がリンクの直後に読めてしまう)
  String state = 'loading';
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> with WidgetsBindingObserver {
  _Page? _main;
  _Page? _popup;

  /// 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない)
  bool _badLink = false;

  String get _state =>
      _badLink ? 'bad-link' : (_popup ?? _main)?.state ?? 'loading';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _native.setMethodCallHandler((call) async {
      if (call.method == 'onNewUrl') _openDeepLink(call.arguments as String);
    });
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _start() async {
    final url = await _native.invokeMethod<String>('getInitialUrl');
    if (url != null) _openDeepLink(url);
    if (_main == null) _openFresh(Uri.parse(_base));
  }

  /// Android の WebView は文字の倍率を作った時にしか読まない(作り直さないので、変わったら自分で写す)
  @override
  void didChangeTextScaleFactor() {
    final zoom = (View.of(context).platformDispatcher.textScaleFactor * 100)
        .toInt();
    for (final page in [_main, _popup]) {
      final platform = page?.controller.platform;
      if (platform is AndroidWebViewController) platform.setTextZoom(zoom);
    }
  }

  /// `fte2ezflutter://open?path=/parts`。path は自分のサーバーの中だけ。不正なら今のページのまま
  void _openDeepLink(String link) {
    Uri? url;
    try {
      final path = Uri.parse(link).queryParameters['path'];
      if (path != null && path.startsWith('/') && !path.startsWith('//')) {
        url = Uri.parse('$_base$path');
      }
    } on FormatException {
      url = null;
    } on ArgumentError {
      url = null;
    }
    if (url == null) {
      setState(() => _badLink = true);
      return;
    }
    _badLink = false;
    _openFresh(url);
  }

  /// 新しい WebView で開く = 履歴はここから始まる
  void _openFresh(Uri url) {
    _native.invokeMethod<void>('cancelDialog');
    final page = _newPage();
    setState(() {
      _popup = null;
      _main = page;
    });
    page.controller.loadRequest(url);
  }

  _Page _newPage() {
    final page = _Page();
    final controller = page.controller;
    final platform = controller.platform;
    if (platform is WebKitWebViewController) platform.setInspectable(true);
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'FTShell',
        onMessageReceived: (message) => _onWindow(page, message.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _setState(page, 'loading'),
          onPageFinished: (_) {
            controller.runJavaScript(_windowHook);
            // すぐ止められてもセッションを残す(Android の既定の書き出しはまとめて後から)
            if (Platform.isAndroid) {
              _native.invokeMethod<void>('flushCookies');
            }
            if (page.state != 'failed') _setState(page, 'loaded');
          },
          onWebResourceError: (error) {
            // -999 は iOS の「次の読み込みに置き換えられた」で失敗ではない
            if (error.isForMainFrame == false) return;
            if (Platform.isIOS && error.errorCode == -999) return;
            _setState(page, 'failed');
          },
        ),
      )
      ..setOnJavaScriptAlertDialog((request) async {
        await _ask(page, request.message, cancellable: false);
      })
      ..setOnJavaScriptConfirmDialog(
        (request) => _ask(page, request.message, cancellable: true),
      );
    return page;
  }

  bool _isLive(_Page page) => page == _main || page == _popup;

  void _setState(_Page page, String state) {
    if (mounted && _isLive(page)) setState(() => page.state = state);
  }

  Future<bool> _ask(
    _Page page,
    String message, {
    required bool cancellable,
  }) async {
    if (!_isLive(page)) return false;
    final ok = await _native.invokeMethod<bool>('ask', {
      'message': message,
      'cancellable': cancellable,
    });
    return ok ?? false;
  }

  /// 窓の中からさらに開くと入れ替わる
  void _onWindow(_Page from, String url) {
    if (!mounted || !_isLive(from)) return;
    if (url.isEmpty) {
      if (from == _popup) setState(() => _popup = null);
      return;
    }
    final window = _newPage();
    setState(() => _popup = window);
    window.controller.loadRequest(Uri.parse(url));
  }

  /// 新しい窓が出ていれば閉じ、無ければページを1つ戻る。どちらも無ければ false
  Future<bool> _back() async {
    if (_popup != null) {
      setState(() => _popup = null);
      return true;
    }
    final controller = _main?.controller;
    if (controller == null || !await controller.canGoBack()) return false;
    await controller.goBack();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // 手前の1枚だけを載せる(裏のページを残すと、同じ id が2組になり読み上げもそこへ入る)
    final front = _popup ?? _main;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !await _back()) await SystemNavigator.pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    // MergeSemantics で畳まないと identifier だけのノードとラベルだけのノードに割れる
                    MergeSemantics(
                      child: Semantics(
                        identifier: 'btn_shell_back',
                        button: true,
                        child: TextButton(
                          onPressed: _back,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(64, 48),
                          ),
                          child: const Text('戻る'),
                        ),
                      ),
                    ),
                    const Spacer(),
                    MergeSemantics(
                      child: Semantics(
                        identifier: 'txt_shell_state',
                        child: Text('shell=$_state'),
                      ),
                    ),
                  ],
                ),
              ),
              // WebView は左右に余白を置かない(ページの幅の段階が WebView の幅で決まる)
              Expanded(
                child: front == null
                    ? const SizedBox.expand()
                    : WebViewWidget(
                        key: ObjectKey(front),
                        controller: front.controller,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
