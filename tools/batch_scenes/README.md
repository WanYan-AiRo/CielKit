# CielKit Phase 3 ｜ 複数シーン一括編集

Godot 4.7.2.stable.official.ed1daf0bf と Python 3.9 以降の標準ライブラリで動かす CLI 試作です。Linux x86_64 で検証しました。通常の実行はプレビューです。プレビューの識別値を指定したときに編集を適用します。

## 実測した変更

[デモの差分と警告](results/demo-preview.txt) ／ [適用ログ](results/demo-apply.txt) ／ [適用後の実効値](results/demo-reloaded.json) ／ [エディタ読込](results/demo-editor.txt)

|シーン|対象|編集前|編集後|確認したこと|
|---|---|---|---|---|
|Base.tscn|Badge.text|WAIT|READY|直接変更。隣の Other.text は WAIT|
|Shop.tscn|Badge.text|CLOSED|READY|直接変更|
|Child.tscn|Badge.text|WAIT|READY|親から継承。ファイルの書換えなし|
|Pinned.tscn|Badge.text|LOCKED|LOCKED|個別設定が優先|
|Screen.tscn|Card/Badge.text|WAIT|READY|Child のインスタンスにも波及|

共有の LabelSettings である shared.tres は直接参照元2件を警告に表示しました。指定した2つの .tscn だけが変わったことを、プロジェクトのファイルごとの SHA-256 で確認しました。5シーンすべてについて別プロセスでの読込、インスタンス化と、ヘッドレスエディタでの個別読込を確認しています。

Signal Garden では West.tscn と East.tscn のルートの z_index を既定値0から2へ変更します。計2ファイルを再読込し、操作再生の160ステップが変わらないことを確認します。

[サンプル差分](results/sample-preview.txt) ／ [適用](results/sample-apply.txt) ／ [実効値](results/sample-reloaded.json) ／ [エディタ読込](results/sample-editor.txt) ／ [自動検証一覧](results/verification.txt)

## 試し方

ZIPを展開し、この README のあるフォルダで実行します。demo は変更前の状態です。Python のパッケージ追加や Godot の再ビルドは不要です。

### Windows PowerShell

公式 Godot 4.7.2 のコンソール版を指定します。パスを手元に合わせてください。

~~~powershell
$Godot = "C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
py -3 -X utf8 .\tools\batch.py --godot $Godot --project .\demo --plan .\plans\badges.json
~~~

差分と WARN を読み、適用するときに直前の出力の最終行 PREVIEW の後ろにある64文字を貼り付けます。

~~~powershell
$PreviewId = Read-Host "PREVIEW の後ろの64文字"
py -3 -X utf8 .\tools\batch.py --godot $Godot --project .\demo --plan .\plans\badges.json --apply $PreviewId
~~~

### Linux

~~~sh
python3 tools/batch.py --godot godot --project demo --plan plans/badges.json
read -r preview_id
python3 tools/batch.py --godot godot --project demo --plan plans/badges.json --apply "$preview_id"
~~~

read の行で最初の実行結果の PREVIEW 値を入力します。適用時はソースと検証結果から識別値を再計算します。変更が入っていた場合はプレビューからやり直します。すでに指定値なら「変更なし」で終了します。

## 別のプロジェクトに使う

対象の project.godot があるフォルダを --project に渡します。プランは対象プロジェクト外の UTF-8 JSON ファイルに保存し、--plan で指定します。Godot 4.7.2 でインポート済みの信頼できるプロジェクトを使います。エディタの未保存変更は保存し、同時編集を止めてから実行してください。

~~~json
{
  "scenes": ["Base.tscn", "Shop.tscn"],
  "node": "Badge",
  "property": "text",
  "value": "READY"
}
~~~

- scenes はプロジェクト直下からの相対パスを / 区切りで列挙します。node は各シーンのルート相対パスです。ルートは . 、孫は HUD/Badge のように指定します。
- 1回につき、全ファイルに共通する1つのノードパス・プロパティ・値を指定します。保存対象の bool、int、float、String、Vector2 に対応し、Vector2 は [12.5, 80] と書きます。
- 一般ノードの既存の1行の値を置換できます。ファイル内にプロパティがない場合は、型宣言があるローカルノードに限って行を追加します。継承先やインスタンスの既存オーバーライドは変更できます。継承しているだけのノードに新たなオーバーライドを作る操作は停止します。
- Resource、スクリプト参照、サブリソース内部、複数行の値、ノードの改名や移動は対象外です。外部リソースの直接変更や label_settings:font_size のような指定は停止します。
- 実行成功は終了コード0、入力不正、識別値不一致、読込失敗などは2です。変更のある適用時には、プロジェクトの隣に一意のバックアップフォルダが作られます。元に戻す場合は、変更後の追加作業がないことを確認し、バックアップ内のファイルを同じ相対パスに戻してください。

## 検証方法と制限

1. 操作前にプロジェクトのコピーを一時領域に作ります。Godot の SceneState でノードの宣言順、継承関係、保存済み項目、配置したシーンを取得します。ResourceLoader.get_dependencies() で直接参照を列挙し、解決できる UID は現在のパスに変換します。
2. Python で対象のノード節と型を確認し、必要な行だけを変更します。別の Godot プロセスでコピー内の全 .tscn を再読込し、PackedScene.instantiate() の結果から指定プロパティの実効値を比較します。シーンごとに表示される「直接」「波及」が、ファイル差分だけでは分からない影響です。
3. 適用時にプレビューを再構築し、入力・差分・実効値が一致した場合に、バックアップ後に1ファイルずつ置換します。適用後のプロジェクトも新しいプロセスで再読込します。検証用コピーとの一致、依存関係と対象外ファイルのハッシュを検査します。エディタ個別読込は tests/verify.py の追加試験です。
4. 途中の書込み失敗と再検証失敗を模擬し、適用済みのファイルを復元できることを確認しました。書込み後に第三者の編集が検出されたファイルは上書きせず、要確認として表示します。複数ファイル全体の一括トランザクションはなく、強制終了や電源断ではバックアップからの手動復旧が必要です。

スキャンは .tscn 内の継承・配置と保存された直接参照が中心です。スクリプト内の preload()、動的生成、実行中の代入、外部リソースのさらに先にある全参照、描画上の影響は網羅しません。全シーンをインスタンス化するため、_init やセッターが動く場合があります。コピーはサンドボックスではありません。プロジェクト全体の複製と全シーン読込が必要で、対象外の壊れたシーンがあっても処理を止めます。.godot はコピーに含み、キャッシュとバージョン管理領域はファイル一致の判定から除きます。標準的な Godot のテキスト保存形式を想定した最小試作です。

## 検証の再実行

このディレクトリで実行します。試験は一時コピー上で動きます。--out は未使用の出力先です。--sample を省くと内蔵デモだけを検証します。

~~~sh
python3 tests/verify.py --godot godot --out ../../../batch-results --sample ../../examples/sample
~~~

## 本体改造の判断

今回の範囲は CielKit のツールで完結しました。Godot の標準 API で依存関係と実効値を確認でき、対象行の編集には外部ツールを使えます。エディタ上で未保存の複数シーンを一度に編集し、一括で Undo する機能を求める段階では EditorPlugin の実証が次の検討対象です。

[SceneState](https://docs.godotengine.org/en/4.7/classes/class_scenestate.html) ／ [ResourceLoader](https://docs.godotengine.org/en/4.7/classes/class_resourceloader.html) ／ [PackedScene](https://docs.godotengine.org/en/4.7/classes/class_packedscene.html)
