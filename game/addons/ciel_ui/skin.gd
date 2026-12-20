extends RefCounted

const BODY = preload("res://addons/ciel_ui/fonts/Regular.otf")
const BOLD = preload("res://addons/ciel_ui/fonts/Bold.otf")
const TEXT := Color("f3f6ff")
const SOFT := Color("acc0d7")
const GREEN := Color("60efcc")
const GOLD := Color("ffca80")
const INK := Color("102339")
const CARD := Color("17253c")
const LINE := Color("30445e")
const BLUE := Color("90baff")
const RED := Color("ff9d97")

static func box(fill: Color, r := 10, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.set_corner_radius_all(r)
	if border.a > 0:
		b.set_border_width_all(1)
		b.border_color = border
	return b

static func text(parent: Control, s: String, rect: Rect2, px := 16, tint := TEXT, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var view := Label.new()
	view.position = rect.position
	view.size = rect.size
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.add_theme_font_override("font",BOLD if bold else BODY)
	view.add_theme_font_size_override("font_size",px)
	view.add_theme_color_override("font_color",tint)
	view.horizontal_alignment = align
	view.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	view.text = s
	parent.add_child(view)
	return view

static func button(parent: Control, id: String, caption: String, rect: Rect2, handler: Callable, primary:=false) -> Button:
	var b := Button.new()
	b.name = id
	b.position = rect.position
	b.size = rect.size
	b.text = caption
	b.add_theme_font_override("font",BOLD)
	b.add_theme_font_size_override("font_size",16)
	var fg := INK if primary else TEXT
	for k in ["font_color","font_hover_color","font_focus_color","font_pressed_color","font_hover_pressed_color"]:
		b.add_theme_color_override(k,fg)
	b.add_theme_color_override("font_disabled_color",Color("8295ad"))
	b.add_theme_stylebox_override("normal",box(GREEN if primary else Color("223551"),9,Color.TRANSPARENT if primary else Color("3b5270")))
	b.add_theme_stylebox_override("hover",box(Color("91ffe1") if primary else Color("314a6b"),9,GREEN))
	b.add_theme_stylebox_override("pressed",box(Color("49c9ab") if primary else Color("152239"),9,GREEN))
	b.add_theme_stylebox_override("disabled",box(Color("233045"),9))
	var focus := box(Color.TRANSPARENT,9,GOLD)
	focus.set_border_width_all(2)
	b.add_theme_stylebox_override("focus", focus)
	b.pressed.connect(handler)
	parent.add_child(b)
	return b
