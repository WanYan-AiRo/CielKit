# SunEngin で起動時の FPS を記録する

SunEngin は Godot 4.7.2 に [起動時のFPSパッチ](patch/4.7.2-print-fps-from-start.patch) を適用した計測用エンジンです。追加した `--print-fps-from-start` は最初の約1秒の集計から出力します。起動した瞬間の1フレームの所要時間は測れません。通常の `--print-fps` は最初の3集計を表示しません。

## 1. 実行ファイルを準備

軽量版は SunEngin の実行ファイルを含みません。パッチ適用済みの対応する template_debug を持っていれば、キットの外に新しいフォルダを作り、実行ファイルだけを Linux では `SunEngin`、Windows では `SunEngin.exe` という名前で置きます。以前のPCKは使いません。シェル例ではキットと同じ階層の `sun-run` を使います。

ビルドする場合は Godot 4.7.2-stable の素のソースと、対応するコンパイラ・SCons・各OS向けの開発ライブラリを用意します。Linux x86_64 では X11 と OpenGL 対応の開発環境、Windows x64 では Visual Studio の C++ 開発環境と Windows SDK が必要です。ソース直下で次を実行し、パッチが適用できたことを確認します。パスは実際の配置に合わせてください。

~~~sh
git apply --check ../CielKit/tools/fps/patch/4.7.2-print-fps-from-start.patch
git apply ../CielKit/tools/fps/patch/4.7.2-print-fps-from-start.patch
~~~

- Linux の軽量構成は `sh ../CielKit/tools/fps/linux/build-template.sh`。並列数はメモリに合わせて調整します。
- Windows ネイティブでの構成例は開発者コンソールで `scons platform=windows arch=x86_64 target=template_debug windows_subsystem=console opengl3=yes vulkan=no d3d12=no debug_symbols=no -j4`。この構成は今回未検証です。別途 [クロスビルドの参考設定](windows/build-cross.sh) は作業ディレクトリ直下にパッチ済み godot、LLVM-MinGW の cross、scons-local がある前提です。
- bin 内の生成物を上の名前で配置します。起動バナーにはビルド元の Godot の版が表示されます。`--help` に新オプションが出ることを確認します。本体や関連ライブラリのライセンス資料は [licenses](licenses/) にあります。

## 2. 同名のPCKを作り、計測する

以下は CielKit 直下で実行します。公式エディタの PCKPacker を使い、公開サンプルのプロジェクト設定、3シーン、2スクリプトと、生成した空のクラス一覧を収録します。ゲーム用の書き出しテンプレートは不要です。出力先に同名のPCKがある場合は上書きせず停止します。再生成時は新規フォルダを使ってください。

### Linux X11

~~~sh
G=/path/to/Godot_v4.7.2-stable_linux.x86_64
chmod +x ../sun-run/SunEngin
python3 cielkit.py fps-pack --sample "$G" ../sun-run
python3 cielkit.py fps-linux --exe ../sun-run/SunEngin --out ../sun-linux
~~~

### Windows PowerShell

~~~powershell
$G = "D:\Godot\Godot_v4.7.2-stable_win64_console.exe"
py -3 cielkit.py fps-pack --sample $G ../sun-run
py -3 cielkit.py fps-windows --exe ../sun-run/SunEngin.exe --out ../sun-windows --note "local desktop"
~~~

どちらも `SunEngin.pck` を実行ファイルの隣に置き、画面が見えるローカル環境で計測します。手動で1回測る場合は `../sun-run/SunEngin --print-fps-from-start --max-fps 60 --quit-after 305`。Windows では .exe を付けます。矢印キーで遊ぶ場合は終了フレームを省きます。

## 3. 判定

- 両OS共通で新→通常→通常→新の順に各305描画フレーム、最後に新オプションで操作再生160ステップを実行します。800×480、OpenGL、上限60 FPS、音声Dummy、VSync無効を要求します。環境によっては要求が反映されません。
- 出力先はキット外の未使用パスです。`samples.csv` はプロセス開始からログ受信までの秒数・FPS・mspf、`comparison.json` は2組の時刻差と描画デバイス、各回の `summary.json` は警告や終了状態です。結果は同じ端末・同じ条件で比較してください。初回ログの前倒しは描画性能の向上を意味しません。
- 終了コード0の条件は各回正常終了、サンプル起動、FPS取得、描画デバイス共通、両組で新オプションが先、最後の7判定合格と160件の記録です。Linux ではソフトウェア描画も許容します。Windows は既知のソフトウェア描画を検出すると非ゼロ終了します。実GPU利用は目視でも照合してください。`environment.json` などの生ログは機器情報やローカルパスを含むので公開対象外です。
- 小規模の動作比較には `python3 cielkit.py fps-probe ../sun-run/SunEngin fork --out ../fork-check` と `python3 cielkit.py fps-probe "$G" stock --out ../stock-check` を使います。こちらは空のノードだけの `probe/probe.pck` を使用します。
