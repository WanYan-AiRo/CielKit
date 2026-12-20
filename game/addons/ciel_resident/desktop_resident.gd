extends Node
## Attach one instance to a standalone window. The caller owns the game loop.
const Prefs = preload("res://addons/ciel_resident/preferences.gd")
signal changed
signal recovered(reason: String)
var window: Window
var native := false
var alpha_available := false
var screen_index := 0
var work_area := Rect2i()
var last_reason := ""
var _prefs := Prefs.DEFAULTS.duplicate()
var _storage
var _indicator: StatusIndicator
var _deadline := 0
var _next_poll := 0
var _hover_start := -1
var _layout := []
var _minimized := false
var _original := {}
var _started := false

static func choose_screen(requested: int, count: int, primary: int) -> int:
	if count < 1:
		return -1
	if requested >= 0 and requested < count:
		return requested
	return clampi(primary,0,count-1)

static func usable(screen: Rect2i, area: Rect2i) -> Rect2i:
	var clipped := screen.intersection(area)
	return clipped if clipped.has_area() else screen

static func bottom(area: Rect2i, outer: Vector2i, gap: int) -> Vector2i:
	var space := area.size - outer
	return area.position + Vector2i(maxi(0,floori(space.x*0.5)),maxi(0,space.y-maxi(0,gap)))

func start(game_id: String, tray_icon: Texture2D = null) -> Dictionary:
	if _started or not is_inside_tree():
		return {"ok":false, "status":"invalid_state"}
	_started = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	window = get_window()
	_storage = Prefs.new(game_id)
	var record: Dictionary = _storage.read()
	if record.ok:
		_prefs = record.data.duplicate()
	native = DisplayServer.get_name() != "headless" and not window.is_embedded()
	if native:
		_original = {"borderless":window.borderless,"transparent":window.transparent,
			"bg":window.transparent_bg,"topmost":window.always_on_top,"pos":window.position}
		window.mouse_passthrough = false
		alpha_available = DisplayServer.is_window_transparency_available() and ProjectSettings.get_setting("display/window/per_pixel_transparency/allowed",false)
		if tray_icon != null and DisplayServer.has_feature(DisplayServer.FEATURE_STATUS_INDICATOR):
			_indicator = StatusIndicator.new()
			_indicator.icon = tray_icon
			_indicator.tooltip = window.title
			_indicator.pressed.connect(_on_tray)
			add_child(_indicator)
	_apply()
	return record

func settings() -> Dictionary:
	return _prefs.duplicate()

func configure(data: Dictionary) -> bool:
	var normalized: Variant = Prefs.decode(1,data)
	if not _started or normalized == null:
		return false
	_prefs = normalized
	_apply()
	return true

func save() -> Dictionary:
	if not _started:
		return {"ok":false,"status":"not_ready"}
	return _storage.write(_prefs)

func _apply() -> void:
	if native:
		window.borderless = _prefs.borderless
		window.always_on_top = _prefs.topmost
		var alpha: bool = _prefs.transparent and alpha_available
		window.transparent = alpha
		window.transparent_bg = alpha and window.transparent
		reposition()
	changed.emit()

func reposition() -> void:
	_layout.clear()
	_sync_layout()

func _sync_layout() -> void:
	if not native or window.mode != Window.MODE_WINDOWED:
		return
	var count := DisplayServer.get_screen_count()
	var selected := choose_screen(_prefs.screen,count,DisplayServer.get_primary_screen())
	if selected < 0:
		return
	var full := Rect2i(DisplayServer.screen_get_position(selected),DisplayServer.screen_get_size(selected))
	if not full.has_area():
		return
	var area := usable(full,DisplayServer.screen_get_usable_rect(selected))
	var outer := window.get_size_with_decorations()
	var inset := window.position-window.get_position_with_decorations()
	var signature := [count,selected,area,outer,inset,_prefs.gap]
	if signature == _layout:
		return
	_layout = signature
	work_area = area
	screen_index = selected
	var desired := bottom(area,outer,_prefs.gap)
	window.position = desired + inset
	changed.emit()

func has_indicator() -> bool:
	return is_instance_valid(_indicator)

func seconds_left() -> float:
	return maxf(0.0,(_deadline-Time.get_ticks_msec())/1000.0)

func passing() -> bool:
	return _deadline != 0

# Always time limited, even without an indicator or keyboard focus.
func pass_for(seconds: float = 10.0) -> bool:
	if not native or not is_finite(seconds) or seconds <= 0 or window.mode != Window.MODE_WINDOWED:
		return false
	_deadline = Time.get_ticks_msec()+roundi(clampf(seconds,1.0,30.0)*1000)
	_hover_start = -1
	window.mouse_passthrough = true
	if not window.mouse_passthrough:
		_deadline = 0
		return false
	changed.emit()
	return true

func interact(reason := "manual") -> void:
	if not native:
		return
	var active := passing()
	_deadline = 0
	_hover_start = -1
	window.mouse_passthrough = false
	if active:
		last_reason = reason
		recovered.emit(reason)
		changed.emit()

func minimize() -> void:
	if native:
		interact("minimize")
		window.mode = Window.MODE_MINIMIZED
		_minimized = true

func restore_window() -> void:
	if native:
		interact("restore")
		window.mode = Window.MODE_WINDOWED
		_minimized = false
		reposition()
		window.grab_focus()

func _on_tray(button: int, _where: Vector2i) -> void:
	if button == MOUSE_BUTTON_LEFT:
		restore_window()

func _input(event: InputEvent) -> void:
	if passing() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		interact("escape")
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if not native:
		return
	var now := Time.get_ticks_msec()
	if passing():
		if now >= _deadline:
			interact("timeout")
		elif window.mode == Window.MODE_MINIMIZED:
			interact("minimize")
		else:
			# Global cursor polling works after the foreground app loses focus on X11.
			var cursor := DisplayServer.mouse_get_position()-window.position
			if Rect2i(0,0,window.size.x,60).has_point(cursor):
				if _hover_start < 0:
					_hover_start = now
				elif now-_hover_start >= 1000:
					interact("hover")
			else:
				_hover_start = -1
	if now >= _next_poll:
		_next_poll = now+400
		if window.mode == Window.MODE_MINIMIZED:
			_minimized = true
		elif _minimized:
			_minimized = false
			reposition()
		else:
			_sync_layout()

func _exit_tree() -> void:
	if native and is_instance_valid(window):
		# Never leave the host window click-through when this node is removed.
		window.mouse_passthrough = false
		window.always_on_top = _original.topmost
		window.transparent = _original.transparent
		window.transparent_bg = _original.bg
		window.borderless = _original.borderless
		if window.mode == Window.MODE_WINDOWED:
			window.position = _original.pos
	native = false
	_started = false
	_deadline = 0
