extends SceneTree

func clip(name: String) -> AnimationNodeAnimation:
	var animation := AnimationNodeAnimation.new()
	animation.animation = name
	return animation

func link(machine: AnimationNodeStateMachine, origin: String, dest: String, condition := "") -> AnimationNodeStateMachineTransition:
	var edge := AnimationNodeStateMachineTransition.new()
	edge.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	edge.advance_condition = condition
	machine.add_transition(origin, dest, edge)
	return edge

func build(changed: bool) -> AnimationNodeStateMachine:
	var machine := AnimationNodeStateMachine.new()
	machine.add_node("Idle", clip("idle"), Vector2(320, 100))
	var blend := AnimationNodeBlendSpace1D.new()
	blend.add_blend_point(clip("walk"), -1, -1, "walk")
	blend.add_blend_point(clip("run"), 1, -1, "run")
	machine.add_node("Move", blend, Vector2(500, 100))
	var air := AnimationNodeStateMachine.new()
	air.state_machine_type = AnimationNodeStateMachine.STATE_MACHINE_TYPE_NESTED
	air.add_node("Fall", clip("fall_fast" if changed else "fall"), Vector2(500, 70))
	link(air, "Start", "Fall")
	machine.add_node("Air", air, Vector2(500, 240))
	var action := "Dash" if changed else "Rest"
	machine.add_node(action, clip(action.to_lower()), Vector2(680, 100))
	link(machine, "Start", "Idle")
	var edge := link(machine, "Idle", "Move", "moving")
	edge.xfade_time = 0.25 if changed else 0.125
	edge.priority = 2 if changed else 1
	var curve := Curve.new()
	curve.add_point(Vector2.ZERO)
	curve.add_point(Vector2(0.5, 0.75 if changed else 0.5))
	curve.add_point(Vector2.ONE)
	edge.xfade_curve = curve
	link(machine, "Move", "Idle", "stop")
	link(machine, "Move", "Air", "jump" if changed else "airborne")
	link(machine, "Idle", action, "action")
	return machine

func save_scene(machine: AnimationNodeStateMachine, filename: String, changed: bool) -> void:
	var root_node := Node.new()
	root_node.name = "Hero"
	var tree := AnimationTree.new()
	tree.name = "Motion"
	tree.active = false
	tree.tree_root = machine
	root_node.add_child(tree)
	tree.owner = root_node
	tree.set("parameters/conditions/moving", changed)
	tree.set("parameters/Move/blend_position", 0.75 if changed else 0.25)
	var scene := PackedScene.new()
	assert(scene.pack(root_node) == OK)
	assert(ResourceSaver.save(scene, "res://demo/" + filename) == OK)
	root_node.free()

func _init() -> void:
	save_scene(build(false), "before.tscn", false)
	save_scene(build(true), "after.tscn", true)
	var equivalent := build(false)
	equivalent.set_graph_offset(Vector2(14, 91))
	save_scene(equivalent, "panned.tscn", false)
	var external := build(false)
	assert(ResourceSaver.save(external, "res://demo/machine.tres", ResourceSaver.FLAG_CHANGE_PATH) == OK)
	save_scene(load("res://demo/machine.tres"), "external.tscn", false)
	quit()
