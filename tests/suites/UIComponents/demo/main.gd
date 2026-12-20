extends Control
const S = preload("res://addons/ciel_ui/skin.gd")
const Sounds = preload("res://demo/sounds.gd")
const PanelScene = preload("res://addons/ciel_ui/settings_panel.tscn")
var audio = preload("res://addons/ciel_audio/audio_manager.gd").new()
var player = preload("res://addons/ciel_input/input_helper.gd").new()
var panel = PanelScene.instantiate()
var home := Control.new()
var reopen: Button
var result: Label
var prompts: Label
var monitor: Label
var initial: Dictionary
var tune := Sounds.song(false)
var sample := Sounds.chime()

func _ready() -> void:
	add_child(audio)
	add_child(player)
	add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center()
	resized.connect(_center)
	S.text(home,"CIELKIT     /     INPUT CHECK",Rect2(0,110,1120,32),15,S.GREEN,true,HORIZONTAL_ALIGNMENT_CENTER)
	result = S.text(home,"",Rect2(0,150,1120,66),32,S.TEXT,true,HORIZONTAL_ALIGNMENT_CENTER)
	S.text(home,"ゲームに戻りました。キーやパッドのボタンを押して確認できます。",Rect2(0,224,1120,42),18,S.SOFT,false,HORIZONTAL_ALIGNMENT_CENTER)
	prompts = S.text(home,"",Rect2(0,292,1120,46),18,S.TEXT,true,HORIZONTAL_ALIGNMENT_CENTER)
	monitor = S.text(home,"",Rect2(0,350,1120,60),26,S.GOLD,true,HORIZONTAL_ALIGNMENT_CENTER)
	reopen = S.button(home,"Reopen","設定を開く",Rect2(442,472,236,54),show_settings,true)
	# Space / pad A must remain playable on this screen.
	reopen.focus_mode = Control.FOCUS_NONE
	S.text(home,"Esc またはパッドの Start でも開けます",Rect2(0,536,1120,38),15,S.SOFT,false,HORIZONTAL_ALIGNMENT_CENTER)
	add_child(panel)
	panel.setup(audio,player,"settings_demo")
	panel.preview_music.connect(_preview)
	panel.preview_effect.connect(func(): audio.play_se(sample))
	panel.closed.connect(_back)
	initial = panel.restore()
	show_settings()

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
	panel.open()

func _back(saved: bool) -> void:
	audio.stop_all()
	home.show()
	result.text = "設定を保存しました" if saved else "変更を取り消しました"
	monitor.text = "入力待ち…"

func _unhandled_input(event: InputEvent) -> void:
	if panel.active:
		return
	if (event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo) or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START and event.pressed):
		get_viewport().set_input_as_handled()
		show_settings()

func _physics_process(_delta: float) -> void:
	if panel.active:
		return
	var frame: Dictionary = player.take_frame()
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
