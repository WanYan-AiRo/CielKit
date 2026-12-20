# CielKit Phase 3 ｜ 遅延呼び出しを登録元まで追う

公式 Godot 4.7.2.stable.official.ed1daf0bf、Linux x86_64、ヘッドレスで検証しました。対象は GDScript からメインスレッドで予約した処理です。ゲームへの導入は [deferred_trace.gd](cielkit/deferred_trace.gd) の1ファイルと、調べたい予約箇所の置き換えで済みます。エンジンの再ビルドと Autoload 設定は不要です。

## 何が分かるか

[標準ログ](results/baseline.log) では、別のスクリプトから同じ関数を予約して同じ配列範囲外エラーを起こすと、2件とも update_slot の worker.gd 5行目を指します。標準ログだけから2件の予約箇所を区別する情報は得られませんでした。

[追跡ログ](results/traced.log) から抜粋しました。1行目は予約した場所、2行目は失敗した場所です。

~~~text
[Ciel #2] res://demo/menu.gd:9 (submit_traced) -> update_slot [error_logged]
  [Ciel #2] res://demo/worker.gd:5 (update_slot) | Out of bounds get index '3' (on base: 'Array')
[Ciel #3] res://demo/traced.gd:10 (_init) -> update_slot [error_logged]
  [Ciel #3] res://demo/worker.gd:5 (update_slot) | Out of bounds get index '3' (on base: 'Array')
~~~

## 導入

プロジェクトの res://cielkit/ に deferred_trace.gd をコピーします。通常は receiver.update_slot.call_deferred(3) または receiver.call_deferred("update_slot", 3) と書く箇所を、次の形に置き換えます。両方を実行すると二重予約になります。

~~~gdscript
const Trace = preload("res://cielkit/deferred_trace.gd")

func submit(receiver) -> void:
    Trace.defer(receiver.update_slot, [3])
~~~

メソッド名が文字列の場合は Trace.defer(Callable(receiver, "update_slot"), [3]) が使えます。引数なしは Trace.defer(receiver.validate) です。戻り値はこのプロセス内の予約番号です。元の call_deferred の戻り値に依存するコードでは戻り値を使う箇所も確認してください。

## 記録の読み方

1. 予約時に get_stack() の直上のフレームを取り出し、source、line、function、呼び出し先のメソッド名、ID、親IDを CIEL_QUEUE に出力します。引数そのものは記録しません。スタックを取得できなければ origin は空です。
2. Godot の call_deferred で実行用関数を予約します。実行前に Callable が有効か調べ、実行中だけ OS.add_logger() でエラー・警告を集めます。実行後にロガーを解除してから、読みやすい表示と CIEL_RESULT のJSONを出力します。Godot 本来のエラー表示も残ります。
3. CIEL_QUEUE と CIEL_RESULT の行頭を取り除くと各行がJSONになります。プロセスごとに id で対応させます。ログの出現順だけに頼ると標準出力と標準エラーが前後する場合があります。parent が0以外なら、その番号の処理が実行中に子を予約しています。子の実行は次のフレームまで待つとは限りません。
4. issues の reported_at はエンジンの報告位置、frames はスクリプトの呼び出し履歴です。push_error では reported_at がエンジン内部を指すため、人向け表示は frames の先頭を優先します。引数不足で関数に入れなかった場合は実行用関数の行を示します。

|結果|意味|
|---|---|
|returned|同期的な呼び出しが戻り、その間に対象となるエラー・警告の記録なし。非同期処理の完了は含まない|
|error_logged|実行中にそのメインスレッドでエラーを観測。push_error で処理が続いた場合も含む|
|warning_logged|警告のみを観測|
|skipped_invalid_target|実行時点で対象が解放済み、または Callable が無効で呼び出しを省略|

## 再現

展開した project.godot のあるフォルダで実行します。通常のゲーム起動は使いません。デモは故意にエラーを発生させます。

~~~sh
godot --headless --path . --script res://demo/baseline.gd
godot --headless --path . --script res://demo/traced.gd
python3 tests/verify.py godot --out local-results
~~~

Windows の実行例です。パスは手元の 4.7.2 コンソール版に合わせてください。Python 3.9 以降は自動検証にだけ使います。

~~~powershell
$Godot = "C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
& $Godot --headless --path . --script res://demo/traced.gd
py -3 .\tests\verify.py $Godot --out local-results
~~~

--out には新しいフォルダを指定します。省略すると一時フォルダで検証します。Godot は今回の例で実行時エラーがあっても終了コード0を返すため、検証側で想定したエラー・警告件数、予約行、実行行、ID、親子関係と対象外の混入を照合します。

- [全14項目の判定](results/verification.txt) と [構造化した記録](results/records.json)
- [二重予約・解放・引数不足など](results/edge_cases.log) では、親 #1 が予約した子 #8 の登録元が edge_cases.gd 22行目、失敗した箇所が worker.gd 5行目です。別スレッドと追跡対象外のエラーは混入しませんでした。
- [同じ行からの連続予約と await](results/boundary.log) では、同じ8行目から予約した #1 と #2 がそれぞれ正常復帰とエラーになりました。#3 が await で中断した後のエラーは標準ログだけに残ります。再開後に14行目で予約した #4 は親IDが0の別の処理です。

## ツールで足りる範囲とフォークの判断

Godot 4.7.2 の CallQueue::Message は Callable と種別・引数数等を保持し、引数は後続領域に置きます。登録したスクリプトの行を格納する欄はありません。実行時のログに予約フレームが出ない理由に対応しています。登録時点に情報を採取できる箇所なら、今回のファイルだけで追跡できます。

既存の call_deferred を一切書き換えず、エンジン内部からの予約も含めて横断的に追う場合は、キュー投入・実行の両方への計測追加がフォーク候補です。4.7.2 の push_callablep で予約情報とIDを保存し、flush で対応する実行に渡す方式が考えられます。今回このエンジン変更は実装していません。GDScript の呼び出し元が存在しない登録では、エンジン側でも別の識別方法が必要です。

## 制限

- この版の追跡区間は対象の同期呼び出しが戻るまでです。await 後の継続、既存の未置換の予約、CONNECT_DEFERRED、set_deferred は自動追跡しません。同期的に呼ばれた別の処理の診断も同じ区間に含むため、詳細は frames で確認します。
- メインスレッド以外からの予約は通常の遅延呼び出しに回して0を返します。実行時に別スレッドから届いたエラーを除外します。ロガーの登録と解除が他スレッドのログ出力と同時に発生する高負荷試験は未実施です。
- 実証は公式エディタのヘッドレス実行です。リリース版ではスタック取得に debug/settings/gdscript/always_track_call_stacks の有効化が必要です。トレースにはスタック採取・追加の関数呼び出し・ログ出力のコストがあります。
- 制御された最小プロジェクトで検証しました。Windows、実ゲーム、実機性能は未計測です。

## 参照

- [Godot 4.7 の get_stack](https://docs.godotengine.org/en/4.7/classes/class_@gdscript.html#class-gdscript-method-get-stack)
- [Godot 4.7 の Logger](https://docs.godotengine.org/en/4.7/classes/class_logger.html)
- [Godot 4.7 の Callable](https://docs.godotengine.org/en/4.7/classes/class_callable.html)
- [4.7.2 のメッセージ構造](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/core/object/message_queue.h#L83)
- [4.7.2 のキュー投入と実行](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/core/object/message_queue.cpp#L84)
