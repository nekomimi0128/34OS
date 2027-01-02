# 34OS

[English](README.en.md) / [公式サイト](https://34os.nekomimi0128.com)

**バカ軽いOS。**

クソ重い最近のOSへの腹いせで作っている、個人開発の軽量Linuxディストリビューション。
名前の由来は「サンヨン = 3・4」。

![Astroデスクトップ](docs/screenshot-astro.png)

**v2.2「TopNumber」は2026年12月25日 20:34に公開しました。** ISOは613.31MiB（34os-v2.1ab.iso）です。ダウンロード: https://github.com/nekomimi0128/34OS/releases/tag/v2.2 公開直後、窓の杜ダイジェストニュース（2026年12月25日）の一番上に掲載されました: https://forest.watch.impress.co.jp/docs/digest/2168311.html

## 34OSにしかないもの

- **コマンドの表舞台と裏舞台** — 日常コマンドだけをPATHに出し、残りは裏に隠す。裏舞台のコマンドを打つと「そのコマンドは表舞台にはありません。sudoをつけると引っ張り出せます」と日本語で案内する。aptで入れたコマンドは自動で表舞台に上がる
- **USBを抜くと停止画面** — ライブ起動中にUSBメモリを抜くと、黒い停止画面で理由とエラーコードを表示する
- **エラーは日本語** — コマンドが無い、表舞台に無い、タイプミスの候補まで日本語で出す
- **34man** — manページを早見表形式で読む独自マニュアル
- **自作デスクトップ「Astro」** — 自作ウィンドウマネージャ。左端のアイコン列と日本語ラベル、蒸気機関車の壁紙。Fluxboxはフラグ起動で残してある
- **613.31MiBで全部入り** — Firefox、自作タイプライター、電卓、書庫、設定アプリ、Mozc日本語入力まで入れてこのサイズ

![停止画面](docs/screenshot-bsod.png)

## 特徴

| 項目 | 内容 |
|---|---|
| 土台 | Ubuntu 24.04 LTS（debootstrap最小構成） |
| ISOサイズ | 613.31MiB（v2.2、ISOファイルは34os-v2.1ab.iso）。v2.1nでは562MiBまで切り詰めた |
| GUI / CLI | 両対応。`gogui` でGUI、`gocli` でCLIに戻る |
| インストール | 通常／CLIのみ／GUIのみの3形態。インストール後はインストーラーが自分を消す |
| ブート | UEFI／BIOS両対応。Secure Boot有効のまま起動可能（Microsoft署名済みshimと署名済みGRUB） |
| ブラウザ | Firefox（Mozilla公式.deb。snapは使わない） |
| 日本語 | ロケールは日本語のみ。Mozc標準搭載（fcitx5-mozc） |
| パッケージ管理 | apt。コマンドの使い心地はUbuntuと同じ |

軽さの稼ぎ方はコマンドを削ることではなく、ロケール・ドキュメント・余分なものを削ぎ落として、ファイルシステムをSquashFSで圧縮すること。

## ダウンロードと起動

1. [Releases](https://github.com/nekomimi0128/34OS/releases) からISOをダウンロードする（SHA256も各リリースに記載）
2. RufusのDDモード、またはVentoyでUSBメモリに書き込む
3. USBから起動する。Secure Bootは有効のままでよい
4. ライブセッションのデスクトップからインストーラーを起動すると、HDD/SSDへインストールできる

ライブセッションのログインは、ユーザー名 `user`、パスワード `live`。

ライブ起動中は、終了するまでUSBメモリを抜かないこと。抜くと停止画面が出る（仕様）。

## 動作環境

- x86_64 PC（UEFI／BIOS）
- 実機確認済み: dynabook T350/56AB（初代Core i5-460M、RAM 4GB）、NEC CoBoC（Intel第8世代Core、Secure Boot ON）、Mouse Computer MB-C100E2N-S64
- 32bit版（i386）はv2.2公開後に作成予定。実験版はReleasesにある

## 既知の問題

- 実機によってはUSBを抜いても停止画面が出ない場合がある（対策中）
- 正式版v2.2では、Intel Wi-Fi搭載機でWi-Fi機器が認識されない場合があります（回避手順は下記）。直下リンクを戻し、`wifi` コマンドによる接続案内を加えたv2.3dをPre-releaseとして公開しています。Wi-Fiで困っている方は、正式版ではない点にご注意のうえ、そちらもお試しください。CF-S8でのSSID一覧・接続確認は継続中です。回避手順: /lib/firmware/intel/iwlwifi/ にある対応する iwlwifi-*.ucode.zst を /lib/firmware/ 直下へコピーして iwlwifi を再読み込みすると、Let's note CF-S8（iwlwifi-5000-5.ucode.zst）ではWi-Fi機器として認識されることが実機で確認できている。Wi-Fiドングルの一部でもfirmwareが不足する場合がある（対策中）
- NTPが動かず時計の手動設定が必要な場合がある（対策中）

不具合報告は [Issue](https://github.com/nekomimi0128/34OS/issues) へ。機種名があると助かる。

## コマンド

日常コマンドは厳選して表舞台に出す方針。

```
cd / ls / cat / man / nano / history / sudo / apt / help
mkdir / rm / mv / cp / grep ...
```

独自コマンド:

| コマンド | 意味 |
|---|---|
| `gogui` | GUIを起動する（標準はAstro、`~/.34os-fluxbox` がある場合はFluxbox） |
| `gocli` | GUIを落としてCLIに戻る |
| `browser` | ブラウザを開く |
| `img` | 画像を表示する（feh） |
| `play` | 動画を再生する（mpv） |
| `help` | 使えるコマンドの一覧と説明を出す |
| `install34` | ライブセッションからHDD/SSDへインストールする |

システム内部が使うコマンドは消さない（消すと起動やaptが壊れるため）。
「見せない」のはPATHの制御で実現する。

## ステータス

初の製品名付きリリース **v2.2「TopNumber」**（34OS Hachiroku-Rail TopNumber）を **2026年12月25日 20:34** に公開した。2.1x系統を実機テストで仕上げた最終ビルドv2.1abを、そのままv2.2としたもので、標準セッションは独自UI「Astro」、Fluxboxは ~/.34os-fluxbox フラグ起動のみ。

これまでの経緯：

- **v1**: dynabook（初代Core i5）で実機起動に成功
- **v1.1**: 完成。QEMU検証オールクリア
- **v1.2**: インストーラ `install34` を搭載
- **v2**: GUIパックを実装
- **v2.0.6**: 実機テストで見つかった問題の修正版
- **v2.1b〜v2.1e**: Astroの改善、Recovery画面と黒い停止画面、Secure Boot対応（v2.1e）
- **v2.1f〜v2.1g**: 実機検証で見つかった5件の問題を修正
- **v2.1h〜v2.1m**: 停止画面の検出強化、AstroのUSB警告修正、軽量化で675MiB、GUIのみ形態の修正
- **v2.1n**: 設定アプリ新設、停止画面5種、562MiBまで軽量化
- **v2.1o〜v2.1q**: linux-firmware明示導入、自作タイプライター同梱、インストール後にインストーラーが消えるよう修正
- **v2.1r〜v2.1ab**: 実機テストを繰り返して仕上げ。直接書き込んだUSBで起動できない機種への対策（GPT登録とEFIパーティションのFAT16化）、通常ユーザーでインストーラー install34 を起動できるよう権限と内部PATHを修正
- **v2.2「TopNumber」**: 2026年12月25日 20:34に公開

各版の詳細は [Releases](https://github.com/nekomimi0128/34OS/releases) にある。ISOが残っていない版は記録のみ公開している。

## バージョン表記について

末尾のアルファベット（b, c, d…）は「同じバージョンの修正差分」を表す記号で、新しいバージョンではない。無印が初版（暗黙のa）で、修正のたびにb, c, d…と進む。zまで行ったら次はaaになる。

番号の上がり方は、x（メジャー）が製品世代の交代や互換性を壊す大変更、y（マイナー）が新機能の節目。yは整数として数えるので、9の次は10になる（例: v2.9 → v2.10）。新機能の導入が原因で不具合が出た場合は、直前の正常版をそのまま再公開する緊急ロールバック版として「-r」を付ける（例: v2.1e-r）。

## ロードマップ

- **i386版**: v2.2公開後に作成
- **持ち運びエディション（2go）**: 正式リリース後の第1弾候補
- その先: 自宅サーバーへのインストール、DWServiceでのリモート運用

## ビルド

Ubuntu 24.04上でdebootstrap / squashfs-tools / grub / xorrisoを使ってISOを生成する。
版ごとのビルドスクリプトは `build/` にある（例: `build/build-v2.1s-ci.sh`）。壁紙とPlymouthテーマは `assets/`、Astro等のソースは `v21/`。記録のみだった旧版の再ビルドはGitHub Actionsの `rebuild-record-only` ワークフローで行う。

## 協力者募集（PR歓迎）

個人プロジェクトだが、協力者は歓迎する。特に募集中なのはこのあたり：

- **実機テスト**：手元のPCで起動・インストールしてみた報告（動いた／動かなかった、機種名があると助かる）
- **英語ロケールの追加**（現在は日本語のみ。方針として英語は有志に任せている）
- **軽量化**：ISOサイズ削減。ドライバを削ると実機で動かなくなるため、削る場所の見極めが課題

進め方はfork → Pull Requestで。コードでなくても、Issueでの相談・バグ報告だけでも歓迎する。

## クレジット

- 仕様・最終判断: N3（ねこみみ）
- 共同開発: 白鳳
- 実装: Muse
- 実機テスト協力: トミープロダクション

ライセンス：34OS本体はWTFPL（コピーレフト条項付き）。改変版を配布する場合は、同じ条件で公開すること。©MximizR/Nekomimi/sdsmyg

> Contributors welcome! Especially looking for: real-hardware test reports, English localization, and ISO size reduction. Fork & PR. License: WTFPL (copyleft variant) — if you distribute a modified version, publish it under the same terms.

## 詳細

仕様の詳細は [SPEC.md](SPEC.md) を参照。
