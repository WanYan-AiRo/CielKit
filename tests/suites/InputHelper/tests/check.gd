extends SceneTree
const InputHelper = preload("res://addons/ciel_input/input_helper.gd")
const Prefs = preload("res://addons/ciel_input/preferences.gd")
var h = InputHelper.new()
var prefs = Prefs.new("input_test")
var last := ""
var failures := 0
var total := 0

func _init() -> void:
	call_deferred("run")

func check(id: String, ok: bool, details: Dictionary = {}) -> void:
	total += 1
	if not ok:
		failures += 1
	print("CHECK ",JSON.stringify({"id":id,"ok":ok,"details":details}))

func key(code: int, down := true, echo := false, ctrl := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = down
	e.echo = echo
	e.ctrl_pressed = ctrl
	h.feed_event(e)

func pad(code: int, down := true, id := 1) -> void:
	var e := InputEventJoypadButton.new()
	e.device = id
	e.button_index = code
	e.pressed = down
	h.feed_event(e)

func stick(x: float, id := 1) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_LEFT_X
	e.axis_value = x
	e.device = id
	h.feed_event(e)

func unit() -> void:
	var frame: Dictionary
	check("defaults", h.label("jump") == "Space" and h.label("dash") == "K" and h.device == "keyboard")
	key(KEY_A)
	frame = h.take_frame()
	check("key_down",frame.axis == -1 and frame.down == ["move_left"] and frame.pressed == ["move_left"])
	key(KEY_A,true,true)
	frame = h.take_frame()
	check("echo",frame.pressed.is_empty() and frame.axis == -1)
	key(KEY_D)
	check("opposed",h.take_frame().axis == 0)
	key(KEY_A,false)
	frame = h.take_frame()
	check("release",frame.released == ["move_left"] and frame.axis == 1)
	key(KEY_D,false)
	h.take_frame()
	key(KEY_SPACE)
	key(KEY_SPACE,false)
	frame = h.take_frame()
	check("quick_tap",frame.pressed == ["jump"] and frame.released == ["jump"] and frame.down.is_empty())
	pad(JOY_BUTTON_A)
	frame = h.take_frame()
	check("south",h.device == "pad" and h.pad_id == 1 and h.label("jump") == "A / South" and frame.pressed == ["jump"])
	key(KEY_Z)
	key(KEY_SPACE,true,true)
	key(KEY_D,true,false,true)
	key(KEY_D,false)
	h.feed_event(InputEventMouseMotion.new())
	check("ignored",h.device == "pad" and h.take_frame().pressed.is_empty())
	key(KEY_SPACE)
	frame = h.take_frame()
	check("switch",h.device == "keyboard" and frame.pressed.is_empty() and frame.down == ["jump"])
	pad(JOY_BUTTON_A,false)
	frame = h.take_frame()
	check("shared_hold",frame.down == ["jump"] and frame.released.is_empty() and h.device == "keyboard")
	key(KEY_SPACE,false)
	check("last_release",h.take_frame().released == ["jump"])
	stick(0.50)
	check("drift",h.take_frame().axis == 0 and h.device == "keyboard")
	stick(-0.8)
	check("stick_left",h.take_frame().axis == -1 and h.device == "pad")
	stick(-0.41)
	check("stick_hold",h.take_frame().axis == -1)
	stick(0.92)
	frame = h.take_frame()
	check("stick_reverse",frame.axis == 1 and frame.released == ["move_left"] and frame.pressed == ["move_right"])
	stick(0.25)
	check("stick_release",h.take_frame().axis == 0)
	pad(JOY_BUTTON_DPAD_LEFT)
	stick(-0.91)
	pad(JOY_BUTTON_DPAD_LEFT,false)
	check("dpad_stick",h.take_frame().axis == -1)
	pad(JOY_BUTTON_B,true,2)
	Input.joy_connection_changed.emit(1,false)
	frame = h.take_frame()
	check("unplug_other",frame.down == ["dash"] and h.pad_id == 2 and frame.axis == 0)
	Input.joy_connection_changed.emit(2,false)
	frame = h.take_frame()
	check("unplug_active",frame.down.is_empty() and h.device == "keyboard" and frame.released == ["dash"])
	Input.joy_connection_changed.emit(2,true)
	var before: String = h.device
	pad(JOY_BUTTON_B,true,2)
	check("reconnect",before == "keyboard" and h.device == "pad" and h.take_frame().pressed == ["dash"])
	h.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check("focus_out",h.take_frame().down.is_empty())
	h.begin_rebind("jump","keyboard")
	pad(JOY_BUTTON_X)
	check("listen_isolated",h.pending_action == "jump" and h.take_frame().down.is_empty())
	key(KEY_D)
	check("duplicate",last == "conflict" and h.pending_action == "jump" and h.label("jump","keyboard") == "Space")
	key(KEY_F1)
	check("unsupported",last == "unsupported" and h.pending_action == "jump")
	key(KEY_ESCAPE)
	check("cancel",last == "cancelled" and h.pending_action == "" and h.label("jump","keyboard") == "Space")
	h.begin_rebind("jump","keyboard")
	key(KEY_J)
	frame = h.take_frame()
	check("bind_key",frame.down.is_empty() and h.label("jump") == "J" and last == "bound")
	key(KEY_J,false)
	key(KEY_SPACE)
	var ignored: bool = h.take_frame().pressed.is_empty()
	key(KEY_J)
	check("new_key",ignored and h.take_frame().pressed == ["jump"])
	h.begin_rebind("dash","pad")
	pad(JOY_BUTTON_X)
	pad(JOY_BUTTON_X,false)
	pad(JOY_BUTTON_B)
	ignored = h.take_frame().down.is_empty()
	pad(JOY_BUTTON_X)
	check("bind_pad",ignored and h.label("dash") == "X / West" and h.take_frame().pressed == ["dash"])
	h.clear_state()
	h.inject("jump",true)
	frame = h.take_frame()
	check("inject",frame.pressed == ["jump"] and h.device == "pad" and not h.inject("other",true))
	h.inject("jump",false)
	var snapshot: Dictionary = h.bindings()
	snapshot.pad.dash = 999
	check("atomic",not h.apply_bindings(snapshot) and h.label("dash") == "X / West")
	snapshot = h.bindings()
	snapshot.keyboard.move_left = 1.5
	check("fraction",not h.apply_bindings(snapshot))
	snapshot = h.bindings()
	snapshot.pad.dash = snapshot.pad.jump
	check("duplicate_map",not h.apply_bindings(snapshot) and not h.apply_bindings({}))
	h.reset_defaults()
	check("reset",h.bindings() == InputHelper.DEFAULTS and h.take_frame().released.is_empty())

func save_test() -> void:
	check("empty",prefs.restore(h).status == "empty" and h.bindings() == InputHelper.DEFAULTS)
	var old: Dictionary = h.bindings()
	old.keyboard.jump = KEY_W
	h.apply_bindings(old)
	var a: Dictionary = prefs.save(h)
	h.begin_rebind("jump","keyboard")
	key(KEY_J)
	h.begin_rebind("dash","pad")
	pad(JOY_BUTTON_X)
	var b: Dictionary = prefs.save(h)
	check("written",a.ok and b.ok and a.generation == 1 and b.generation == 2)
	check("future",Prefs.decode(2,h.bindings()) == null)

func load_test() -> void:
	var result: Dictionary = prefs.restore(h)
	var bindings: Dictionary = h.bindings()
	check("restored",result.ok and result.generation == 2 and bindings.keyboard.jump == KEY_J and bindings.pad.dash == JOY_BUTTON_X,bindings)
	key(KEY_J)
	pad(JOY_BUTTON_X)
	check("restored_input",h.take_frame().pressed == ["jump","dash"])
	for side in ["b","a"]:
		var f := FileAccess.open("user://cielkit_saves/game_input_test/slot_bindings."+side+".sav",FileAccess.WRITE)
		f.store_string("broken")
		f.close()
		result = prefs.restore(h)
		if side == "b":
			check("recovered",result.status == "recovered" and h.label("jump","keyboard") == "W" and h.label("dash","pad") == "B / East",h.bindings())
		else:
			check("blocked",result.status == "corrupt" and prefs.save(h).status == "corrupt" and h.label("jump","keyboard") == "W")

func demo_test() -> void:
	var demo = load("res://demo/main.tscn").instantiate()
	root.add_child(demo)
	demo.frozen = true
	demo.get_node("keyboardjump").pressed.emit()
	var event := InputEventKey.new()
	event.keycode = KEY_J
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	check("ui_bind", demo.get_node("keyboardjump").text == "J" and demo.controls.take_frame().pressed.is_empty())
	demo.get_node("Save").pressed.emit()
	demo.get_node("Defaults").pressed.emit()
	var reset_ok: bool = demo.get_node("keyboardjump").text == "Space"
	demo.get_node("Load").pressed.emit()
	check("ui_load",reset_ok and demo.get_node("keyboardjump").text == "J")
	var event2 := InputEventJoypadButton.new()
	event2.device = 3
	event2.button_index = JOY_BUTTON_A
	event2.pressed = true
	Input.parse_input_event(event2)
	Input.flush_buffered_events()
	check("ui_prompt",demo.device_tag.text.contains("GAMEPAD") and demo.controls.label("jump") == "A / South")
	demo.free()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not str(ProjectSettings.get_setting("application/config/name")).begins_with("input_test_"):
		printerr("Run tests/verify.py on a temporary copy")
		quit(2)
		return
	h.binding_result.connect(func(_action: String, status: String): last = status)
	var previous := InputMap.get_actions()
	match args[0]:
		"unit":
			root.add_child(h)
			unit()
			check("inputmap",previous == InputMap.get_actions())
		"save":
			save_test()
		"load":
			load_test()
		"demo":
			demo_test()
		_:
			quit(2)
			return
	h.free()
	print("DONE ",total," failed=",failures)
	quit(0 if failures == 0 else 1)
