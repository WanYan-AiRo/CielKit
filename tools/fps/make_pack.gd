extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var pack := PCKPacker.new()
	var err := pack.pck_start(args[0])
	for path in args.slice(1):
		if err == OK:
			err = pack.add_file("res://" + path, ProjectSettings.globalize_path("res://" + path))
	if err == OK:
		err = pack.flush()
	if err != OK:
		push_error(error_string(err))
	quit(int(err != OK))
