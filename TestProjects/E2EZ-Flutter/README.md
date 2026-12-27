# TestProjects/E2EZ-Flutter

WebView の中の本物の Web アプリ(予約サイト `E2EZWeb/`)を操作する E2E(E2EZ)の Flutter 版。殻(ネイティブアプリ)は `E2EZAppFlutter/`。
画面・`#id`・結果の表示の契約は `E2EZWeb/docs/ui-contract.md`、観点は `E2EZWeb/docs/test-viewpoints.md`。

- **画面を見て書く**: アクセシビリティを設定した版(`/parts` 等)と設定していない版(`/noa11y/parts` 等)の両方を、同じ書き方のシナリオで通す
- 回すのは `Scripts/e2ez.sh`(Web アプリのサーバーをこの機械で起こしてから回す。単独で回すときは先に `Scripts/e2ez.sh --serve`)
