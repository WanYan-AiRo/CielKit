extends SceneTree
## All paths and comparisons are relative to the project being checked.

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var result := {}
	for scene in request.scenes:
		var packed := ResourceLoader.load("res://" + scene, "PackedScene") as PackedScene
		if packed == null or not packed.can_instantiate():
			printerr("Cannot load ", scene)
			quit(2)
			return
		var root_node := packed.instantiate()
		if root_node == null:
			printerr("Cannot instantiate ", scene)
			quit(2)
			return
		var data := describe(packed, request.property)
		collect(root_node, root_node, request.property, data.values_by_path)
		root_node.free()
		result[scene] = data
	print("CIEL_SCAN ", JSON.stringify({"version": Engine.get_version_info().string, "scenes": result}, "", true, true))
	quit()

func describe(packed: PackedScene, key: String) -> Dictionary:
	var state := packed.get_state()
	var base := state.get_base_scene_state()
	var deps := []
	for entry in ResourceLoader.get_dependencies(packed.resource_path):
		var parts := entry.split("::")
		var path := parts[-1]
		if parts.size() == 3:
			var uid := ResourceUID.text_to_id(parts[0])
			if ResourceUID.has_id(uid):
				path = ResourceUID.get_id_path(uid)
		deps.append(path.trim_prefix("res://"))
	var rows := []
	var instances := {}
	for i in state.get_node_count():
		var path := String(state.get_node_path(i)).trim_prefix("./")
		var instance := state.get_node_instance(i)
		if i > 0 and instance != null:
			instances[path] = instance.resource_path.trim_prefix("res://")
		var saved := false
		for j in state.get_node_property_count(i):
			if state.get_node_property_name(i, j) == key:
				saved = true
		rows.append({"path": path, "saved": saved, "type": String(state.get_node_type(i))})
	deps.sort()
	return {"base": base.get_path().trim_prefix("res://") if base != null else "",
			"instances": instances, "dependencies": deps, "rows": rows, "values_by_path": {}}

func collect(root_node: Node, node: Node, key: String, output: Dictionary) -> void:
	for prop in node.get_property_list():
		if prop.name != key or (prop.usage & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var path := String(root_node.get_path_to(node))
		var value = node.get(key)
		var info := {"type": type_string(prop.type), "value": null,
				"read_only": (prop.usage & PROPERTY_USAGE_READ_ONLY) != 0}
		if value is Resource:
			info.value = value.resource_path
		elif typeof(value) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING]:
			info.value = value
		elif value is Vector2:
			info.value = [value.x, value.y]
		output[path] = info
		break
	for child in node.get_children():
		collect(root_node, child, key, output)
