extends Control
const Helper = preload("res://addons/ciel_input/input_helper.gd")
const Prefs = preload("res://addons/ciel_input/preferences.gd")
const GREEN := Color("71f0c5")
const ORANGE := Color("ffc988")
const WHITE := Color("eff5ff")
const SOFT := Color("a4b6d6")
const DARK := Color("101927")
const CARD := Color("19263e")
const NAMES := ["Left", "Right", "Jump", "Dash"]
var controls = Helper.new()
var prefs = Prefs.new("input_lab")
var keys := {}
var status: Label
var device_tag: Label
var keyboard_title: Label
var pad_title: Label
var held := []
var x := 242
var y := 0
var vy := 0
var face := 1
var dash_frames := 0
var jumps := 0
var dashes := 0
var frozen := false

func _box(color: Color, r := 9) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(r)
	return box

func _label(s: String, px: int, py: int, size_px: int, color := WHITE) -> Label:
	var item := Label.new()
	item.text = s
	item.position = Vector2(px,py)
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_theme_font_size_override("font_size", size_px)
	item.add_theme_color_override("font_color",color)
	add_child(item)
	return item

func _button(id: String, s: String, px: int, py: int, w: int, handler: Callable) -> Button:
	var item := Button.new()
	item.name = id
	item.focus_mode = Control.FOCUS_NONE
	item.position = Vector2(px,py)
	item.size = Vector2(w,37)
	item.text = s
	item.add_theme_font_size_override("font_size",16)
	item.add_theme_stylebox_override("normal",_box(Color("324461"),7))
	item.add_theme_stylebox_override("hover",_box(Color("465e83"),7))
	item.add_theme_stylebox_override("pressed",_box(Color("21314e"),7))
	item.pressed.connect(handler)
	add_child(item)
	return item

func _ready() -> void:
	add_child(controls)
	_label("CielKit", 73, 17, 27)
	_label("/  Input Lab", 182, 23, 20,SOFT)
	device_tag = _label("", 704, 25, 16, GREEN)
	_label("PLAYGROUND",54,95,14,Color("d8e3ff"))
	_label("Bindings",53,367,23)
	_label("Select a key or button, then press its replacement.  Esc cancels.",241,373,16,SOFT)
	keyboard_title = _label("KEYBOARD",253,416,14,GREEN)
	pad_title = _label("GAMEPAD",525,416,14,ORANGE)
	_label("ACTION",65,416,14,SOFT)
	for i in 4:
		var action: String = Helper.ACTIONS[i]
		_label(NAMES[i], 68, 450+i*44, 17)
		for kind in ["keyboard","pad"]:
			var start := 250 if kind == "keyboard" else 522
			keys[kind+action] = _button(kind+action,"",start,443+i*44,245,_listen.bind(action,kind))
	_button("Save","Save",790,443,115,save_keys)
	_button("Load","Load",790,487,115,load_keys)
	_button("Defaults","Defaults",790,531,115,reset_keys)
	_button("ResetRun","Recenter",790,575,115,reset_actor)
	status = _label("",36,634,16,SOFT)
	controls.prompts_changed.connect(_refresh)
	controls.binding_result.connect(_binding_result)
	load_keys()
	_refresh()

func _listen(action: String, kind: String) -> void:
	controls.begin_rebind(action,kind)
	status.text = "Waiting for a %s input for %s.   Esc cancels." % [kind,action]

func _binding_result(_action: String, result: String) -> void:
	status.text = {"cancelled":"Cancelled.", "bound":"Binding changed. Save to keep these settings.",
		"conflict":"Already assigned. Choose another input or press Esc.",
		"unsupported":"Unsupported input. Choose another input or press Esc."}[result]

func _refresh() -> void:
	var pad: bool = controls.device == "pad"
	device_tag.text = "GAMEPAD   /   %d" % controls.pad_id if pad else "KEYBOARD"
	device_tag.add_theme_color_override("font_color",ORANGE if pad else GREEN)
	keyboard_title.add_theme_color_override("font_color",SOFT if pad else GREEN)
	pad_title.add_theme_color_override("font_color",ORANGE if pad else SOFT)
	for action in Helper.ACTIONS:
		for kind in ["keyboard","pad"]:
			var btn: Button = keys[kind+action]
			var waiting: bool = action == controls.pending_action and kind == controls.pending_device
			btn.text = "Press input ..." if waiting else controls.label(action,kind)
			btn.add_theme_stylebox_override("normal",_box(Color("834834") if waiting else (Color("314665") if kind == controls.device else Color("23334d")),7))
	queue_redraw()

func save_keys() -> void:
	if not controls.pending_action.is_empty():
		controls.cancel_rebind()
	var result: Dictionary = prefs.save(controls)
	status.text = "Saved bindings   /   generation %d" % result.generation if result.ok else "Save: " + result.status

func load_keys() -> void:
	controls.cancel_rebind()
	var result: Dictionary = prefs.restore(controls)
	status.text = "Use A / D or the left stick to move. Jump and dash to try the controls." if result.status == "empty" else "Load: " + result.status

func reset_keys() -> void:
	controls.reset_defaults()
	status.text = "Default bindings restored in memory. Save to keep them."

func reset_actor() -> void:
	controls.clear_state()
	held = []
	x = 242
	y = 0
	vy = 0
	face = 1
	dash_frames = 0
	jumps = 0
	dashes = 0
	queue_redraw()

func _physics_process(_delta: float) -> void:
	if frozen:
		return
	advance(controls.take_frame())

# A fixed 60 Hz motion model for device-to-device comparisons.
func advance(frame: Dictionary) -> void:
	held = frame.down
	if frame.axis != 0:
		face = frame.axis
	if "jump" in frame.pressed and y == 0:
		vy = 12
		jumps += 1
	if "dash" in frame.pressed and dash_frames == 0:
		dash_frames = 8
		dashes += 1
	x = clampi(x + (face * 13 if dash_frames > 0 else frame.axis * 4),62,898)
	dash_frames = maxi(dash_frames-1,0)
	y = maxi(y + vy,0)
	vy = vy-1 if y > 0 else 0
	queue_redraw()

func snapshot() -> Array:
	return [x,y,vy,face,dash_frames,jumps,dashes]

func _draw() -> void:
	var accent := GREEN if controls.device == "keyboard" else ORANGE
	draw_style_box(_box(Color("21324c"),10),Rect2(31,18,34,34))
	draw_line(Vector2(39,35),Vector2(57,35),GREEN,5)
	draw_line(Vector2(48,26),Vector2(48,44),GREEN,5)
	draw_circle(Vector2(686,36),5,accent)
	draw_style_box(_box(Color("1c2c52"),15),Rect2(30,78,900,174))
	for i in 65:
		draw_circle(Vector2(45+(i*137)%862,88+(i*i*17)%97),1.4 if i%4==0 else 0.8,Color("94b5eb"))
	draw_circle(Vector2(796,143),36,Color("354e7b"))
	draw_circle(Vector2(796,143),28,Color("ffcf9c"))
	for layer in 2:
		var edge := PackedVector2Array([Vector2(30,230)])
		for i in 31:
			edge.append(Vector2(30+30*i,186+23*layer-abs(sin(i*0.58+layer*2))*(29-layer*7)))
		edge.append(Vector2(930,230))
		draw_colored_polygon(edge,Color("304671") if layer==0 else Color("233657"))
	draw_rect(Rect2(30,228,900,19),Color("17263c"))
	draw_line(Vector2(30,228),Vector2(930,228),Color("668fbd"),3)
	for i in 30:
		draw_line(Vector2(39+30*i,234),Vector2(35+30*i,240),Color("324764"),2)
	draw_set_transform(Vector2(x,228-y),0,Vector2(face,1))
	if dash_frames > 0:
		for i in 3:
			draw_line(Vector2(-19,-8-i*9),Vector2(-62-i*7,-8-i*9),accent,3)
	draw_rect(Rect2(-12,-8,9,8),WHITE)
	draw_rect(Rect2(5,-8,9,8),WHITE)
	draw_style_box(_box(accent,5),Rect2(-14,-23,28,17))
	draw_line(Vector2(-1,-31),Vector2(-5,-47),WHITE,2)
	draw_circle(Vector2(-5,-47),4,accent)
	draw_style_box(_box(WHITE,8),Rect2(-17,-41,35,23))
	draw_style_box(_box(DARK,5),Rect2(-9,-37,25,14))
	for eye in [0,10]:
		draw_circle(Vector2(eye,-30),2.6,Color("68f1d3"))
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	var font := ThemeDB.fallback_font
	for i in 4:
		var action: String = Helper.ACTIONS[i]
		var active: bool = action in held
		var left := 30+228*i
		draw_style_box(_box(accent if active else CARD),Rect2(left,266,216,66))
		var text_color := DARK if active else accent
		draw_string(font,Vector2(left+15,291),NAMES[i],HORIZONTAL_ALIGNMENT_LEFT,-1,15,DARK if active else SOFT)
		var caption: String = controls.label(action)
		if i < 2 and controls.device == "pad":
			caption += "  or LS " + ("<" if i == 0 else ">")
		draw_string(font,Vector2(left+15,317),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,18,text_color)
	draw_style_box(_box(CARD,15),Rect2(30,349,900,277))
	for i in 4:
		draw_circle(Vector2(53,461+44*i),4,accent if Helper.ACTIONS[i] in held else Color("475877"))
