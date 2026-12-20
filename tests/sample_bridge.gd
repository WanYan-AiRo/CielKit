extends Node
## Temporary Autoload for the sample integration test.
const Runtime = preload("res://addons/ciel_kit/runtime.gd")
const Data = preload("res://cielkit/player_schema.gd")

func _ready() -> void:
	var kit := Runtime.new()
	add_child(kit)
	var init := kit.start("garden_trial", Data.VERSION, Data.decode, true)
	if not init.ok or not kit.open_settings().ok or not kit.panel.active:
		push_error("Cannot open options")
		return
	var initial = kit.audio.settings().se
	kit.panel.se.slider.value = 12
	if kit.audio.settings().se != 12 or not kit.close_settings(false).ok:
		push_error("Audio preview failed")
		return
	if kit.audio.settings().se != initial or not kit.player.is_processing_input() or kit.desktop == null:
		push_error("Cancel did not restore audio or controls")
		return
	print("CIEL_ADDONS_READY ",JSON.stringify({"game":"Signal Garden","settings":init.data.settings.status,
		"desktop":init.data.desktop.status,"progress":kit.load_progress().status}))
