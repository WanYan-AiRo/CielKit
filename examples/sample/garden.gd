extends Node2D
## Move over four relays. The same step is used by the keyboard and the input pilot.
const PORTS := [Vector2i(400,200), Vector2i(400,380), Vector2i(640,380), Vector2i(640,200)]
const MINT := Color("6bf1c5")
const CREAM := Color("fff3cd")
const GOLD := Color("ffbb58")
var bot := Vector2i(160,200)
var mask := 0
var automatic := false
var pilot
var tick := 0

func _ready() -> void:
	if OS.get_environment("CIEL_REPLAY") == "1":
		pilot = preload("res://scenario.gd").new()
	print("SIGNAL_GARDEN_READY")

func _physics_process(_delta: float) -> void:
	if automatic:
		return
	if pilot == null:
		step()
	else:
		pilot.advance(self)
		if pilot.finished():
			print("CIEL_RESULT ", JSON.stringify(pilot.result()))
			get_tree().quit(int(false in pilot.checks.values()))

func step() -> void:
	tick += 1
	var delta := Vector2i(int(Input.get_axis("ui_left","ui_right")), int(Input.get_axis("ui_up","ui_down")))
	bot = (bot + 6 * delta).clamp(Vector2i(68,146),Vector2i(732,406))
	for i in PORTS.size():
		if bot.distance_squared_to(PORTS[i]) <= 36:
			mask |= 1 << i
	queue_redraw()

func label(pos: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(ThemeDB.fallback_font,pos,text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _draw() -> void:
	draw_rect(Rect2(0,0,800,480),Color("10172f"))
	draw_rect(Rect2(24,100,752,326),Color("192947"))
	for i in 84:
		var pt := Vector2(43+(i*179)%711,116+(i*i*89)%295)
		draw_circle(pt, 1+i%2, Color("345172"))
	draw_circle(Vector2(106,335),42,Color("283c64"))
	draw_arc(Vector2(106,335),36,3.6,5.2,28,Color("405687"),4,true)
	draw_line(Vector2(45,350),Vector2(167,318),Color("516997"),4,true)
	label(Vector2(36,51),"SIGNAL GARDEN",30,CREAM)
	label(Vector2(37,79),"ORBITAL RELAY    /    01",15,MINT)
	label(Vector2(560,48),"LINKS",15,CREAM)
	var prev := Vector2(160,200)
	for i in PORTS.size():
		var p := Vector2(PORTS[i])
		var color := MINT if (mask & (1 << i)) else GOLD
		draw_dashed_line(prev,p,Color("54779a"),3,8)
		draw_rect(Rect2(625+i*35,35,26,14),color)
		draw_circle(p,22,Color("0c1f38"))
		draw_arc(p,19,0,TAU,40,color,3,true)
		draw_circle(p,8,color)
		label(p+Vector2(-10,-32),"0"+str(i+1),14,color)
		prev=p
	var b := Vector2(bot)
	draw_circle(b,18,CREAM)
	draw_line(b+Vector2(0,-12),b+Vector2(0,-26),CREAM,3)
	draw_circle(b+Vector2(0,-27),4,GOLD)
	draw_rect(Rect2(b-Vector2(14,7),Vector2(28,14)),Color("12243b"))
	for k in [-6,6]:
		draw_circle(b+Vector2(k,0),3,MINT)
	label(Vector2(35,459),"ARROW KEYS    /    Touch all four lights",16,CREAM)
	if mask == 15:
		label(Vector2(587,457),"ALL LINKED",20,MINT)
