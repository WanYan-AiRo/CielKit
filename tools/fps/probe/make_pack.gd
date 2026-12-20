extends SceneTree

func _initialize() -> void:
	var destination := OS.get_cmdline_user_args()[0]
	var pack := PCKPacker.new()
	var err := pack.pck_start(destination)
	for file in ["project.godot", "main.tscn", ".godot/global_script_class_cache.cfg"]:
		if err == OK:
			err = pack.add_file("res://" + file, ProjectSettings.globalize_path("res://" + file))
	if err == OK:
		err = pack.flush()
	quit(0 if err == OK else 1)
