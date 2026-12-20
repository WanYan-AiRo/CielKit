extends RefCounted
## Optional two-generation settings. Independent of audio and gameplay saves.
const Store = preload("res://addons/ciel_save/save_manager.gd")
const Helper = preload("res://addons/ciel_input/input_helper.gd")
const SLOT := "bindings"
const VERSION := 1
var store: RefCounted

func _init(game_id: String) -> void:
	store = Store.new(game_id, VERSION, decode)

static func decode(version: int, data: Dictionary) -> Variant:
	return Helper.normalize(data) if version == VERSION else null

func save(helper) -> Dictionary:
	return store.save_slot(SLOT, helper.bindings())

func restore(helper) -> Dictionary:
	var result: Dictionary = store.read_slot(SLOT)
	if result.ok and not helper.apply_bindings(result.data):
		return {"ok":false,"status":"invalid_data"}
	return result
