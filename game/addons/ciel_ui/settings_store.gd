extends RefCounted
## One SaveManager slot for the entire settings snapshot.
const Store = preload("res://addons/ciel_save/save_manager.gd")
const AudioSchema = preload("res://addons/ciel_audio/preferences.gd")
const Helper = preload("res://addons/ciel_input/input_helper.gd")
const VERSION := 1
const SLOT := "settings"
var _store: RefCounted

func _init(game_id: String) -> void:
	_store = Store.new(game_id, VERSION, decode)

static func decode(version: int, data: Dictionary) -> Variant:
	if version != VERSION or data.size() != 2:
		return null
	if typeof(data.get("audio")) != TYPE_DICTIONARY or typeof(data.get("bindings")) != TYPE_DICTIONARY:
		return null
	var audio: Variant = AudioSchema.decode(1, data.audio)
	var bindings: Variant = Helper.normalize(data.bindings)
	if audio == null or bindings == null:
		return null
	return {"audio":audio, "bindings":bindings}

func save(data: Dictionary) -> Dictionary:
	return _store.save_slot(SLOT, data)

func restore(mixer, controls) -> Dictionary:
	var result: Dictionary = _store.read_slot(SLOT)
	if result.ok:
		var levels: Dictionary = result.data.audio
		controls.apply_bindings(result.data.bindings)
		mixer.set_levels(levels.bgm,levels.se,levels.muted)
	return result
