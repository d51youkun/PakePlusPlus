# PakePlusPlus

Webサイト・単一HTML・distフォルダを iPhone / iPad アプリに変換する **PakePlus 互換** ビルダーアプリです。
**VIP（スポンサー）限定機能を含む全機能が、制限も課金もなく使えます。**

- 対応: iOS 17+、iPhone / iPad ユニバーサル
- 出力: 未署名IPA（AltStore / SideStore / LiveContainer などで再署名してインストール）
- アプリ内から直接IPAを出力可能。設定JSONの読み書きでプロジェクトを持ち運べます。

## ダウンロード

- GitHub Releases の最新 `build-*` から `PakePlusPlus.ipa` を直接ダウンロードできます。
- Cloudflare Worker 公開時: トップページのボタンから直接ダウンロード、`/download` で最新IPAへリダイレクト、`/apps.json` が AltStore / LiveContainer 用ソースになります（`worker/worker.mjs`）。

## 機能対応表（PakePlus → PakePlusPlus）

| PakePlus の機能 | PakePlusPlus | 備考 |
|---|---|---|
| URLからアプリ化 | ✅ | https自動補完 |
| 単一HTMLファイル | ✅ | ファイル取り込み対応 |
| distフォルダ（静的サイト） | ✅ | フォルダ丸ごと取り込み |
| プロジェクト作成・複製・削除 | ✅ | **無制限** |
| アプリ名・バンドルID・バージョン設定 | ✅ | バージョンコードも |
| 非公開プロジェクト（VIP） | ✅ 解放 | 課金なし |
| カスタムアイコン | ✅ | 角丸オプション |
| スプラッシュ画面（VIP） | ✅ 解放 | 画像・秒数・背景色 |
| 没入モード / フルスクリーン | ✅ | |
| ナビバー / プログレスバー表示切替 | ✅ | |
| テーマカラー / 背景色 | ✅ | HEX指定 |
| 画面の向き（縦・横・自由） | ✅ | |
| 端末プレビュー（iPhone/iPad/Desktop/カスタム） | ✅ | カスタム幅・高さ対応 |
| カスタムUserAgent | ✅ | プリセット＋自由入力 |
| 画面を常にオン | ✅ | |
| 前回ページの復元（ウィンドウ永続化） | ✅ | |
| 単一インスタンス | ✅ | iOSでは標準動作として保持 |
| 外部リンクをブラウザで開く | ✅ | |
| ダウンロード機能 | ✅ | WKDownloadDelegate |
| ファイルアップロード | ✅ | |
| カスタムヘッダー | ✅ | 初回ロードに付与 |
| ポップアップブロック | ✅ | |
| JS注入（開始時 / 終了時） | ✅ | |
| CSS注入 | ✅ | |
| 要素フィルタ（セレクタ非表示） | ✅ | |
| jQuery注入 | ✅ | jQuery 3.7.1 同梱（MIT） |
| JSブリッジ | ✅ | `window.PakePlus` / `window.__PAKEPLUS__`、Tauri互換スタブ `window.__TAURI__` |
| 権限設定（カメラ/マイク/写真/位置） | ✅ | 設定JSONへ記録 |
| デバッグモード（コンソール表示） | ✅ | Webインスペクタ＋ログ収集 |
| 高度なJSON設定 | ✅ | 書き出し時にマージ |
| 設定のエクスポート / インポート | ✅ | PakePlus形式と互換のJSON |
| IPA出力 | ✅ | **アプリ内蔵の出力機能**（未署名） |
| クラウドビルド | ✅ | 本リポジトリの GitHub Actions |

## JSブリッジAPI

Webページ側から以下が使えます。

```js
PakePlus.download(url)
PakePlus.openExternal(url)
PakePlus.share(text, url)
PakePlus.copy(text)
PakePlus.toast(message)
PakePlus.haptic()
PakePlus.getAppInfo() // 'pake-app-info' イベントで返却
PakePlus.print()
```

## ビルド方法（開発者向け）

XcodeGen でプロジェクトを生成し、未署名でビルドします。

```sh
brew install xcodegen
xcodegen generate --spec project.yml
xcodebuild build -project PakePlusPlus.xcodeproj -scheme PakePlusPlus \
  -sdk iphoneos -destination 'generic/platform=iOS' -configuration Release \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

GitHub Actions（`.github/workflows/build.yml`）が自動でIPA化し、Releases（タグ `build-<番号>`）に公開します。

## 同梱ライブラリ

- jQuery 3.7.1 (MIT License, OpenJS Foundation) — `PakePlusPlusApp/jquery.min.js`
