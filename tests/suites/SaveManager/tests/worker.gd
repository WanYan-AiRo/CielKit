extends SceneTree
const Store = preload("res://addons/ciel_save/save_manager.gd")
const Schema = preload("res://demo/player_schema.gd")

class PausedStore extends Store:
	func _commit(_stage: String, _destination: String) -> Error:
		var marker := FileAccess.open("res://paused", FileAccess.WRITE)
		marker.store_string("staged")
		marker.close()
		OS.delay_msec(30000)
		return FAILED

class FailedStore extends Store:
	func _commit(_stage: String, _destination: String) -> Error:
		return FAILED

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not args[0].begins_with("test_"):
		quit(2)
		return
	var game := args[0]
	var task := args[1]
	var slot := args[2]
	var store := Store.new(game, Schema.VERSION, Schema.decode)
	var result := {}
	match task:
		"where":
			result = {"path": ProjectSettings.globalize_path("user://cielkit_saves/game_" + game)}
		"load":
			result = store.read_slot(slot)
		"resave":
			var loaded := store.read_slot(slot)
			result = store.save_slot(slot, loaded.data)
		"demo":
			var scene = load("res://demo/main.tscn").instantiate()
			scene.store = store
			root.add_child(scene)
			var buttons = scene.get_child(0).get_child(2)
			buttons.get_child(0).pressed.emit()
			buttons.get_child(1).pressed.emit()
			buttons.get_child(0).pressed.emit()
			buttons.get_child(2).pressed.emit()
			var restored: Dictionary = scene.state.duplicate()
			buttons.get_child(3).pressed.emit()
			result = {"restored": restored, "slot": scene.slot, "second": scene.state, "message": scene.message.text}
			scene.free()
		_:
			if task == "pause":
				store = PausedStore.new(game, Schema.VERSION, Schema.decode)
			if task == "fail":
				store = FailedStore.new(game, Schema.VERSION, Schema.decode)
			var data := {"name": "勇者シエル", "hp": 90, "gold": task.to_int(), "stage": 3}
			if task == "bad":
				data.hp = 101
			result = store.save_slot(slot, data)
	print("CIEL_SAVE_TEST ", JSON.stringify(result))
	quit()
