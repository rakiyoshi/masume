# Masume

WindowsのPowerToys FancyZonesの機能をmacOSで実現するアプリ。
MacsyZonesを使っていたが安定しないため自作している。**機能の数より配置の安定性を優先する。**

特に避けたい不具合: スナップ後、サイズが枠と一致した後にウィンドウの位置がズレる(MacsyZonesで発生)。

## コマンド

- テスト: `swift test`(macOSではXcodeが必要)
- アプリのビルド: `./scripts/bundle.sh`(macOSのみ。`dist/Masume.app` ができる)
- ログ: `log stream --level info --predicate 'subsystem == "dev.masume.app"'`

LinuxではPackage.swiftがアプリ本体を除外し、ZoneCoreだけをビルドする。Dockerで確認できる:

    docker run --rm -v "$PWD":/w -w /w swift:6.0 swift test --scratch-path /tmp/b
    docker run --rm -v "$PWD":/w -w /w swift:6.0 sh -c 'swiftc -frontend -parse Sources/Masume/*.swift'

後者は構文チェックだけで、型の誤りは見つからない。アプリ本体の検証にはMac実機が必要。

## 構成

- `Sources/ZoneCore`: OS非依存の判定ロジック。判断を伴う処理はここに置き、テストを書く
- `Sources/Masume`: macOSのAPIを呼ぶ薄い層(AppKit / Accessibility / Carbon)

座標はすべて左上原点(AX / CGと同じ)。Cocoa座標は `Screens` と `Overlay` の境界でだけ変換する。

## 崩してはいけない設計判断

- **位置を必ず最後に送る**(サイズ → 位置)。サイズ変更が位置を動かすアプリがあるため。位置だけのズレではサイズを送り直さない
- **配置後も見届ける**(`Settler`)。約0.3秒続けて一致するまで完了とせず、ズレたら直す。約1.5秒で諦める
- **新しい操作が始まったら補正をやめる**(`WindowMover.supersede`)。ユーザーの操作と取り合わない
- **mouseUpイベントに頼らない**。mouseDownだけイベントで受け、以降は60Hzで実際の状態を見る(`DragMonitor`)
- **AX呼び出しは専用キューだけで行う**。応答しないアプリでメインスレッドを止めない
- ドラッグ中の位置は `CGWindowList` から取る。対象アプリと通信しないため待たされない
- 画面情報はキャッシュしない。レイアウトの割り当てはディスプレイのUUIDで記憶する
- 非公開APIは使わない
- 壊れた設定ファイルを黙って上書きしない

MacsyZones(`Macsy.swift` の `resizeAndMoveWindow`、2d5ce44時点)は位置 → サイズの順で最大10回送り、
最終位置を確認せず、予約した再送も取り消さない。位置ズレの原因と推測しているが、実機では未検証。
参考に読むのはよいが、コードは流用していない。

## 現状

- ZoneCoreのテスト22件は成功(Linux、Swift 6.0)
- **アプリ本体はMacで未ビルド・未動作確認**。構文チェックのみ
- 「Masume」とバンドルID `dev.masume.app` は仮称。バンドルIDを変えるとアクセシビリティの許可がやり直しになる

## 次の作業

1. Macでビルドし、エラーがあれば直す
2. MacsyZonesでズレていたアプリで、位置ズレが起きないか確認する
3. レイアウト編集画面を作る(今はJSONを直接編集)

状況が変わったら、この2つの節を更新すること。
