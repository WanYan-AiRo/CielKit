extends SceneTree
## A real second OS window for the optional X11 input routing test.
const S = preload("res://demo/skin.gd")
var surface := Control.new()
var counter: Label
var count := 0

func _initialize() -> void:
	setup.call_deferred()

func setup() -> void:
	if OS.get_environment("CIEL_DISPOSABLE_X11")!="YES":
		quit(2)
		return
	root.title = "X11 click receiver"
	root.transparent_bg = false
	root.transparent = false
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.unresizable = false
	root.size = Vector2i(1280,681)
	root.position = Vector2i.ZERO
	root.add_child(surface)
	surface.size = Vector2(1280,681)
	surface.draw.connect(background)
	surface.gui_input.connect(record)
	S.text(surface,"X11    /    INPUT TEST",Rect2(68,50,420,35),17,S.GREEN,true)
	counter = S.text(surface,"Background clicks   00",Rect2(66,86,700,48),32,S.TEXT,true)
	surface.queue_redraw()

func record(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		count+=1
		counter.text = "Background clicks   %02d" % count
		print("HIT ",event.position)
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		quit()

func background() -> void:
	for y in 681:
		surface.draw_rect(Rect2(0,y,1280,1),Color("1c274b").lerp(Color("7297b7"),y/681.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 342
	for i in 120:
		surface.draw_circle(Vector2(rng.randi_range(1,1280),rng.randi_range(0,460)),1,Color("9fbad9"))
	surface.draw_circle(Vector2(1033,148),52,Color("ffda97"),true,-1,true)
	for layer in 3:
		var points := PackedVector2Array([Vector2(0,681)])
		for j in 17:
			points.append(Vector2(j*80,270+layer*110+rng.randi_range(-60,84)))
		points.append(Vector2(1280,681))
		surface.draw_colored_polygon(points,Color(["405886","2c4168","1c2e50"][layer]))
