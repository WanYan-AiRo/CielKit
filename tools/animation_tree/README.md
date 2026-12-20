# CielKit Phase 3 ｜ AnimationTree の意味差分

Godot 4.7.2.stable.official.ed1daf0bf、Linux x86_64、ヘッドレスで実証。必要なものは公式エディタの実行ファイルと Python 3.9 以降です。Python は標準ライブラリだけを使います。SunEngin やエクスポートテンプレートは不要です。

## まず結果を見る

- [日本語の差分](examples/diff.txt) と [機械処理用の差分](examples/diff.json)
- [変更前のスナップショット](examples/before.json) と [変更後](examples/after.json)
- [検証ログ](examples/verification.log)

このプロジェクトの demo は比較用に作った最小例です。画面やキャラクターの素材は含みません。通常起動のメインシーンは設定していません。

|比較したもの|結果|
|---|---|
|before.tscn と after.tscn|13件。ノード3、遷移6、パラメータ4。期待した項目の集合と件数が一致|
|同じシーンを再出力、ツリーをパス指定|JSON がバイト単位で一致|
|panned.tscn でグラフのスクロール位置と内部IDを変更|差分0件|
|external.tscn で tree_root を外部 machine.tres に変更|差分0件。単体 .tres からも同じマシン構造を抽出|
|保存した blend_position だけを変更|パラメータ1件|
|route_a.tres と route_b.tres で A の座標だけ変更|座標1件。実際に travel("Goal") の最初の経由先が A → B に変化|
|tie_ab.tres と tie_ba.tres で同優先度の2本の自動遷移を逆順に登録|順序1件。再生時に選ばれた状態は B → A|
|ツリーが複数で指定なし、パス不正、未対応状態、シーンと単体リソースの混在|終了コード2。差分なしとは区別|

## 同梱データを試す

ZIPを展開し、project.godot のあるフォルダで実行します。次の PowerShell 例は Windows 用の呼び出し例です。Godot のパスは手元の公式 4.7.2 コンソール版に合わせます。差分を見るだけなら3行目以降のうち diff_tree.py の行だけで済みます。

~~~powershell
$Godot = "C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
& $Godot --headless --path . --script res://tools/export_tree.gd -- res://demo/before.tscn res://examples/before.json Motion
& $Godot --headless --path . --script res://tools/export_tree.gd -- res://demo/after.tscn res://examples/after.json Motion
py -3 -X utf8 .\tools\diff_tree.py .\examples\before.json .\examples\after.json
py -3 -X utf8 .\tests\verify.py $Godot
~~~

Linux での再現例です。godot が PATH にない環境では絶対パスを使います。

~~~sh
godot --headless --path . --script res://tools/export_tree.gd -- res://demo/before.tscn res://examples/before.json Motion
godot --headless --path . --script res://tools/export_tree.gd -- res://demo/after.tscn res://examples/after.json Motion
python3 tools/diff_tree.py examples/before.json examples/after.json --json
python3 tests/verify.py godot
~~~

verify.py は一時プロジェクトでシーンとリソースを作成し、別プロセスで読み直します。挙動の試験では AnimationPlayer に空のアニメーションを登録し、AnimationTree.advance(0.016) で再生を進めて get_current_node() を読みます。再生先の選択を検証しています。テスト実行時は Python の -O を使わないでください。

## 自分のプロジェクトの2版を比較する

1. 旧版と新版を別フォルダに用意します。参照先も各版のものを揃えます。インポートが必要なプロジェクトでは各版の公式エディタで事前にインポートを済ませます。
2. 各版を --path で指定し、同じ抽出スクリプトを絶対パスで呼び出します。入力はその版の res:// パス、出力は書き込み先の既存フォルダにある別々の .json パスです。各回の終了コードとエラー出力を確認します。失敗した回は前の出力を流用しません。
3. 最後の引数はシーンルート相対の AnimationTree のノードパスです。例えば Body/Motion、ルート自身なら . です。シーンに1つだけなら省略できます。単体の .tres はパス指定を省きます。

~~~powershell
$Export = (Resolve-Path .\tools\export_tree.gd).Path
$Old = Join-Path $PWD "old.json"
$New = Join-Path $PWD "new.json"
& $Godot --headless --path "C:\Work\old" --script $Export -- res://Hero.tscn $Old Body/Motion
if ($LASTEXITCODE -ne 0) { throw "Old snapshot failed" }
& $Godot --headless --path "C:\Work\new" --script $Export -- res://Hero.tscn $New Body/Motion
if ($LASTEXITCODE -ne 0) { throw "New snapshot failed" }
py -3 -X utf8 .\tools\diff_tree.py $Old $New --check
~~~

通常の比較は差分の有無にかかわらず成功時0です。--check では差分あり1、差分なし0、入力エラー2。--json は追加・削除を含む各項目の詳細を返します。シーンの読込には PackedScene.instantiate() を使います。ゲームのシーンツリーには追加しませんが、リソース読込やスクリプトの初期化は発生し得るため、信頼できるプロジェクトで使います。

## 抽出と比較の仕組み

- tools/export_tree.gd は Godot 自身の ResourceLoader でリソース参照を解決します。マシンを get_node_list() と get_node() で再帰的にたどり、get_transition_from/to() と get_transition() で遷移を取り出します。JSON のキーをソートし、保存時のサブリソースIDやグラフのスクロール量を捨てます。書き戻しは行いません。
- 状態は所属マシン内の名前、遷移は所属マシンと始点・終点で対応付けます。4.7.2 は同じ始点・終点の重複を禁止します。名前変更や接続先の差し替えは削除と追加で表します。新規・削除ノード内の設定は親の1件にまとめます。同じ遷移に複数の設定変更があればフィールドごとに数えます。
- 遷移の条件、式、優先度、切替方式、自動遷移モード、リセット、ループ終了、クロスフェード秒数と Curve の制御点等を収録。条件名の変更は遷移1項目と、対応する parameters/conditions の増減に現れます。13件はレビュー項目の数です。
- AnimationTree の get_property_list() から保存対象の parameters/ を取得します。単体 .tres からは各シーンに保存された初期値を取得できないため、単体同士ではグラフだけを比較します。実行中の playback や現在再生時刻は比較対象外です。
- travel() の探索は状態間の距離を使います。自動遷移の条件が同時に成立した場合、同優先度では後の候補が選ばれ得ます。座標と始点ごとの登録順を独立して表示し、追加・削除で残りの番号がずれただけの場合は順序変更に数えません。座標差や順序差のすべてが再生結果を変えるとは限りません。

## 適用範囲と次の判断

この試作では既存の保存形式と公開APIで抽出・比較・挙動確認まで完了しました。CielKit の外部ツールとして維持できます。エンジン改造を再検討する場面は、改名をまたぐ永続識別子を本体が発行・維持する設計や、内部の経路コストを逐次記録する診断が必要になったときです。

対応範囲は StateMachine ルート、入れ子の StateMachine、AnimationNodeAnimation、BlendSpace1D、Start/End。BlendSpace1D の点は配列順で比較します。BlendTree・BlendSpace2D・独自スクリプト付きの状態は未対応です。アニメーションクリップ本体のキー、スクリプト内の条件式の意味、実行中に設定される値、ゲーム全体の挙動の同値性は比較しません。フィールドの比較は値の一致を使い、浮動小数点の微差も表示します。

## 参照先

- [Godot 4.7 AnimationNodeStateMachine](https://docs.godotengine.org/en/4.7/classes/class_animationnodestatemachine.html)
- [Godot 4.7 AnimationNodeStateMachinePlayback](https://docs.godotengine.org/en/4.7/classes/class_animationnodestatemachineplayback.html)
- [4.7.2 経路選択の距離計算](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/animation/animation_node_state_machine.cpp#L581)
- [4.7.2 自動遷移の優先度比較](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/animation/animation_node_state_machine.cpp#L1105)
- [4.7.2 遷移の重複チェック](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/animation/animation_node_state_machine.cpp#L1571)
