extends Control

const Store = preload("res://addons/ciel_save/save_manager.gd")
const Schema = preload("res://demo/player_schema.gd")
var store := Store.new("demo", Schema.VERSION, Schema.decode)
var state := {"name": "Ciel", "hp": 100, "gold": 0, "stage": 1}
var stats := Label.new()
var message := Label.new()
var slot := "one"

func _ready() -> void:
	var panel := VBoxContainer.new()
	panel.position = Vector2(42, 40)
	panel.custom_minimum_size = Vector2(636, 320)
	panel.add_theme_constant_override("separation", 17)
	add_child(panel)
	var title := Label.new()
	title.text = "CielKit   /   SaveManager"
	title.add_theme_font_size_override("font_size", 30)
	panel.add_child(title)
	stats.add_theme_font_size_override("font_size", 22)
	panel.add_child(stats)
	var actions := HBoxContainer.new()
	panel.add_child(actions)
	for entry in [["Play turn", play_turn], ["Save", save_game], ["Load", load_game], ["Switch slot", switch_slot]]:
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size = Vector2(150, 48)
		button.pressed.connect(entry[1])
		actions.add_child(button)
	panel.add_child(message)
	var hint := Label.new()
	hint.text = "Play turn changes memory only. Save to keep it.\nLoad restores the latest valid generation. Each slot has its own history."
	panel.add_child(hint)
	load_game()

func _show(text: String) -> void:
	stats.text = "Slot %s     HP %d     Gold %d     Stage %d" % [slot, state.hp, state.gold, state.stage]
	message.text = text

func play_turn() -> void:
	state.hp = maxi(0, state.hp - 5)
	state.gold = mini(999999, state.gold + 10)
	state.stage = mini(999, state.stage + 1)
	_show("Unsaved changes")

func save_game() -> void:
	var result := store.save_slot(slot, state)
	_show("Saved generation %d" % result.generation if result.ok else "Save: " + result.status)

func load_game() -> void:
	var result := store.read_slot(slot)
	if result.ok:
		state = result.data
		_show("Load: %s    generation %d    migrated: %s" % [result.status, result.generation, result.migrated])
	else:
		_show("Load: " + result.status)

func switch_slot() -> void:
	slot = "two" if slot == "one" else "one"
	state = {"name": "Ciel", "hp": 100, "gold": 0, "stage": 1}
	load_game()
