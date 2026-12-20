extends SceneTree
## godot --headless --path PROJECT --script /path/export_tree.gd -- INPUT OUTPUT [TREE_PATH]

var problem := ""

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args.size() > 3:
		fail("Expected INPUT OUTPUT.json [relative AnimationTree path]")
		return
	if not args[1].ends_with(".json"):
		fail("Use a separate .json output file")
		return
	var source := ResourceLoader.load(args[0])
	var machine: AnimationNodeStateMachine
	var scene: Node
	var snapshot := {"schema": "cielkit.state-machine/1"}
	if source is PackedScene:
		scene = source.instantiate()
		if scene == null:
			fail("Scene instantiation failed")
			return
		var tree: AnimationTree
		if args.size() == 3:
			tree = scene.get_node_or_null(NodePath(args[2])) as AnimationTree
		else:
			var candidates := scene.find_children("*", "AnimationTree", true, false)
			if scene is AnimationTree:
				candidates.append(scene)
			if candidates.size() == 1:
				tree = candidates[0]
		if tree == null:
			scene.free()
			fail("Select one AnimationTree by path relative to the scene root (use . for root)")
			return
		machine = tree.tree_root as AnimationNodeStateMachine
		var parameters := {}
		for info in tree.get_property_list():
			var key := String(info.name)
			if key.begins_with("parameters/") and (info.usage & PROPERTY_USAGE_STORAGE) != 0:
				var value = tree.get(key)
				if typeof(value) not in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME]:
					problem = "Unsupported saved parameter: " + key
					break
				parameters[key] = value
		snapshot["parameters"] = parameters
	elif source is AnimationNodeStateMachine and args.size() == 2:
		machine = source
	if machine == null:
		problem = "Expected a StateMachine resource or an AnimationTree with StateMachine root"
	else:
		snapshot["machine"] = describe(machine)
	if scene != null:
		scene.free()
	if not problem.is_empty():
		fail(problem)
		return
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	if output == null:
		fail("Cannot open output: " + args[1])
		return
	var ok := output.store_string(JSON.stringify(snapshot, "  ", true, true) + "\n")
	output.flush()
	var status := output.get_error()
	output.close()
	if not ok or status != OK:
		fail("Could not write JSON")
		return
	print("Exported ", args[1])
	quit(0)

func fail(message: String) -> void:
	printerr("EXPORT ERROR: ", message)
	quit(2)

func describe(node: AnimationNode) -> Dictionary:
	if node == null or node.get_script() != null:
		problem = "Missing or scripted animation node"
		return {}
	var result := {"type": node.get_class()}
	if node is AnimationNodeStateMachine:
		result["settings"] = {
			"state_machine_type": ["Root", "Nested", "Grouped"][node.state_machine_type],
			"allow_transition_to_self": node.allow_transition_to_self,
			"reset_ends": node.reset_ends,
		}
		var nodes := {}
		for key in node.get_node_list():
			var item := {"type": String(key)} if key in [&"Start", &"End"] else describe(node.get_node(key))
			var pos: Vector2 = node.get_node_position(key)
			item["position"] = [pos.x, pos.y]
			nodes[String(key)] = item
		result["nodes"] = nodes
		var edges := {}
		var order := {}
		for index in node.get_transition_count():
			var origin := String(node.get_transition_from(index))
			var target := String(node.get_transition_to(index))
			if not edges.has(origin):
				edges[origin] = {}
				order[origin] = []
			edges[origin][target] = transition(node.get_transition(index))
			order[origin].append(target)
		result["transitions"] = edges
		result["outgoing_order"] = order
	elif node is AnimationNodeAnimation:
		result["animation"] = String(node.animation)
		result["play_mode"] = ["Forward", "Backward"][node.play_mode]
		result["advance_on_start"] = node.advance_on_start
		result["use_custom_timeline"] = node.use_custom_timeline
		if node.use_custom_timeline:
			for key in ["timeline_length", "stretch_time_scale", "start_offset", "loop_mode"]:
				result[key] = node.get(key)
	elif node is AnimationNodeBlendSpace1D:
		for key in ["min_space", "max_space", "blend_mode", "sync_mode", "cyclic_length"]:
			result[key] = node.get(key)
		var points := []
		for index in node.get_blend_point_count():
			points.append({"name": String(node.get_blend_point_name(index)),
					"at": node.get_blend_point_position(index),
					"node": describe(node.get_blend_point_node(index))})
		result["points"] = points
	else:
		problem = "Unsupported state type: " + node.get_class()
	return result

func transition(edge: AnimationNodeStateMachineTransition) -> Dictionary:
	if edge.get_script() != null:
		problem = "Scripted transition"
	return {
		"advance_mode": ["Disabled", "Enabled", "Auto"][edge.advance_mode],
		"switch_mode": ["Immediate", "Sync", "AtEnd"][edge.switch_mode],
		"advance_condition": String(edge.advance_condition),
		"advance_expression": edge.advance_expression,
		"priority": edge.priority,
		"reset": edge.reset,
		"break_loop_at_end": edge.break_loop_at_end,
		"xfade_time": edge.xfade_time,
		"xfade_curve": curve_data(edge.xfade_curve),
	}

func curve_data(curve: Curve) -> Variant:
	if curve == null:
		return null
	var points := []
	for index in curve.point_count:
		var pos := curve.get_point_position(index)
		points.append({"x": pos.x, "y": pos.y,
			"left_mode": curve.get_point_left_mode(index), "right_mode": curve.get_point_right_mode(index),
			"left_tangent": curve.get_point_left_tangent(index), "right_tangent": curve.get_point_right_tangent(index)})
	return {"points": points, "bake_resolution": curve.bake_resolution,
		"domain": [curve.min_domain, curve.max_domain], "range": [curve.min_value, curve.max_value]}
