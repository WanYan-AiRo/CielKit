extends SceneTree
## Same timeline through synthetic key events, pad events, then Godot Input actions.
const Helper = preload("res://addons/ciel_input/input_helper.gd")
const LENGTH := 96
const SCRIPT := {
	2:["move_right",true], 19:["jump",true], 20:["jump",false],
	26:["dash",true], 30:["dash",false], 43:["move_right",false],
	51:["move_left",true], 62:["dash",true], 63:["dash",false],
	74:["move_left",false]
}
var page
var ticks: Array
var traces := [[],[],[]]
var prompts := []
var tick := 0
var created := []
var capture_count := 0

func _initialize() -> void:
	call_deferred("start")

func start() -> void:
	for n in JSON.parse_string(OS.get_environment("CIEL_TICKS")):
		ticks.append(int(n))
	for action in Helper.ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			created.append(action)
	if change_scene_to_file("res://demo/main.tscn") != OK:
		quit(2)
		return
	await scene_changed
	page = current_scene
	page.frozen = true
	page.controls.reset_defaults()
	page.status.text = "Replay   /   Keyboard, gamepad and scripted actions follow the same route."
	physics_frame.connect(step)

func emit_input(mode: int, action: String, down: bool) -> void:
	if mode == 0:
		var key := InputEventKey.new()
		key.keycode = Helper.DEFAULTS.keyboard[action]
		key.pressed = down
		Input.parse_input_event(key)
	elif mode == 1:
		var pad := InputEventJoypadButton.new()
		pad.device = 2
		pad.button_index = Helper.DEFAULTS.pad[action]
		pad.pressed = down
		Input.parse_input_event(pad)
	else:
		if down:
			Input.action_press(action)
		else:
			Input.action_release(action)
		page.controls.inject(action,Input.is_action_pressed(action))
	Input.flush_buffered_events()

func step() -> void:
	var mode := int(tick / float(LENGTH))
	var t := tick % LENGTH + 1
	tick += 1
	if t == 1:
		page.reset_actor()
	if SCRIPT.has(t):
		emit_input(mode,SCRIPT[t][0],SCRIPT[t][1])
	page.advance(page.controls.take_frame())
	traces[mode].append(page.snapshot())
	if t == 29:
		prompts.append([page.controls.device,page.controls.label("jump"),page.controls.label("dash")])
	if tick in ticks and OS.get_environment("CIEL_CAPTURE") == "1":
		snapshot(tick)
	if tick == LENGTH * 3:
		physics_frame.disconnect(step)
		for action in created:
			InputMap.erase_action(action)
		var base: Array = traces[0]
		var checks := {
			"keyboard_pad_match":base == traces[1],
			"keyboard_script_match":base == traces[2],
			"move_right":base[15][0] > base[0][0],
			"left_return":base[-1][0] < base[45][0],
			"jump_land":base[28][1] > 50 and base[-1][1] == 0 and base[-1][5] == 1,
			"two_dashes":base[-1][6] == 2 and base[28][4] > 0,
			"keyboard_prompt":prompts[0] == ["keyboard","Space","K"],
			"pad_prompt":prompts[1] == ["pad","A / South","B / East"],
			"replay_prompt_stable":prompts[1] == prompts[2]
		}
		if OS.get_environment("CIEL_CAPTURE") == "1":
			checks["screenshots"] = capture_count == ticks.size()
		print("CIEL_RESULT ",JSON.stringify({"checks":checks,"prompts":prompts,
			"columns":["x","height","vy","face","dash_timer","jumps","dashes"],
			"keyboard":traces[0],"gamepad":traces[1],"script":traces[2]}))
		quit(1 if false in checks.values() else 0)

func snapshot(frame: int) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dest := OS.get_environment("CIEL_OUT").path_join("tick_%03d.png" % frame)
	if image != null and image.save_png(dest) == OK:
		capture_count += 1
