# Masume

FancyZones風のウィンドウ配置ツール(macOS 13以降)。

## ビルドと起動

Xcode 15以降、または同等のCommand Line Toolsが必要です。

```bash
./scripts/bundle.sh && open dist/Masume.app
```

初回は「システム設定 → プライバシーとセキュリティ → アクセシビリティ」で Masume を許可してください。
再起動は不要です。MacsyZonesやRectangleなどは、競合を避けるため終了しておいてください。

証明書なしでビルドし直すと、許可がオンに見えても効かなくなります。その場合は次を実行し、許可し直してください。

```bash
tccutil reset Accessibility dev.masume.app
```

## 操作

| 操作 | 動作 |
|---|---|
| ドラッグ中に Shift | ゾーンを表示し、離した場所に配置 |
| ゾーンの境界付近で離す | 隣り合うゾーンを結合して配置 |
| Shift + Control を押しながら移動 | 押した時点のゾーンから現在のゾーンまでまとめて選択 |
| Control + Option + 矢印 | 隣のゾーンへ移動(端では隣のディスプレイへ) |

レイアウトはメニューバーのアイコンから、ディスプレイごとに選べます。

## 独自レイアウト

メニューの「設定ファイルを開く」で `layouts` に追加し、「設定を再読み込み」を選びます。
値は作業領域に対する割合(0〜1)で、原点は左上です。

```json
{ "id": "wide", "name": "7:3", "zones": [
  { "x": 0,   "y": 0, "width": 0.7, "height": 1 },
  { "x": 0.7, "y": 0, "width": 0.3, "height": 1 }
] }
```

## 不具合を調べるとき

```bash
log stream --level info --predicate 'subsystem == "dev.masume.app"'
```

## 構成

- `Sources/ZoneCore`: 判定ロジック。OS非依存で、`swift test` で検証できる
- `Sources/Masume`: macOSのAPIを呼ぶ部分
