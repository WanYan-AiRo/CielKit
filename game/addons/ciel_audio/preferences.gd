extends RefCounted
## Optional SaveManager adapter. No coupling from audio_manager.gd to storage.
const Store = preload("res://addons/ciel_save/save_manager.gd")
const VERSION := 1
var _store: RefCounted

func _init(game_id: String) -> void:
	_store = Store.new(game_id, VERSION, decode)

static func decode(version: int, data: Dictionary) -> Variant:
	if version != VERSION or data.size() != 3 or typeof(data.get("muted")) != TYPE_BOOL:
		return null
	for key in ["bgm", "se"]:
		var value: Variant = data.get(key)
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return null
		if not is_finite(value) or value < 0 or value > 100 or value != int(value):
			return null
	return {"bgm": int(data.bgm), "se": int(data.se), "muted": data.muted}

func save(mixer) -> Dictionary:
	return _store.save_slot("audio", mixer.settings())

func restore(mixer) -> Dictionary:
	var result: Dictionary = _store.read_slot("audio")
	if result.ok:
		var data: Dictionary = result.data
		mixer.set_levels(data.bgm, data.se, data.muted)
	return result
