extends Control
## Reusable percentage slider with a numerical value.
const S = preload("res://addons/ciel_ui/skin.gd")
signal changed(value: int)
var slider := HSlider.new()
var caption: Label
var value_label: Label

func _init() -> void:
	custom_minimum_size = Vector2(205,68)
	caption = S.text(self,"",Rect2(0,0,150,28),17,S.TEXT,true)
	value_label = S.text(self,"",Rect2(0,0,84,28),18,S.GREEN,true,HORIZONTAL_ALIGNMENT_RIGHT)
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	var track := S.box(Color("354962"),4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	slider.add_theme_stylebox_override("slider",track)
	slider.add_theme_stylebox_override("grabber_area",S.box(S.GREEN,4))
	slider.add_theme_stylebox_override("grabber_area_highlight",S.box(Color("95ffe2"),4))
	slider.add_theme_stylebox_override("focus",S.box(Color.TRANSPARENT,6,S.GOLD))
	slider.value_changed.connect(_changed)
	add_child(slider)
	resized.connect(_layout)

func setup(title: String, amount: int) -> void:
	caption.text = title
	set_value(amount)
	_layout()

func _layout() -> void:
	value_label.position.x = size.x - 84
	slider.position = Vector2(0,32)
	slider.size = Vector2(size.x,32)

func _changed(v: float) -> void:
	value_label.text = "%d %%" % int(v)
	changed.emit(int(v))

func set_value(amount: int) -> void:
	slider.set_value_no_signal(clampi(amount,0,100))
	value_label.text = "%d %%" % int(slider.value)
