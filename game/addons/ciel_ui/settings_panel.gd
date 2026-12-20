extends Control
## Instantiate the scene, add it to a full-screen UI root and call setup once.
signal closed(saved: bool)
signal preview_music(enabled: bool)
signal preview_effect

const S = preload("res://addons/ciel_ui/skin.gd")
const Row = preload("res://addons/ciel_ui/volume_row.gd")
const Grid = preload("res://addons/ciel_ui/binding_grid.gd")
const Store = preload("res://addons/ciel_ui/settings_store.gd")
const BASE := Vector2(1120,660)

var mixer
var controls
var store
var active := false
var _before := {}
var _resume := false
var _playing := false
var _restore_status := ""
var page := Control.new()
var bgm := Row.new()
var se := Row.new()
var grid := Grid.new()
var mute: Button
var listen: Button
var effect: Button
var save_button: Button
var reset_button: Button
var cancel_button: Button
var status: Label
var notice: Label

func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("0d1628")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	page.size = BASE
	page.draw.connect(_art)
	resized.connect(_resize)
	_resize()
	S.text(page,"CIELKIT     /     SETTINGS",Rect2(52,24,380,23),13,S.GREEN,true)
	S.text(page,"ゲーム設定",Rect2(48,46,450,54),34,S.TEXT,true)
	status = S.text(page,"",Rect2(740,50,328,39),16,S.GREEN,true,HORIZONTAL_ALIGNMENT_RIGHT)
	S.text(page,"サウンド",Rect2(121,132,260,46),22,S.TEXT,true)
	S.text(page,"操作の割り当て",Rect2(554,132,390,46),22,S.TEXT,true)
	for row in [bgm,se]:
		page.add_child(row)
		row.position = Vector2(80,202 if row == bgm else 287)
		row.size = Vector2(342,68)
		row.setup("BGM" if row == bgm else "効果音",0)
		row.changed.connect(_levels)
	mute = S.button(page,"Mute","",Rect2(80,368,342,44),_toggle_mute)
	listen = S.button(page,"Listen","BGM 試聴",Rect2(80,435,165,46),_music)
	effect = S.button(page,"Effect","効果音を試す",Rect2(257,435,165,46),func(): preview_effect.emit())
	page.add_child(grid)
	grid.position = Vector2(527,195)
	grid.size = grid.custom_minimum_size
	grid.feedback.connect(_message)
	grid.edited.connect(_edited)
	grid.draft.prompts_changed.connect(_sync)
	S.text(page,"変更する欄を選び、割り当てたいキーかボタンを押します。",Rect2(527,451,500,33),15,S.SOFT)
	notice = S.text(page,"",Rect2(51,522,1018,38),16,S.SOFT)
	reset_button = S.button(page,"Reset","初期値に戻す",Rect2(48,579,175,53),reset_defaults)
	cancel_button = S.button(page,"Cancel","キャンセル",Rect2(675,579,174,53),cancel)
	save_button = S.button(page,"Save","保存して閉じる",Rect2(865,579,207,53),save_and_close,true)
	visibility_changed.connect(_visibility)
	set_process_input(false)

func _resize() -> void:
	var factor := minf(size.x / BASE.x,size.y / BASE.y)
	page.scale = Vector2.ONE * factor
	page.position = (size - BASE * factor) * 0.5

func _art() -> void:
	page.draw_style_box(S.box(S.CARD,18,S.LINE),Rect2(48,114,406,396))
	page.draw_style_box(S.box(S.CARD,18,S.LINE),Rect2(476,114,596,396))
	for x in [80,508]:
		page.draw_line(Vector2(x,186),Vector2(422 if x==80 else 1040,186),S.LINE,1)
	# Two notes and a controller, drawn in panel coordinates.
	page.draw_polyline(PackedVector2Array([Vector2(89,163),Vector2(89,147),Vector2(104,144),Vector2(104,160)]),S.GREEN,3,true)
	for v in [Vector2(85,163),Vector2(100,160)]:
		page.draw_circle(v,5,S.GREEN,true,-1,true)
	page.draw_style_box(S.box(S.GOLD,9),Rect2(508,145,33,21))
	page.draw_line(Vector2(513,155),Vector2(522,155),S.INK,2)
	page.draw_line(Vector2(517,151),Vector2(517,160),S.INK,2)
	for v in [Vector2(530,158),Vector2(535,153)]:
		page.draw_circle(v,2,S.INK,true,-1,true)

func setup(audio_manager, input_helper, game_id: String) -> void:
	mixer = audio_manager
	controls = input_helper
	store = Store.new(game_id)

func restore() -> Dictionary:
	if active:
		return {"ok":false,"status":"busy"}
	var result: Dictionary = store.restore(mixer,controls)
	_restore_status = result.status
	return result

func open() -> void:
	if active:
		return
	_before = {"audio":mixer.settings(),"bindings":controls.bindings()}
	_resume = controls.is_processing_input()
	controls.set_process_input(false)
	controls.clear_state()
	controls.cancel_rebind()
	active = true
	show()
	set_process_input(true)
	_apply_preview(_before.audio)
	grid.draft.apply_bindings(_before.bindings)
	_sync()
	if _restore_status == "recovered":
		_message("保存データの一部が破損したため、正常な世代を読み込みました。",true)
	elif _restore_status not in ["","empty","ok"]:
		_message("設定を読み込めません。保存データを確認してください。  (" + _restore_status + ")",true)
	else:
		_message("音量はすぐに反映されます。キャンセルすると変更を取り消せます。")
	bgm.slider.grab_focus()

func _message(message: String, warning := false) -> void:
	notice.text = message
	notice.add_theme_color_override("font_color", S.RED if warning else S.SOFT)

func _snapshot() -> Dictionary:
	return {"audio":mixer.settings(),"bindings":grid.draft.bindings()}

func _sync() -> void:
	if not active:
		return
	var pending: bool = grid.draft.pending_action != ""
	var dirty: bool = _snapshot() != _before
	status.text = "入力待ち" if pending else ("未保存の変更あり" if dirty else "変更なし")
	status.add_theme_color_override("font_color",S.GOLD if dirty or pending else S.GREEN)
	var muted: bool = mixer.settings().muted
	mute.text = "ミュート    ON" if muted else "ミュート    OFF"
	mute.add_theme_color_override("font_color", S.GOLD if muted else S.TEXT)
	save_button.disabled = pending
	effect.disabled = muted or se.slider.value == 0 or not preview_effect.has_connections()
	listen.disabled = not _playing and (muted or bgm.slider.value == 0 or not preview_music.has_connections())

func _edited() -> void:
	_sync()
	if grid.draft.pending_action == "":
		_message("「保存して閉じる」で音量と操作をまとめて保存します。")

func _apply_preview(levels: Dictionary) -> void:
	bgm.set_value(levels.bgm)
	se.set_value(levels.se)
	mixer.set_levels(levels.bgm,levels.se,levels.muted)

func _levels(_value: int) -> void:
	mixer.set_levels(int(bgm.slider.value),int(se.slider.value),mixer.settings().muted)
	_edited()

func _toggle_mute() -> void:
	var a: Dictionary = mixer.settings()
	mixer.set_levels(a.bgm,a.se,not a.muted)
	_edited()

func _music() -> void:
	_playing = not _playing
	listen.text = "試聴を停止" if _playing else "BGM 試聴"
	preview_music.emit(_playing)
	_sync()

func reset_defaults() -> void:
	if not active:
		return
	grid.draft.reset_defaults()
	_apply_preview({"bgm":60,"se":70,"muted":false})
	_edited()
	_message("初期値に戻しました。保存するまではキャンセルできます。")

func save_and_close() -> bool:
	if not active or grid.draft.pending_action != "":
		return false
	var result: Dictionary = store.save(_snapshot())
	if not result.ok:
		_message("保存できませんでした。再試行するか、キャンセルしてください。  (" + result.status + ")",true)
		return false
	controls.apply_bindings(result.data.bindings)
	_restore_status = "ok"
	_finish(true)
	return true

func cancel() -> void:
	if active:
		_finish(false)

func _finish(saved: bool) -> void:
	active = false
	set_process_input(false)
	grid.draft.cancel_rebind()
	if _playing:
		_music()
	if not saved and is_instance_valid(mixer):
		_apply_preview(_before.audio)
	if is_instance_valid(controls):
		controls.clear_state()
		controls.set_process_input(_resume)
	hide()
	closed.emit(saved)

func _visibility() -> void:
	if active and not is_visible_in_tree():
		cancel()

func _exit_tree() -> void:
	if active:
		cancel()

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK and event.pressed:
		get_viewport().set_input_as_handled()
		if grid.draft.pending_action != "":
			grid.draft.cancel_rebind()
		else:
			cancel()
	elif grid.draft.pending_action != "" and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		get_viewport().set_input_as_handled()
		grid.draft.feed_event(event)
	elif event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		cancel()
