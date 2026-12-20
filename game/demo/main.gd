extends Control
const S = preload("res://addons/ciel_ui/skin.gd")
const Sounds = preload("res://demo/sounds.gd")
const Schema = preload("res://demo/player_schema.gd")
var kit = preload("res://addons/ciel_kit/runtime.gd").new()
var audio
var player
var panel
var tally := 0
var status: Label
var home := Control.new()
var reopen: Button
var result: Label
var prompts: Label
var monitor: Label
var initial: Dictionary
var tune := Sounds.song(false)
var sample := Sounds.chime()

func _ready() -> void:
	add_child(kit)
	initial = kit.start("v3_demo",Schema.VERSION,Schema.decode,true)
	audio = kit.audio
	player = kit.player
	panel = kit.panel
	var stored: Dictionary = kit.load_progress()
	if stored.ok:
		tally = stored.data.gold
	add_child(home)
	home.draw.connect(_art)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center()
	resized.connect(_center)
	S.text(home,"CIELKIT    /    V3    +    PLAY LAB",Rect2(61,41,500,33),15,S.GREEN,true)
	S.text(home,"統合デモ",Rect2(58,74,400,58),35,S.TEXT,true)
	result = S.text(home,"",Rect2(435,83,620,43),20,S.GREEN,true,HORIZONTAL_ALIGNMENT_RIGHT)
	S.text(home,"操作テスト",Rect2(92,173,330,40),22,S.TEXT,true)
	S.text(home,"キーやパッドを押すと、最後に行った操作が表示されます。",Rect2(399,173,630,40),16,S.SOFT,false,HORIZONTAL_ALIGNMENT_RIGHT)
	prompts = S.text(home,"",Rect2(70,227,980,46),17,S.TEXT,true,HORIZONTAL_ALIGNMENT_CENTER)
	monitor = S.text(home,"",Rect2(70,289,980,57),28,S.GOLD,true,HORIZONTAL_ALIGNMENT_CENTER)
	reopen = S.button(home,"Reopen","ゲーム設定",Rect2(60,491,221,55),show_settings,true)
	reopen.focus_mode = Control.FOCUS_NONE
	S.text(home,"Esc で設定を開きます。クリック透過は10秒後、または上端にカーソルを1秒置くと解除されます。",Rect2(60,566,1000,46),16,S.SOFT,false,HORIZONTAL_ALIGNMENT_CENTER)
	status = S.text(home,"",Rect2(60,395,1000,63),19,S.GREEN,true,HORIZONTAL_ALIGNMENT_CENTER)
	for spec in [["Progress","進行を保存  ＋1",297,_progress],["Margin","下余白  ＋12 px",511,_margin],["Pass","クリック透過",725,_pass],["Exit","終了",939,get_tree().quit]]:
		var b := S.button(home,spec[0],spec[1],Rect2(spec[2],491,121 if spec[0]=="Exit" else 198,55),spec[3])
		b.focus_mode = Control.FOCUS_NONE
	kit.desktop.recovered.connect(func(_reason): _status("Ready"))
	_status("Ready")
	panel.preview_music.connect(_preview)
	panel.preview_effect.connect(func(): audio.play_se(sample))
	panel.closed.connect(_back)
	show_settings()

func _art() -> void:
	home.draw_style_box(S.box(Color("0d1628"),22,S.LINE),Rect2(5,5,1110,650))
	home.draw_style_box(S.box(S.CARD,16,S.LINE),Rect2(60,151,1000,223))
	home.draw_line(Vector2(94,220),Vector2(1026,220),S.LINE,1)
	home.draw_style_box(S.box(Color("102e37"),12),Rect2(60,395,1000,63))

func _center() -> void:
	home.set_anchors_preset(Control.PRESET_TOP_LEFT)
	home.size = Vector2(1120,660)
	home.scale = Vector2.ONE * minf(size.x / 1120.0,size.y / 660.0)
	home.position = (size-home.size*home.scale)/2

func _preview(enabled: bool) -> void:
	if enabled:
		audio.play_bgm(tune,0.0)
	else:
		audio.stop_bgm(0.0)

func show_settings() -> void:
	home.hide()
	kit.open_settings()

func _back(saved: bool) -> void:
	audio.stop_all()
	home.show()
	result.text = "設定を保存しました" if saved else "変更を取り消しました"
	monitor.text = "入力待ち…"
	_status("Ready")

func _unhandled_input(event: InputEvent) -> void:
	if panel.active:
		return
	if (event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo) or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START and event.pressed):
		get_viewport().set_input_as_handled()
		show_settings()

func _physics_process(_delta: float) -> void:
	if panel.active:
		return
	var frame: Dictionary = kit.take_frame()
	var hints := PackedStringArray()
	var down := PackedStringArray()
	for i in player.ACTIONS.size():
		var action: String = player.ACTIONS[i]
		var title: String = panel.grid.NAMES[i]
		hints.append(title + "  [ " + player.label(action) + " ]")
		if action in frame.down or action in frame.pressed:
			down.append(title)
	prompts.text = "      ".join(hints)
	if down.size():
		monitor.text = "  ＋  ".join(down)

func _status(note: String) -> void:
	var messages := {"ok":"保存完了","Ready":"操作可能","Saved":"保存完了","passing":"透過中","unavailable":"非対応"}
	status.text = "%s      /      ゴールド  %d      /      下余白  %d px      /      BGM  %d %%      /      効果音  %d %%" % [messages.get(note,note),tally,kit.desktop.settings().gap,audio.settings().bgm,audio.settings().se]

func _progress() -> void:
	var r: Dictionary = kit.save_progress({"name":"demo","stage":1,"hp":100,"gold":tally+1})
	if r.ok:
		tally+=1
	_status(r.status)

func _margin() -> void:
	var d: Dictionary = kit.desktop.settings()
	d.gap = (d.gap+12)%60
	_status(kit.set_desktop(d,true).status)

func _pass() -> void:
	_status(kit.pass_for(10.0).status)
