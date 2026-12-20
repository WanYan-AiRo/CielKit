extends Node
## One local player. No modification of project InputMap or Autoload.
## Read take_frame() once at each physics tick. Share the returned value.
signal prompts_changed
signal binding_result(action: String, result: String)

const ACTIONS := ["move_left", "move_right", "jump", "dash"]
const DEFAULTS := {
	"keyboard": {"move_left": KEY_A, "move_right": KEY_D, "jump": KEY_SPACE, "dash": KEY_K},
	"pad": {"move_left": JOY_BUTTON_DPAD_LEFT, "move_right": JOY_BUTTON_DPAD_RIGHT,
			"jump": JOY_BUTTON_A, "dash": JOY_BUTTON_B}
}
const PAD_NAMES := {
	JOY_BUTTON_A: "A / South", JOY_BUTTON_B: "B / East",
	JOY_BUTTON_X: "X / West", JOY_BUTTON_Y: "Y / North",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down"
}
const PRESS := 0.55
const RELEASE := 0.35

var device := "keyboard"
var pad_id := -1
var pending_action := ""
var pending_device := ""
var _map := DEFAULTS.duplicate(true)
var _sources := {} # A physical source can hold one action, an action may have many sources.
var _pressed := {}
var _released := {}

func _enter_tree() -> void:
	Input.joy_connection_changed.connect(_on_joy_connection_changed)

func _exit_tree() -> void:
	Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	clear_state()
	cancel_rebind()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		clear_state()
		cancel_rebind()

static func _allowed(kind: String, code: int) -> bool:
	if kind == "keyboard":
		return (code >= KEY_A and code <= KEY_Z) or (code >= KEY_0 and code <= KEY_9) or code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SPACE, KEY_ENTER]
	return kind == "pad" and PAD_NAMES.has(code)

static func normalize(data: Dictionary) -> Variant:
	if data.size() != 2:
		return null
	var result := {}
	for kind in ["keyboard", "pad"]:
		var row: Variant = data.get(kind)
		if typeof(row) != TYPE_DICTIONARY or row.size() != ACTIONS.size():
			return null
		var changed := {}
		for action in ACTIONS:
			var n: Variant = row.get(action)
			if typeof(n) != TYPE_INT and typeof(n) != TYPE_FLOAT:
				return null
			if not is_finite(n) or n < 0 or n > 33554431 or n != int(n):
				return null
			var code := int(n)
			if not _allowed(kind, code) or code in changed.values():
				return null
			changed[action] = code
		result[kind] = changed
	return result

func bindings() -> Dictionary:
	return _map.duplicate(true)

func apply_bindings(data: Dictionary) -> bool:
	var checked: Variant = normalize(data)
	if checked == null:
		return false
	clear_state()
	cancel_rebind()
	_map = checked
	prompts_changed.emit()
	return true

func reset_defaults() -> void:
	apply_bindings(DEFAULTS)

func label(action: String, kind := "") -> String:
	var which := device if kind == "" else kind
	if action not in ACTIONS or not _map.has(which):
		return "?"
	var code: int = _map[which][action]
	if which == "keyboard":
		return OS.get_keycode_string(code)
	return PAD_NAMES[code]

func begin_rebind(action: String, kind: String) -> bool:
	if action not in ACTIONS or not _map.has(kind):
		return false
	clear_state()
	pending_action = action
	pending_device = kind
	prompts_changed.emit()
	return true

func cancel_rebind() -> void:
	if pending_action.is_empty():
		return
	var old := pending_action
	pending_action = ""
	pending_device = ""
	binding_result.emit(old, "cancelled")
	prompts_changed.emit()

func _bind(kind: String, code: int) -> void:
	if kind != pending_device:
		return
	var action := pending_action
	if not _allowed(kind, code):
		binding_result.emit(action, "unsupported")
		return
	for other in ACTIONS:
		if other != action and _map[kind][other] == code:
			binding_result.emit(action, "conflict")
			return
	_map[kind][action] = code
	pending_action = ""
	pending_device = ""
	binding_result.emit(action, "bound")
	prompts_changed.emit()

func _select(kind: String, id: int) -> void:
	if device != kind or id != pad_id:
		device = kind
		pad_id = id
		prompts_changed.emit()

func clear_state() -> void:
	_sources.clear()
	_pressed.clear()
	_released.clear()

func _release(source: String) -> void:
	if not _sources.has(source):
		return
	var action: String = _sources[source]
	_sources.erase(source)
	if action not in _sources.values():
		_released[action] = true

func _press(source: String, action: String) -> bool:
	if _sources.get(source) == action:
		return false
	_release(source)
	if action not in _sources.values():
		_pressed[action] = true
	_sources[source] = action
	return true

func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if connected:
		return
	for source in _sources.keys():
		if source.begins_with("p%d:" % id):
			_release(source)
	if device == "pad" and id == pad_id:
		_select("keyboard", -1)

func _axis(event: InputEventJoypadMotion) -> void:
	if event.axis != JOY_AXIS_LEFT_X or not pending_action.is_empty():
		return
	var x := event.axis_value
	if not is_finite(x):
		return
	var source := "p%d:axis" % event.device
	if absf(x) >= PRESS:
		if _press(source, "move_left" if x < 0 else "move_right"):
			_select("pad", event.device)
	elif absf(x) <= RELEASE or (x < 0 and _sources.get(source) == "move_right") or (x > 0 and _sources.get(source) == "move_left"):
		_release(source)

func _input(event: InputEvent) -> void:
	var was_listening := not pending_action.is_empty()
	feed_event(event)
	if was_listening and (event is InputEventKey or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()

func feed_event(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		_axis(event)
		return
	var kind: String
	var code: int
	var id := -1
	var source: String
	if event is InputEventKey:
		if event.echo:
			return
		code = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		if code == KEY_ESCAPE and event.pressed:
			cancel_rebind()
			return
		if event.pressed and (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
			return
		kind = "keyboard"
		source = "k:%d" % code
	elif event is InputEventJoypadButton:
		id = event.device
		code = event.button_index
		kind = "pad"
		source = "p%d:b%d" % [id,code]
	else:
		return
	if not event.pressed:
		_release(source)
		return
	if not pending_action.is_empty():
		if pending_device == kind:
			_select(kind,id)
			_bind(kind,code)
		return
	for action in ACTIONS:
		if _map[kind][action] == code:
			if _press(source,action):
				_select(kind,id)
			return

# Replay actions are independent of bindings and never switch the visible device.
func inject(action: String, down: bool) -> bool:
	if action not in ACTIONS or not pending_action.is_empty():
		return false
	if down:
		_press("r:" + action, action)
	else:
		_release("r:" + action)
	return true

func take_frame() -> Dictionary:
	var frame := {"down":[], "pressed":[], "released":[], "axis":0}
	for action in ACTIONS:
		if action in _sources.values():
			frame.down.append(action)
		if _pressed.has(action):
			frame.pressed.append(action)
		if _released.has(action):
			frame.released.append(action)
	frame.axis = int("move_right" in frame.down) - int("move_left" in frame.down)
	_pressed.clear()
	_released.clear()
	return frame
