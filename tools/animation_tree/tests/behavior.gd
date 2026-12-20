extends SceneTree
## Exercise Godot playback on the exact resources later fed to the diff.
func _init() -> void:
	call_deferred("run")

func run() -> void:
	var actual := {}
	for case_name in ["route_a", "route_b", "tie_ab", "tie_ba"]:
		var automatic: bool = case_name.begins_with("tie")
		var machine := AnimationNodeStateMachine.new()
		for name in ["Origin", "A", "B", "Goal"]:
			var clip := AnimationNodeAnimation.new()
			clip.animation = name
			var positions := {"Origin": Vector2.ZERO, "A": Vector2(50, 0),
					"B": Vector2(50, 80), "Goal": Vector2(100, 0)}
			if case_name == "route_b":
				positions.A = Vector2(50, 300)
			machine.add_node(name, clip, positions[name])
		var targets := ["B", "A"] if case_name == "tie_ba" else ["A", "B"]
		for target in targets:
			var edge := AnimationNodeStateMachineTransition.new()
			edge.xfade_time = 0.25
			if automatic:
				edge.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
			machine.add_transition("Origin", target, edge)
			if not automatic:
				machine.add_transition(target, "Goal", AnimationNodeStateMachineTransition.new())
		var filename: String = "res://demo/" + case_name + ".tres"
		assert(ResourceSaver.save(machine, filename) == OK)
		var saved := ResourceLoader.load(filename, "", ResourceLoader.CACHE_MODE_IGNORE)
		actual[case_name] = first_step(saved, automatic)
		print(case_name, " first_step=", actual[case_name])
	var expected := {"route_a": "A", "route_b": "B", "tie_ab": "B", "tie_ba": "A"}
	quit(0 if actual == expected else 1)

func first_step(machine: AnimationNodeStateMachine, automatic: bool) -> String:
	var host := Node.new()
	root.add_child(host)
	var player := AnimationPlayer.new()
	player.name = "Player"
	host.add_child(player)
	var library := AnimationLibrary.new()
	for key in ["Origin", "A", "B", "Goal"]:
		library.add_animation(key, Animation.new())
	player.add_animation_library("", library)
	var tree := AnimationTree.new()
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.tree_root = machine
	tree.anim_player = NodePath("../Player")
	host.add_child(tree)
	tree.active = true
	var playback: AnimationNodeStateMachinePlayback = tree.get("parameters/playback")
	playback.start("Origin")
	tree.advance(0.016)
	if not automatic:
		playback.travel("Goal")
		tree.advance(0.016)
	var result := String(playback.get_current_node())
	host.free()
	return result
