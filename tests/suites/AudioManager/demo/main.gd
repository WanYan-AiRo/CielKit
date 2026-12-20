extends Control
const Mixer = preload("res://addons/ciel_audio/audio_manager.gd")
const Prefs = preload("res://addons/ciel_audio/preferences.gd")
const Sounds = preload("res://demo/sounds.gd")
const TEAL := Color("68efca")
const PEACH := Color("ffbb82")
const LIGHT := Color("eef3ff")
const MUTED := Color("acb8d1")
const DARK := Color("101725")
const PANEL := Color("192337")

var mixer = Mixer.new()
var prefs = Prefs.new("audio_lab")
var dawn = Sounds.song(false)
var orbit = Sounds.song(true)
var chime = Sounds.chime()
var bgm: HSlider
var se: HSlider
var mute: Button
var bgm_text: Label
var se_text: Label
var status: Label
var track: Label
var voices: Label
var selected := "Ready"
var accepted := 0

func _box(color: Color, radius := 10) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	return box

func _label(content: String, x: int, y: int, size_px: int, color := LIGHT) -> Label:
	var item := Label.new()
	item.text = content
	item.position = Vector2(x, y)
	item.add_theme_font_size_override("font_size", size_px)
	item.add_theme_color_override("font_color",color)
	add_child(item)
	return item

func _button(id: String, caption: String, x: int, y: int, w: int, action: Callable, tint := Color("31405b")) -> Button:
	var item := Button.new()
	item.name = id
	item.position = Vector2(x,y)
	item.size = Vector2(w,42)
	item.text = caption
	var ink := DARK if tint == TEAL or tint == PEACH else LIGHT
	for key in ["normal", "hover", "pressed"]:
		var color := tint
		if key == "hover":
			color = tint.lightened(0.14)
		if key == "pressed":
			color = tint.darkened(0.13)
		item.add_theme_stylebox_override(key,_box(color,8))
		item.add_theme_color_override("font_" + key + "_color" if key != "normal" else "font_color", ink)
	item.add_theme_color_override("font_focus_color", ink)
	item.pressed.connect(action)
	add_child(item)
	return item

func _slider(y: int, color: Color) -> HSlider:
	var item := HSlider.new()
	item.position = Vector2(122,y)
	item.size = Vector2(276,32)
	item.max_value = 100
	item.step = 1
	var base := _box(Color("35435d"),3)
	base.content_margin_top = 4
	base.content_margin_bottom = 4
	item.add_theme_stylebox_override("slider",base)
	var fill := _box(color,3)
	item.add_theme_stylebox_override("grabber_area",fill)
	item.add_theme_stylebox_override("grabber_area_highlight",fill)
	item.value_changed.connect(_levels_changed)
	add_child(item)
	return item

func _ready() -> void:
	add_child(mixer)
	_label("CielKit", 74, 24, 26)
	_label(" /   Audio Lab", 167, 29, 20, MUTED)
	_label("GODOT   4.7.2", 694, 32, 15, MUTED)
	_label("01    MUSIC", 54, 101, 15, TEAL)
	track = _label("Ready",54,132,30)
	_label("1.0 s crossfade    /    loop",54,180,15,MUTED)
	_button("Dawn","Dawn",54,231,119,func(): _song("Dawn",dawn),TEAL)
	_button("Orbit","Orbit",185,231,119,func(): _song("Orbit",orbit),TEAL)
	_button("Stop","Fade out",316,231,140,stop_music)
	_label("02    SOUND EFFECTS",539,101,15,PEACH)
	voices = _label("0 / 4 voices",539,132,30)
	_label("A fifth request is skipped",539,180,15,MUTED)
	_button("Chime","Chime",539,231,118,func(): trigger(1),PEACH)
	_button("Burst","Burst  x5",669,231,138,func(): trigger(5))
	_label("03    LEVELS",54,332,15,MUTED)
	_label("BGM",54,371,17)
	_label("SE",54,419,17)
	bgm_text = _label("",410,371,17,TEAL)
	se_text = _label("",410,419,17,PEACH)
	bgm = _slider(368, TEAL)
	se = _slider(416, PEACH)
	_label("04    SETTINGS",539,332,15,MUTED)
	mute = _button("Mute","Mute both",539,363,268,toggle_mute)
	_button("Save","Save",539,415,128,save_settings)
	_button("Load","Load",679,415,128,load_settings)
	status = _label("",34,497,16,MUTED)
	load_settings()

func _process(_delta: float) -> void:
	voices.text = "%d / 4 voices" % mixer.active_se()
	track.text = selected
	queue_redraw()

func _draw() -> void:
	for i in 5:
		var h: int = [10,22,35,19,12][i]
		draw_rect(Rect2(33+i*7,43-h/2.0,4,h),TEAL)
	draw_style_box(_box(PANEL,16),Rect2(30,80,454,214))
	draw_style_box(_box(PANEL,16),Rect2(510,80,324,214))
	draw_style_box(_box(PANEL,16),Rect2(30,312,804,164))
	draw_line(Vector2(497,337),Vector2(497,451),Color("344159"),1)
	var g: Array = mixer.gains()
	for i in 2:
		var y := 136 + 22 * i
		draw_style_box(_box(Color("334059"),3), Rect2(306,y,150,8))
		if g[i] > 0.005:
			draw_style_box(_box(TEAL if i == 0 else Color("8bafff"),3), Rect2(306,y,150*g[i],8))

func _song(title: String, stream: AudioStream) -> void:
	if mixer.play_bgm(stream,1.0):
		selected = title
		status.text = "Playing " + title + "   /   Bars show the two BGM player gains."

func stop_music() -> void:
	mixer.stop_bgm(0.45)
	selected = "Stopped"
	status.text = "Music fades out in 0.45 s. Sound effects remain available."

func trigger(count: int) -> void:
	accepted = 0
	for i in count:
		if mixer.play_se(chime):
			accepted += 1
	status.text = "Chime   /   %d played, %d skipped" % [accepted, count-accepted]

func _levels_changed(_value: float) -> void:
	mixer.set_levels(int(bgm.value), int(se.value), mixer.settings().muted)
	_sync()
	status.text = "Levels changed. Save to keep these settings."

func _sync() -> void:
	var settings: Dictionary = mixer.settings()
	bgm.set_value_no_signal(settings.bgm)
	se.set_value_no_signal(settings.se)
	bgm_text.text = str(settings.bgm) + "%"
	se_text.text = str(settings.se) + "%"
	mute.text = "Unmute both" if settings.muted else "Mute both"

func toggle_mute() -> void:
	mixer.set_levels(int(bgm.value),int(se.value),not mixer.settings().muted)
	_sync()
	status.text = "Muted" if mixer.settings().muted else "Sound enabled"

func save_settings() -> void:
	var result: Dictionary = prefs.save(mixer)
	status.text = "Saved levels and mute   /   generation %d" % result.generation if result.ok else "Save: " + result.status

func load_settings() -> void:
	var result: Dictionary = prefs.restore(mixer)
	_sync()
	status.text = "Select Dawn or Orbit to start. Audio is off until you press play." if result.status == "empty" else "Load: " + result.status

# Allow the audio thread to drain before the demo window closes during playback.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		if get_tree().auto_accept_quit:
			get_tree().auto_accept_quit = false
			mixer.stop_all()
			await get_tree().create_timer(0.18).timeout
			get_tree().quit()
