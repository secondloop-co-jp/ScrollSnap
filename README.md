# ScrollSnap

**上下にスクロールした画面を、1枚のPNGに。** macOSのメニューバーから使えるスクリーンショットアプリです。範囲撮影と全画面撮影にも対応しています。

[Mac用アプリをダウンロード](https://github.com/secondloop-co-jp/ScrollSnap/releases/latest) · [English](#english) · [MIT License](LICENSE)

## インストール

macOS 14以降のApple SiliconおよびIntel Mac向けです。配布版はUniversal Binaryです。

1. [Releases](https://github.com/secondloop-co-jp/ScrollSnap/releases/latest) の **Assets** から、ファイル名が `-universal.zip` で終わるZIPをダウンロードします。
2. ZIPを開き、`ScrollSnap.app` を「アプリケーション」に移動して起動します。
3. 初回は「サンプルで編集を試す」で操作を確認できます。実際の画面を撮影するには、macOSの画面選択で撮影対象を選びます。

配布版はアドホック署名で、Appleの公証は受けていません。macOSが起動を制限する場合は、[ソースからのビルド](#ビルド)も利用できます。配布ZIPのSHA-256はリリースページに記載しています。

## スクロール撮影

「スクロール撮影」を押し、撮りたい部分をドラッグで囲みます。周囲が暗くなり、操作パネルに案内が出たら、選択範囲内でゆっくりスクロールします。上にも下にも進めます。すでに撮った範囲を通過しても、画像は重複しません。画像の高さを確認し、「完了」でプレビューを開きます。

| 操作 | キー |
| --- | --- |
| スクロール撮影の開始・完了 | ⌃⌥⌘S（ほかのアプリと競合しない場合） |
| 範囲選択の取り消し | Esc |
| 編集を元に戻す | ⌘Z |
| コピー | ⌘C |
| PNG保存 | ⌘S |

プレビューで赤枠、矢印、黒塗り、切り抜きのいずれかを選び、画像上をドラッグします。保存せずにプレビューを閉じると、撮影した画像は破棄されます。

## 権限とプライバシー

撮影・結合・編集はMac内で完結します。アカウント登録、ネットワーク通信、音声収録、アクセシビリティ権限は不要です。コピーした画像はmacOSのクリップボードに渡るので、クリップボード履歴やデバイス間の共有設定にはご注意ください。

毎回の画面選択を省くには「システム設定」→「プライバシーとセキュリティ」→「画面収録とシステムオーディオ録音」でインストールしたScrollSnapを許可し、再起動します。更新後にオンのまま許可が認識されないときは、一覧のScrollSnapだけを削除し、現在のアプリを「＋」から追加し直してください。

## うまくつながらないとき

- 動画、固定メニュー、スクロールバーを範囲から外し、前の画面が残るようにゆっくり動かしてください。重なり不足が出たら少し戻します。
- 空白が続く画面、繰り返し模様、表示内容が頻繁に変わるページでは、正しく合成できない場合があります。
- 操作パネルが表示されない場合はメニューバーから完了または中止できます。画像の上限は6,400万ピクセルまたは高さ60,000ピクセルです。

## ビルド

macOS 15.2以降のSDKを含むXcode（16.2以降）を使います。外部パッケージは不要です。

```sh
git clone https://github.com/secondloop-co-jp/ScrollSnap.git
cd ScrollSnap
./test.sh
./build.sh
open .build/ScrollSnap.app
```

両方のCPUに対応する場合は `./build.sh --universal` を実行します。署名用の証明書がある場合は、環境変数 `SCROLLSNAP_SIGN_IDENTITY` で署名IDを指定できます。

## English

ScrollSnap is a local screenshot utility for macOS 14 or later, for Apple silicon and Intel Macs. It captures a region, a display, or a vertically scrolling page. No network access, account, microphone, or Accessibility permission is required.

Download the **universal ZIP** from [Releases](https://github.com/secondloop-co-jp/ScrollSnap/releases/latest), unzip it and move ScrollSnap.app to Applications. The app is ad-hoc signed and not notarized by Apple. If macOS blocks it, you can build locally using the commands above with Xcode 16.2 or newer.

The interface is in Japanese. Select **スクロール撮影** (scrolling capture), choose a display if prompted, drag a rectangle and scroll slowly up or down. Select **完了** (finish) to edit. Use **⌘C** to copy or **⌘S** to save a PNG. **中止** cancels capture. Long blank areas, animation and repeating patterns can make stitching unreliable.

Licensed under the [MIT License](LICENSE).
