# CielKit v3 公開版 ｜ Godot 4.7.2

CielKit は、Godot のゲームに追加できる5つのアドオンと、診断・操作再生・撮影・差分確認に使える開発ツールです。**Signal Garden** は、この配布物だけで操作と画面変化を再現できる小さな2Dサンプルです。起動直後からFPSを記録したい場合だけ、計測用エンジン **SunEngin** を別に用意します。

[検証結果](CielKit-Public-検証結果.md) ｜ [設計書v3](CielKit_設計v3.md) ｜ [Windows確認票](Windows実機チェック.md) ｜ [SunEnginの準備](tools/fps/README.md) ｜ [MITライセンス](LICENSE)

![4つの中継点を巡るサンプル。2か所が点灯した場面](evidence/capture/tick_081.png)

## まずサンプルを動かす

公式 Godot 4.7.2 と Python 3.9 以上を使います。下の例は展開した CielKit 直下で実行し、出力先はキット外の新しい場所を指定してください。Godot のパスは手元のものに置き換えます。通常の自動試験には追加の Python パッケージは不要です。撮影には描画できる画面、画像の比較には Pillow が必要です。

~~~powershell
$G = "D:\Godot\Godot_v4.7.2-stable_win64_console.exe"
$P = "../garden"
$O = "../garden-runs"
py -3 cielkit.py prepare --project $P --fixtures
py -3 cielkit.py doctor --project $P --godot $G --out $O
py -3 cielkit.py test --project $P --godot $G --out $O --trace
py -3 cielkit.py capture --project $P --godot $G --out $O
~~~

Linux では次のように実行します。

~~~sh
G=/path/to/Godot_v4.7.2-stable_linux.x86_64
python3 cielkit.py prepare --project ../garden --fixtures
python3 cielkit.py doctor --project ../garden --godot "$G" --out ../garden-runs
python3 cielkit.py test --project ../garden --godot "$G" --out ../garden-runs --trace
python3 cielkit.py capture --project ../garden --godot "$G" --out ../garden-runs
~~~

- **自分で遊ぶ**　作業コピーの project.godot を開いて F5。矢印キーでロボットを動かし、4つのライトを点灯すると ALL LINKED と表示されます。絵はGDScriptと図形で描いています。
- **再生を確認する**　出力先の日時別フォルダにある result.json の7判定と160件の履歴を確認します。撮影では5枚のPNGと replay.avi ができます。配布用には [MP4](evidence/capture/replay.mp4) に変換しました。再撮影時は capture に `--baseline 前回の日時別フォルダ` を付けると difference.json と差分画像を生成します。
- **自作ゲームで使う**　prepare はサンプルの複製専用です。doctor は信頼できるプロジェクトのコピーを指定します。test / capture ではゲーム側で再生用の SceneTree スクリプトを作り、[既定プロファイル](profiles/sample/profile.json) に倣って script と capture_ticks を記述した JSON を `--profile` に渡してください。判定と撮影の契約は [設計書](CielKit_設計v3.md) にあります。

## 5アドオンの統合デモ

1. ZIPを展開し、公式 Godot 4.7.2 で **`game/project.godot`** を開きます。ZIPの外側や `tests/suites` は開きません。フォントの取り込みを待ち、エディタへの埋め込みを解除して F5 で独立起動します。
2. 設定画面でBGMと効果音を調整し、ジャンプの Space を選んで J を押し「保存して閉じる」。J を押すとジャンプと表示されます。Esc／パッド Start で設定を再表示できます。キー入力待ちでの Esc は待機だけを取り消します。
3. 「進行を保存 ＋1」と「下余白 ＋12 px」を押して終了し、再起動します。ゲーム進行、音量とキー、常駐設定の3領域が個別に復元されます。デモIDは `v3_demo` です。
4. 「クリック透過」は背面の安全な空白で試します。ウィンドウの上端にカーソルを1秒置くか、フォーカスがあれば Esc で解除できます。10秒で自動解除し、次回へ持ち越しません。デモは常駐設定の一部を表示します。トレイ等の機能と制限は設計書を参照してください。

![統合デモ](evidence/addons/integrated.png)

## v3の回帰試験

`CielKit` 直下で実行します。Windowsでは公式コンソール版、Linuxでは実行可能な公式エディタの絶対パスを指定してください。出力先はキット外の未使用フォルダにします。標準試験はPython 3.9以上の標準ライブラリだけで動きます。

~~~powershell
$G = "D:\Godot\Godot_v4.7.2-stable_win64_console.exe"
py -3 cielkit.py verify-all --godot $G --out "../v3-check"
py -3 cielkit.py addons-test --only integration --godot $G --out "../v3-cross"
~~~

~~~sh
python3 cielkit.py verify-all --godot /path/to/godot --out ../v3-check
python3 cielkit.py verify-all --godot /path/to/godot --out ../v3-screen --capture
~~~

| コマンド | 実行する範囲 |
|---|---|
| `verify` | サンプルの診断・再生・遅延追跡・意味差分・一括編集と再読込を確認 |
| `addons-test` | 共通実装を各試験用の一時プロジェクトへ配置し、5件の回帰と同時利用試験を実行 |
| `addons-test --only 名前` | SaveManager、AudioManager、InputHelper、UIComponents、DesktopResident、integration から1つ |
| `verify-all` | Phase 4、Signal Gardenへの5件追加前後の比較、全アドオン試験を順番に実行。FPS実測は別途 |
| `--capture` | 描画環境を使用。verify-all では Pillow も必要。無圧縮動画等のため出力先に余裕を確保 |

標準ではA層220件、撮影付きは222件です。今回の246件には使い捨ての Linux X11 環境専用の24件を含みます。通常のWindows実行ではその24件を計上しません。試験の違いは [検証結果](CielKit-Public-検証結果.md) を参照してください。

出力の `report.json` が全体の要約、`addons/summary.json` がA層の集計、`addons/integration.json` が横断試験です。失敗や欠測時は非ゼロ終了します。途中で止まった場合は直前のログを確認し、別の新規出力先で再実行してください。

## 既存ゲームへの追加

`game/addons/` の中のディレクトリを既存ゲームの `res://addons/` に配置します。以前の個別版を導入済みならプロジェクトのコピーで差分を確認し、同じアドオンを二重に置かないでください。ゲーム進行の例を使うときは `game/demo/player_schema.gd` も同じ相対パスでコピーします。

~~~gdscript
extends Node
const Runtime = preload("res://addons/ciel_kit/runtime.gd")
const Schema = preload("res://demo/player_schema.gd")
var kit := Runtime.new()

func _ready() -> void:
    add_child(kit)
    var state := kit.start("my_game", Schema.VERSION, Schema.decode)
    if not state.ok:
        push_error(state.status)
        return
    # 初回は empty。破損・復旧は領域別に通知する。
    for part in [state.data.settings, state.data.desktop]:
        if part.status not in ["ok", "empty", "disabled"]:
            push_warning(part.status)
    kit.open_settings()
~~~

- 通常のゲームは上の例のように常駐機能を無効にします。独立ウィンドウで使う場合だけ第4引数に true、任意の第5引数に通知領域用 Texture2D を渡します。背景透明を使う場合は `display/window/per_pixel_transparency/allowed` を有効にして再起動し、`game/project.godot` の表示設定も確認してください。
- 既存のプレイヤーが参照する実体を `kit.player`、音声再生を `kit.audio` に揃えます。ゲーム進行の型は自作の検査関数へ置き換えます。設定画面が開いている間はゲーム固有の入力やタイマーも必要に応じて止めます。ゲーム全体のポーズは自動ではありません。
- 試聴は `kit.panel.preview_music` と `preview_effect` にゲーム側の音源を接続します。例は `game/demo/main.gd`。サブセットフォントはデモ用です。文言を増やす際は収録字種を確認してください。
- 書き出し時は `game/` のプロジェクトを対象にし、動的読み込みの `res://addons/ciel_ui/settings_panel.tscn` と両フォントを含めてください。最初は全リソースを含む設定を推奨します。試験・記録はゲーム外にあります。
- 以前の音声・入力単独設定を統合する場合は、統合スロットが空のときだけ旧アダプタで同一IDの設定を読み、画面で確認して保存します。Godotの `user://` が異なる別プロジェクトからの自動移行はありません。

## 個別ツール

下の PowerShell 例は冒頭の prepare を実行したコピーが対象です。

### AnimationTree の意味差分

~~~powershell
py -3 cielkit.py animation-export --project $P --godot $G res://cielkit/fixtures/before.tscn ../before.json Motion
py -3 cielkit.py animation-export --project $P --godot $G res://cielkit/fixtures/after.tscn ../after.json Motion
py -3 cielkit.py animation-diff ../before.json ../after.json
~~~

`Motion` はルートからの AnimationTree パスです。1個だけなら省略できます。出力は未使用の JSON を指定します。実際の比較では各版のプロジェクトを別々にインポートし、それぞれから出力します。単体の StateMachine リソース同士も比較できます。`--json` は機械処理用、`--check` は差分ありで終了コード1、入力不正は2です。表示のスクロールや内部 ID を除き、経路に影響し得る座標や遷移順を記録します。対応範囲は StateMachine、Animation、BlendSpace1D などに限定しています。

### 遅延呼び出しの登録元を確認

`prepare` 済みの Signal Garden では `test --trace` または `capture --trace` が再生開始を追跡します。既存のプロジェクトでは `tools/deferred_trace/cielkit/deferred_trace.gd` を `res://cielkit/` へコピーし、調べたい予約を次の形に置き換えます。

~~~gdscript
const Trace = preload("res://cielkit/deferred_trace.gd")

func submit(receiver) -> void:
    Trace.defer(receiver.update_slot, [3])
~~~

`CIEL_QUEUE` の ID で登録行と実行記録を結びます。共通 CLI は追跡記録を `deferred.json`、操作判定を `result.json` に分けます。対象はメインスレッド上の置き換えた処理です。`returned` は同期部分の復帰を示します。最初の await より後の完了やエラーはこの追跡範囲の外です。ゲーム固有の追跡には GDScript の置き換えを使います。`--trace` の自動判定は Signal Garden 用です。

### 複数シーンをプレビューしてから編集

~~~powershell
$Plan = "tools/batch_scenes/plans/sample.json"
py -3 cielkit.py batch --project $P --godot $G --plan $Plan
~~~

`West.tscn` と `East.tscn` のルートの `z_index` を 2 にする例です。ファイル差分、継承先やインスタンスへの波及、外部参照の警告を確認します。ここまでで対象ファイルは変わりません。適用する場合のみ、末尾の PREVIEW に続く64桁の値を入力します。

~~~powershell
$Id = Read-Host "確認した PREVIEW の64桁を入力"
py -3 cielkit.py batch --project $P --godot $G --plan $Plan --apply $Id
py -3 cielkit.py test --project $P --godot $G --out $O
~~~

事前に保存して同時編集を止めます。確認後に入力が変わると適用を拒否します。適用時に隣のフォルダへ対象ファイルをバックアップし、再読込で実効値を照合します。戻す場合は適用後の別の編集がないことを確認し、バックアップから同じ相対パスへ戻します。1回の対象は共通のノードパス・プロパティ・値1組です。bool、int、float、String、Vector2 に対応します。外部 Resource の直接編集や、継承しただけのノードへの新規上書きは停止します。

### 起動時FPSを計測する

[SunEngin のビルド・配置・計測手順](tools/fps/README.md) に従い、キット外で実行ファイルと同名の SunEngin.pck を作成します。生成には `fps-pack --sample` を使います。配布物には疎通確認用の probe.pck だけを収録しています。以前の実行ファイルを使う場合も、対応する template_debug のみを新しいフォルダに配置します。

### 個別試験を再実行する

~~~sh
python3 cielkit.py animation-test "$G"
python3 cielkit.py trace-test "$G" --out ../trace-check
python3 cielkit.py batch-test --godot "$G" --sample examples/sample --out ../batch-check
~~~

詳細は [AnimationTree](tools/animation_tree/README.md)、[遅延追跡](tools/deferred_trace/README.md)、[一括編集](tools/batch_scenes/README.md) を参照してください。実行ログにはローカルパスやマシン情報が残ることがあります。作業コピーや生ログは配布物の外に置いてください。

## ライセンス

CielKit のコードと Signal Garden は [MIT](LICENSE) です。フォントは各フォルダの [OFL](game/addons/ciel_ui/fonts/OFL.txt) と [試験用フォントのOFL](tests/suites/DesktopResident/demo/fonts/OFL.txt) を参照してください。SunEngin のベースである Godot と関連コンポーネントの著作権・ライセンス文は [tools/fps/licenses](tools/fps/licenses/) に収録しています。実行ファイルはこの軽量版に含めていません。

## 隔離X11試験の再現条件

この試験はマウス入力の送信、画面全体の撮影、解像度・仮想モニターの変更を伴います。普段のデスクトップでは実行しないでください。専用の使い捨てLinux環境で、Xorg dummyのDUMMY0を主画面1280×720、ほかの出力を無効とし、1024×768モードと仮想2画面分の領域を用意します。Xfwm4の合成表示、XTEST、xrandr、xprop、xwininfo、ImageMagickのimport、Pillowを使います。条件が整った隔離環境だけで以下を実行します。

~~~sh
CIEL_DISPOSABLE_X11=YES python3 cielkit.py verify-all --godot "$G" --out ../garden-x11 --capture --x11-lab
~~~
