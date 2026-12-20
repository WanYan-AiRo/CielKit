extends SceneTree
const Pilot = preload("res://scenario.gd")
const Trace = preload("res://cielkit/deferred_trace.gd")

func _initialize() -> void:
	if OS.get_environment("CIEL_TRACE") == "1":
		Trace.defer(start)
	else:
		start.call_deferred()

func start() -> void:
	var stage = preload("res://Garden.tscn").instantiate()
	stage.automatic = true
	root.add_child(stage)
	current_scene = stage
	var pilot := Pilot.new()
	var capture := OS.get_environment("CIEL_CAPTURE") == "1"
	var frames: Array = JSON.parse_string(OS.get_environment("CIEL_TICKS"))
	while not pilot.finished():
		await physics_frame
		pilot.advance(stage)
		if capture and float(stage.tick) in frames:
			await RenderingServer.frame_post_draw
			var path := OS.get_environment("CIEL_OUT").path_join("tick_%03d.png" % stage.tick)
			if root.get_texture().get_image().save_png(path) != OK:
				push_error("Cannot save " + path)
				quit(2)
				return
	print("CIEL_RESULT ",JSON.stringify(pilot.result()))
	quit(int(false in pilot.checks.values()))
