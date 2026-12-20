extends SceneTree
const Demo = preload("res://demo/main.tscn")
const Schema = preload("res://addons/ciel_ui/settings_store.gd")
const A := "user://cielkit_saves/game_settings_demo/slot_settings.a.sav"
const B := "user://cielkit_saves/game_settings_demo/slot_settings.b.sav"
var main
var p
var audio
var player
var grid
var errors := 0
var phase := ""
var capture_dir := ""

func _initialize() -> void:
	run.call_deferred()

func check(label: String, ok: bool) -> void:
	print("CHECK ", JSON.stringify({"name":label,"ok":ok}))
	if not ok:
		errors += 1

func key(code: Key) -> void:
	for down in [true,false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func pad(code: JoyButton) -> void:
	for down in [true,false]:
		var e := InputEventJoypadButton.new()
		e.device = 3
		e.button_index = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func click(button: Control) -> void:
	var pos := button.get_global_rect().get_center()
	for down in [true,false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.global_position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		root.push_input(e,true)

func damaged(path: String) -> void:
	var handle := FileAccess.open(path,FileAccess.WRITE)
	handle.store_string("cut")
	handle.close()

func value(idx: int) -> int:
	return roundi(db_to_linear(AudioServer.get_bus_volume_db(idx))*100)

func shot(file: String) -> void:
	if capture_dir == "":
		return
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty() or img.save_png(capture_dir.path_join(file+".png")) != OK:
		push_error("Capture failed")
		errors += 1

func run() -> void:
	var expected := OS.get_environment("CIEL_TEST_ID")
	if not expected.begins_with("ui_test_") or ProjectSettings.get_setting("application/config/name") != expected or OS.get_cmdline_user_args().size() != 1:
		printerr("Run tests/verify.py, not this script directly.")
		quit(2)
		return
	phase = OS.get_cmdline_user_args()[0]
	capture_dir = OS.get_environment("CIEL_CAPTURE_DIR")
	main = Demo.instantiate()
	root.add_child(main)
	p = main.panel
	grid = p.grid
	audio = main.audio
	player = main.player
	for i in 4:
		await process_frame
	print("PHASE ",phase,"  RESTORE ",main.initial.status,"  SETUP ",audio.settings()," ",player.bindings())
	match phase:
		"edit": await edit()
		"restart": restart()
		"recover": recover()
		"blocked": blocked()
		_: errors += 1
	p.cancel()
	audio.stop_all()
	await create_timer(0.24).timeout
	main.queue_free()
	await process_frame
	await process_frame
	quit(1 if errors else 0)

func rms(tap: AudioEffectCapture, label: String, settle := 0.18) -> float:
	if settle > 0:
		await create_timer(settle).timeout
	tap.clear_buffer()
	await create_timer(0.18).timeout
	var samples := tap.get_buffer(tap.get_frames_available())
	if samples.size() < 1000:
		return -1.0
	var power := 0.0
	for frame in samples:
		power += frame.x * frame.x
	var result := sqrt(power / samples.size())
	print("PCM ", label, " frames=", samples.size(), " RMS(L)=", result)
	return result

func edit() -> void:
	var original: Dictionary = player.bindings()
	var initial: Dictionary = audio.settings()
	var music := AudioServer.get_bus_index(audio.get_node("BGM0").bus)
	var effects := AudioServer.get_bus_index(audio.get_node("SE0").bus)
	var master := AudioServer.get_bus_volume_db(0)
	check("初回はファイルを作らず既定値で開く",main.initial.status=="empty" and p.active and initial=={"bgm":60,"se":70,"muted":false} and not FileAccess.file_exists(A))
	check("上下左右の表示領域内に全ボタンが収まる",layout_ok())
	check("4操作と2機器の8欄が既定値を表示",grid.buttons.size()==8 and grid.buttons.keyboard_jump.text=="Space" and grid.buttons.pad_dash.text=="B / East")
	check("ゲーム入力を停止し編集中の再読込を拒否",not player.is_processing_input() and p.restore().status=="busy")
	await shot("01-settings")
	click(p.bgm.slider)
	check("マウスでBGMスライダーを中央に移動",abs(p.bgm.slider.value-50)<=1)
	p.bgm.slider.value = 24
	p.se.slider.value = 93
	check("BGMと効果音を別バスで即時変更",music>0 and effects>0 and music!=effects and value(music)==24 and value(effects)==93 and p.bgm.value_label.text=="24 %")
	p.se.slider.value = 0
	check("効果音0で効果音だけ消音",AudioServer.is_bus_mute(effects) and not AudioServer.is_bus_mute(music) and p.effect.disabled)
	p.se.slider.value = 100
	check("効果音100で等倍に復帰",not AudioServer.is_bus_mute(effects) and value(effects)==100 and not p.effect.disabled)
	click(p.mute)
	check("両バスをミュートしMasterを維持",AudioServer.is_bus_mute(effects) and AudioServer.is_bus_mute(music) and not AudioServer.is_bus_mute(0) and AudioServer.get_bus_volume_db(0)==master)
	click(p.mute)
	check("ミュート解除で元の音量を保持",not AudioServer.is_bus_mute(music) and value(music)==24 and value(effects)==100)
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 2.0
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0,tap)
	click(p.listen)
	check("BGM試聴開始",audio.get_node("BGM0").playing or audio.get_node("BGM1").playing)
	var music_pcm := await rms(tap,"bgm24")
	check("BGM試聴の出力波形を検出",music_pcm>0.0005)
	click(p.mute)
	var quiet := await rms(tap,"muted")
	check("再生を続けたまま消音すると出力が無音",quiet>=0.0 and quiet<0.0001 and (audio.get_node("BGM0").playing or audio.get_node("BGM1").playing))
	click(p.mute)
	var resumed := await rms(tap,"resumed")
	check("ミュート解除後に音声が復帰",resumed>0.0005)
	click(p.listen)
	check("BGM試聴停止",not audio.get_node("BGM0").playing and not audio.get_node("BGM1").playing)
	await create_timer(0.2).timeout
	click(p.effect)
	check("確認音を再生",audio.active_se()==1)
	var chime_pcm := await rms(tap,"se100",0.0)
	check("効果音単独の出力波形を検出",chime_pcm>0.001)
	AudioServer.remove_bus_effect(0,slot)
	click(grid.buttons.keyboard_jump)
	check("キー待機時は保存不可",grid.draft.pending_action=="jump" and p.save_button.disabled and not p.save_and_close())
	key(KEY_A)
	check("重複キーを拒否して再入力待ち",p.notice.text.contains("使用中") and grid.draft.bindings()==original and grid.draft.pending_action=="jump")
	await shot("02-conflict")
	key(KEY_F1)
	check("未対応キーを拒否",p.notice.text.contains("未対応") and grid.draft.pending_action=="jump")
	pad(JOY_BUTTON_Y)
	check("キー待機中にパッドでは変更されない",grid.draft.pending_action=="jump" and grid.draft.bindings()==original)
	key(KEY_ESCAPE)
	check("Escは入力待ちだけを解除",p.active and grid.draft.pending_action=="" and not p.save_button.disabled)
	click(grid.buttons.pad_dash)
	pad(JOY_BUTTON_A)
	check("パッドの重複割り当てを拒否",p.notice.text.contains("使用中") and grid.draft.pending_action=="dash")
	pad(JOY_BUTTON_BACK)
	check("パッドのBackでも入力待ちを解除",p.active and grid.draft.pending_action=="")
	click(grid.buttons.keyboard_jump)
	key(KEY_W)
	click(grid.buttons.pad_dash)
	pad(JOY_BUTTON_Y)
	check("キーとパッドの候補を表示し本番設定は維持",grid.buttons.keyboard_jump.text=="W" and grid.buttons.pad_dash.text=="Y / North" and player.bindings()==original)
	check("設定操作でゲームの入力が発火しない",player.take_frame().pressed.is_empty())
	click(p.listen)
	click(p.cancel_button)
	check("キャンセルで音量と入力を復元し試聴も終了",not p.active and audio.settings()==initial and player.bindings()==original and player.is_processing_input() and audio.gains()==[0.0,0.0] and not FileAccess.file_exists(A))
	main.show_settings()
	p.bgm.slider.value = 30
	p.se.slider.value = 80
	click(p.mute)
	click(grid.buttons.keyboard_jump)
	key(KEY_W)
	click(grid.buttons.pad_dash)
	pad(JOY_BUTTON_Y)
	click(p.save_button)
	check("保存ボタンで音量・消音・両入力を第1世代に確定",FileAccess.file_exists(A) and not p.active and player.label("jump","keyboard")=="W" and player.label("dash","pad")=="Y / North" and audio.settings()=={"bgm":30,"se":80,"muted":true})
	key(KEY_W)
	check("ゲーム復帰後は新しいキーが動作","jump" in player.take_frame().pressed)
	key(KEY_SPACE)
	check("旧キーを解除",player.take_frame().pressed.is_empty() and not p.active)
	pad(JOY_BUTTON_Y)
	check("新パッドボタンが動作し操作表記も切り替わる","dash" in player.take_frame().pressed and player.label("dash")=="Y / North")
	key(KEY_ESCAPE)
	check("Escで再び設定を開き直前の保存値を表示",p.active and p.bgm.slider.value==30 and grid.buttons.keyboard_jump.text=="W")
	click(p.reset_button)
	check("初期値は保存まで仮反映",audio.settings()==initial and grid.draft.bindings()==original and not FileAccess.file_exists(B))
	key(KEY_ESCAPE)
	check("Escで初期化を取り消し直前の状態に復帰",not p.active and audio.settings().muted and player.label("jump","keyboard")=="W")
	main.show_settings()
	click(p.mute)
	p.bgm.slider.value = 72
	p.se.slider.value = 36
	click(grid.buttons.keyboard_jump)
	key(KEY_J)
	click(grid.buttons.pad_dash)
	pad(JOY_BUTTON_X)
	check("未保存の表示を更新",p.status.text.contains("未保存") and grid.buttons.pad_dash.text=="X / West")
	await shot("03-edited")
	click(p.save_button)
	check("第2世代を保存し第1世代を保持",not p.active and FileAccess.file_exists(B) and FileAccess.file_exists(A) and player.bindings().keyboard.jump==KEY_J)
	key(KEY_J)
	await physics_frame
	await physics_frame
	check("デモの操作確認画面に新キーとジャンプを表示",main.home.visible and main.monitor.text=="ジャンプ" and main.prompts.text.contains("[ J ]"))
	await shot("04-demo")
	pad(JOY_BUTTON_START)
	check("パッドのStartで設定を再表示",p.active and p.visible)
	paused = true
	click(grid.buttons.keyboard_jump)
	key(KEY_H)
	var paused_change: bool = grid.buttons.keyboard_jump.text=="H"
	pad(JOY_BUTTON_BACK)
	paused = false
	check("ポーズ中も編集できBackで変更を取り消せる",paused_change and not p.active and player.bindings().keyboard.jump==KEY_J)

func layout_ok() -> bool:
	var area: Rect2 = p.get_global_rect()
	for control in p.find_children("*","Button",true,false):
		if not area.encloses(control.get_global_rect()):
			return false
	return area.size.x>0 and area.size.y>0

func restart() -> void:
	check("別プロセス起動で新しい保存世代を選択",main.initial.get("generation")==2 and main.initial.status=="ok")
	check("2種類の音量と消音状態を復元",audio.settings()=={"bgm":72,"se":36,"muted":false} and p.bgm.slider.value==72 and p.se.slider.value==36)
	check("キーボードとパッド設定を同時復元",player.bindings().keyboard.jump==KEY_J and player.bindings().pad.dash==JOY_BUTTON_X)
	var data: Dictionary = p._snapshot()
	data.audio.se = 101
	check("音量範囲外なら全体を拒否",Schema.decode(1,data)==null)
	data = p._snapshot()
	data.bindings.keyboard.jump = KEY_A
	check("重複入力を含むデータも全体を拒否",Schema.decode(1,data)==null)
	check("未知の設定バージョンを拒否",Schema.decode(2,p._snapshot())==null)
	p.bgm.slider.value = 10
	p.hide()
	check("外部から非表示にしても音量と入力を復元",audio.settings().bgm==72 and not p.active and player.is_processing_input())
	player.set_process_input(false)
	main.show_settings()
	p.cancel()
	check("元々無効なゲーム入力を勝手に有効化しない",not player.is_processing_input())
	damaged(B)

func recover() -> void:
	check("最新世代の破損を検知して警告",main.initial.status=="recovered" and p.notice.text.contains("破損"))
	check("同じ旧世代からミュート・音量・キー・パッドを復旧",audio.settings()=={"bgm":30,"se":80,"muted":true} and player.bindings().keyboard.jump==KEY_W and player.bindings().pad.dash==JOY_BUTTON_Y)
	check("読み込みだけで破損世代を書き換えない",FileAccess.get_file_as_string(B)=="cut")
	damaged(A)

func blocked() -> void:
	check("両世代破損時は警告して既定値を維持",main.initial.status=="corrupt" and p.notice.text.contains("corrupt") and audio.settings().bgm==60 and player.bindings()==player.DEFAULTS)
	p.se.slider.value = 3
	click(grid.buttons.keyboard_jump)
	key(KEY_H)
	click(p.save_button)
	check("保存拒否時は画面を維持して失敗を通知",p.active and p.notice.text.contains("保存できません") and grid.buttons.keyboard_jump.text=="H")
	check("保存失敗で本番キーやファイルを変更しない",player.bindings()==player.DEFAULTS and FileAccess.get_file_as_string(A)=="cut" and FileAccess.get_file_as_string(B)=="cut")
	p.cancel()
	check("保存失敗からのキャンセルで音量と操作を復元",audio.settings().se==70 and player.is_processing_input() and not p.active)
