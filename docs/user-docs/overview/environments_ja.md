# 環境

[in English](environments.md)

## 対応環境

### 利用者が用意してインストールするもの

| 対象 | 要件 |
|---|---|
| マシンと OS | Apple silicon の Mac(Intel Mac は対象外)、macOS 26+ |
| Xcode | Xcode 27.2以降(<https://apps.apple.com/jp/app/xcode/id497799835>) |
| Homebrew | Homebrew(<https://brew.sh/ja/>) |
| VSCode | VSCode(<https://code.visualstudio.com/docs/setup/mac>) |
| Android SDK | Android をテストする場合に、Android SDK(adb・Command-line Tools)(<https://developer.android.com/studio/install?hl=ja>)が必要です。Emulator を作るには Java が必要です(Android Studio に同梱の Java、または JDK) |
| 実機(使う場合) | iOS 18 以降、Android 8.0(API 26)以降。iOS は Apple Developer Program のチームが必要です |
| AIアシスタント | MCP に対応したもの。Claude Code・Codex で動作を確認しています |

### 自動でインストールされるもの

- Node.js
- VSCode 拡張(fleetest)
- iOS Simulator のランタイムと Simulator
- Android のシステムイメージと Emulator

### オプション：Foundation Models (FM)

macOS 26 ではシステム設定で Apple Intelligence をオンにします。macOS 27 以降では、システム設定 → Siri で Siri をオンにします(Siri が Apple Intelligence を使用するため)。

## サポートする UI フレームワーク

| フレームワーク | 対象 OS | 確認済みの版 |
|---|---|---|
| SwiftUI / UIKit | iOS | (OS に付属) |
| Compose Multiplatform | iOS, Android | 1.12.1(Kotlin 2.4.21) |
| Flutter | iOS, Android | 3.47.7 |
| React Native | iOS, Android | 0.87.1 |
| View/XML・Jetpack Compose | Android | (OS・AndroidX に付属) |

動作を確認しているのは表に記載した版です。これより古い版では確認していません。

<br>

次へ: [クイックスタート](../quick-start_ja.md)

### Link
- [index](../index_ja.md)
