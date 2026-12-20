extends SceneTree
const R = preload("res://addons/ciel_resident/desktop_resident.gd")
const P = preload("res://addons/ciel_resident/preferences.gd")
const PATH := "user://cielkit_saves/game_lab/slot_desktop."
var failed := 0

func _initialize() -> void:
	run.call_deferred()

func verify(group: String, label: String, ok: bool) -> void:
	print("CHECK ",JSON.stringify({"group":group,"name":label,"ok":ok}))
	if not ok:
		failed+=1

func run() -> void:
	var id := OS.get_environment("CIEL_TEST_ID")
	if not id.begins_with("desktop_test_") or ProjectSettings.get_setting("application/config/name") != id or DisplayServer.get_name() != "headless":
		printerr("Run tests/verify.py in a disposable copy.")
		quit(2)
		return
	var g := "配置計算"
	verify(g,"画面未取得時は無効番号",R.choose_screen(0,0,0)==-1)
	verify(g,"画面が存在すれば指定番号を優先",R.choose_screen(1,2,0)==1)
	verify(g,"保存先の画面がなければ主画面を選ぶ",R.choose_screen(4,2,1)==1)
	verify(g,"主画面番号も無効なら範囲内に補正",R.choose_screen(9,1,-1)==0)
	var screen := Rect2i(-1600,100,1600,900)
	var area := Rect2i(-1600,100,1600,860)
	var size := Vector2i(760,326)
	verify(g,"左モニターの負座標とタスクバー",R.bottom(area,size,12)==Vector2i(-1180,622))
	verify(g,"上モニターと上部パネル",R.bottom(Rect2i(0,-1050,1920,1050),size,24)==Vector2i(580,-350))
	verify(g,"作業領域が空なら画面全体に戻す",R.usable(screen,Rect2i())==screen)
	verify(g,"複数画面をまたぐ作業領域を対象画面で切る",R.usable(screen,Rect2i(-1600,0,3520,960))==area)
	verify(g,"狭い画面は左上を残す",R.bottom(Rect2i(40,20,400,220),size,50)==Vector2i(40,20))
	verify(g,"大きい余白でも上端からはみ出さない",R.bottom(Rect2i(30,10,800,360),size,255)==Vector2i(50,10))
	verify(g,"奇数幅の中央は整数座標",R.bottom(Rect2i(0,0,1365,768),size,0)==Vector2i(302,442))
	g = "設定検査"
	var d := P.DEFAULTS.duplicate()
	verify(g,"標準設定を受理",P.decode(1,d)==d)
	verify(g,"未知バージョンを拒否",P.decode(2,d)==null)
	verify(g,"整数以外の画面番号を拒否",P.decode(1,d.merged({"screen":1.5},true))==null)
	verify(g,"負数の余白を拒否",P.decode(1,d.merged({"gap":-1},true))==null)
	verify(g,"上限を超える余白を拒否",P.decode(1,d.merged({"gap":257},true))==null)
	verify(g,"真偽値の型違いを拒否",P.decode(1,d.merged({"transparent":"yes"},true))==null)
	verify(g,"透過状態の追加保存を拒否",P.decode(1,d.merged({"passthrough":true}))==null)
	verify(g,"欠けた項目を拒否",P.decode(1,{"screen":0})==null)
	g = "保存と復旧"
	var node := R.new()
	root.add_child(node)
	verify(g,"初回は既定値で保存なし",node.start("lab").status=="empty" and node.settings()==d and not FileAccess.file_exists(PATH+"a.sav"))
	verify(g,"ヘッドレスではウィンドウ操作を開始しない",not node.native and not node.pass_for() and not node.has_indicator())
	var a := {"borderless":false,"topmost":false,"transparent":false,"screen":1,"gap":48}
	verify(g,"5項目全体の変更を受理",node.configure(a) and node.settings()==a)
	verify(g,"不正な変更が直前の設定に影響しない",not node.configure({"gap":88}) and node.settings()==a)
	var copy := node.settings()
	copy.gap=30
	verify(g,"取得した辞書を変更しても内部値を維持",node.settings()==a)
	var first: Dictionary = node.save()
	verify(g,"SaveManagerで第1世代を記録",first.ok and first.generation==1 and first.data==a)
	var another := R.new()
	root.add_child(another)
	verify(g,"別インスタンスで5項目を復元し操作可能で開始",another.start("lab").ok and another.settings()==a and not another.passing())
	node.configure(d)
	var second: Dictionary = node.save()
	verify(g,"第2世代が優先される",second.ok and second.generation==2 and P.new("lab").read().data==d)
	verify(g,"別ゲームのスロットとは独立",P.new("other").read().status=="empty")
	cut("b")
	var old: Dictionary = P.new("lab").read()
	verify(g,"最新破損時は旧世代を復旧",old.status=="recovered" and old.data==a)
	cut("a")
	verify(g,"両世代破損時に上書き拒否",node.save().status=="corrupt" and FileAccess.get_file_as_string(PATH+"a.sav")=="cut" and FileAccess.get_file_as_string(PATH+"b.sav")=="cut")
	node.free()
	another.free()
	quit(1 if failed else 0)

func cut(side: String) -> void:
	var f := FileAccess.open(PATH+side+".sav",FileAccess.WRITE)
	f.store_string("cut")
	f.close()
