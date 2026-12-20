extends SceneTree
const Demo = preload("res://demo/main.tscn")
const Schema = preload("res://demo/player_schema.gd")
const Kit = preload("res://addons/ciel_kit/runtime.gd")
const BASE := "user://cielkit_saves/game_v3_demo/slot_"
const PLAYER := {"name":"demo","hp":100,"gold":1,"stage":1}
var n := 0
var scene
var kit
var panel
var phase: String

func _initialize() -> void:
	run.call_deferred()

func check(label: String, good: bool) -> void:
	print("CHECK ",JSON.stringify({"phase":phase,"name":label,"ok":good}))
	if not good:
		n+=1

func run() -> void:
	var tag := OS.get_environment("CIEL_KIT_TEST")
	if not tag.begins_with("kit_test_") or ProjectSettings.get_setting("application/config/name")!=tag or OS.get_cmdline_user_args().size()!=1:
		quit(2)
		return
	phase=OS.get_cmdline_user_args()[0]
	scene=Demo.instantiate()
	root.add_child(scene)
	kit=scene.kit
	panel=kit.panel
	await process_frame
	await process_frame
	match phase:
		"write": await write()
		"restart": restart()
		"damage": damage()
		_: n+=1
	if panel.active:
		panel.cancel()
	kit.audio.stop_all()
	await create_timer(0.25).timeout
	scene.queue_free()
	await process_frame
	await process_frame
	quit(1 if n else 0)

func write() -> void:
	check("同じゲームIDで3領域とも初回状態",scene.initial.ok and scene.initial.data.settings.status=="empty" and scene.initial.data.desktop.status=="empty" and kit.load_progress().status=="empty")
	check("UIとゲームで音声と入力の実体を共有",panel.mixer==kit.audio and panel.controls==kit.player and scene.audio==kit.audio and scene.player==kit.player)
	check("二重初期化と二重オープンを拒否",kit.start("other",2,Schema.decode).status=="invalid_state" and kit.open_settings().status=="busy")
	check("設定中は再生入力を遮断",not kit.inject("jump",true) and kit.take_frame().down.is_empty() and not kit.player.is_processing_input())
	check("設定中のクリック透過・画面変更を拒否",kit.pass_for().status=="busy" and kit.set_desktop(kit.desktop.settings()).status=="busy")
	panel.bgm.slider.value=15
	panel.se.slider.value=23
	check("仮音量を反映しキャンセルで復元",kit.audio.settings().bgm==15 and kit.close_settings(false).ok and kit.audio.settings().bgm==60 and kit.audio.settings().se==70)
	scene.home.get_node("Progress").pressed.emit()
	check("デモの保存ボタンで進行を独立保存",scene.tally==1 and kit.load_progress().data==PLAYER)
	var d: Dictionary=kit.desktop.settings()
	d.gap=24
	check("デスクトップ設定を別スロットに保存",kit.set_desktop(d,true).ok and kit.desktop.settings().gap==24)
	check("不正な設定は有効値を変えない",not kit.set_desktop({"gap":-1},true).ok and kit.desktop.settings().gap==24)
	var passing: Dictionary=kit.pass_for(8.0)
	var native: bool=kit.desktop.native
	var was: bool=kit.desktop.passing()
	scene.show_settings()
	check("設定を開くと透過を解除・画面なしでは開始拒否",panel.active and not kit.desktop.passing() and ((native and was and passing.ok) or (not native and not was and passing.status=="unavailable")))
	panel.grid.buttons.keyboard_jump.pressed.emit()
	check("割り当て待ちでは保存させない",kit.close_settings(true).status=="pending" and panel.active)
	var e:=InputEventKey.new()
	e.keycode=KEY_J
	e.pressed=true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	e=InputEventKey.new()
	e.keycode=KEY_J
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	panel.bgm.slider.value=43
	panel.se.slider.value=65
	check("UIの候補を保存後に入力と音量を確定",kit.close_settings(true).ok and kit.player.label("jump","keyboard")=="J" and kit.audio.settings().bgm==43)
	check("確定後の操作再生と解放",kit.inject("jump",true) and kit.take_frame().pressed==["jump"] and kit.inject("jump",false) and kit.take_frame().released==["jump"])
	check("進行・設定・常駐の各第1世代が共存",FileAccess.file_exists(BASE+"progress.a.sav") and FileAccess.file_exists(BASE+"settings.a.sav") and FileAccess.file_exists(BASE+"desktop.a.sav") and kit.load_progress().data==PLAYER)
	var second:=Kit.new()
	root.add_child(second)
	check("別IDでデスクトップを無効化し既存設定から分離",second.start("isolated",2,Schema.decode).ok and second.load_progress().status=="empty" and second.audio.settings().bgm==60 and second.pass_for().status=="disabled")
	second.free()
	check("別インスタンスの終了後も共有音声バスを保持",AudioServer.get_bus_index(kit.audio.get_node("BGM0").bus)>0 and kit.audio.settings().se==65)
	scene._status("Saved")
	var dest:=OS.get_environment("KIT_CAPTURE")
	if dest!="":
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(dest.path_join("integrated.png"))!=OK:
			n+=1

func restart() -> void:
	check("別プロセスで進行データを復元",kit.load_progress().data==PLAYER and scene.tally==1)
	check("再起動後にUI音量と入力表示が一致",panel.bgm.slider.value==43 and kit.audio.settings().se==65 and panel.grid.buttons.keyboard_jump.text=="J")
	check("常駐設定を復元し透過OFFで開始",kit.desktop.settings().gap==24 and not kit.desktop.passing())
	panel.bgm.slider.value=82
	check("設定だけを第2世代に更新",kit.close_settings(true).ok and FileAccess.file_exists(BASE+"settings.b.sav") and not FileAccess.file_exists(BASE+"progress.b.sav") and not FileAccess.file_exists(BASE+"desktop.b.sav"))
	check("不正な進行データを拒否し設定を維持",not kit.save_progress({"hp":-1}).ok and kit.load_progress().data==PLAYER and kit.audio.settings().bgm==82)
	for suffix in ["settings.b.sav","desktop.a.sav"]:
		var f:=FileAccess.open(BASE+suffix,FileAccess.WRITE)
		f.store_string("cut")
		f.close()

func damage() -> void:
	check("設定だけ旧世代から音量とキーを復旧",scene.initial.data.settings.status=="recovered" and kit.audio.settings().bgm==43 and kit.player.bindings().keyboard.jump==KEY_J)
	kit.close_settings(false)
	var d: Dictionary=kit.desktop.settings()
	d.gap=72
	check("常駐設定の破損を通知して保存拒否・仮変更を復元",scene.initial.data.desktop.status=="corrupt" and not kit.set_desktop(d,true).ok and kit.desktop.settings().gap==12 and FileAccess.get_file_as_string(BASE+"desktop.a.sav")=="cut")
	check("他の2領域が破損しても進行データと操作は有効",kit.load_progress().data==PLAYER and kit.inject("dash",true) and kit.take_frame().pressed==["dash"])
