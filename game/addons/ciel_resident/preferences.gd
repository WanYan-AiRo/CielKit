extends RefCounted
const Store = preload("res://addons/ciel_save/save_manager.gd")
const DEFAULTS := {"borderless":true, "transparent":true, "topmost":true, "screen":0, "gap":12}
const SLOT := "desktop"
var _store

func _init(game_id: String) -> void:
	_store = Store.new(game_id,1,decode)

static func decode(version: int, data: Dictionary) -> Variant:
	if version != 1 or data.size() != DEFAULTS.size():
		return null
	var result := {}
	for key in ["borderless","transparent","topmost"]:
		if typeof(data.get(key)) != TYPE_BOOL:
			return null
		result[key] = data[key]
	for key in ["screen","gap"]:
		var n: Variant = data.get(key)
		if typeof(n) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(n)):
			return null
		if n < 0 or n > (63 if key == "screen" else 256) or n != int(n):
			return null
		result[key] = int(n)
	return result

func read() -> Dictionary:
	return _store.read_slot(SLOT)

func write(data: Dictionary) -> Dictionary:
	return _store.save_slot(SLOT,data)
