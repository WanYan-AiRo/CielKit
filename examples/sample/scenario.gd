extends RefCounted
## One input tick per physics frame. This is also the replay inside the optional PCK.
const END := 160
const KEYS := ["ui_left","ui_right","ui_up","ui_down"]
var checks := {}
var trace := []

func advance(stage) -> void:
	var n := trace.size() + 1
	if n == 1:
		checks.spawn = stage.bot == Vector2i(160,200) and stage.mask == 0
	var action := ""
	if n <= 40 or (n > 70 and n <= 110):
		action = "ui_right"
	elif n <= 70:
		action = "ui_down"
	elif n <= 140:
		action = "ui_up"
	for key in KEYS:
		if key == action:
			Input.action_press(key)
		else:
			Input.action_release(key)
	stage.step()
	trace.append([stage.tick,stage.bot.x,stage.bot.y,stage.mask])
	match n:
		40: checks.first = stage.bot == Vector2i(400,200) and stage.mask == 1
		70: checks.second = stage.bot == Vector2i(400,380) and stage.mask == 3
		110: checks.third = stage.bot == Vector2i(640,380) and stage.mask == 7
		140: checks.fourth = stage.bot == Vector2i(640,200) and stage.mask == 15
		END:
			checks.stopped = stage.bot == Vector2i(640,200) and stage.mask == 15
			checks.released = not KEYS.any(func(key): return Input.is_action_pressed(key))

func finished() -> bool:
	return trace.size() == END

func result() -> Dictionary:
	return {"checks": checks, "trace": trace}
