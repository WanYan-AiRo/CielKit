extends CanvasLayer
## One owner per player. Call start after add_child. Desktop is opt-in.
const Save = preload("res://addons/ciel_save/save_manager.gd")
const Audio = preload("res://addons/ciel_audio/audio_manager.gd")
const InputAdapter = preload("res://addons/ciel_input/input_helper.gd")
# Delay the scene load until fonts have been imported, even on cold Autoload scans.
const SETTINGS_PATH := "res://addons/ciel_ui/settings_panel.tscn"
const Resident = preload("res://addons/ciel_resident/desktop_resident.gd")
const PROGRESS := "progress"
var audio
var player
var panel
var desktop
var _progress

static func _result(ok: bool, status: String, data: Dictionary = {}) -> Dictionary:
	return {"ok":ok,"status":status,"data":data}

func start(game_id: String, version: int, decoder: Callable, use_desktop := false, icon: Texture2D = null) -> Dictionary:
	if not is_inside_tree() or _progress != null:
		return _result(false,"invalid_state")
	if not decoder.is_valid() or version<1 or version>2147483647:
		return _result(false,"invalid_config")
	var store = Save.new(game_id,version,decoder)
	if store.read_slot(PROGRESS).status=="invalid_config":
		return _result(false,"invalid_config")
	_progress = store
	layer = 100
	audio = Audio.new()
	player = InputAdapter.new()
	panel = load(SETTINGS_PATH).instantiate()
	add_child(audio)
	add_child(player)
	add_child(panel)
	panel.setup(audio,player,game_id)
	var settings: Dictionary = panel.restore()
	var window := _result(true,"disabled")
	if use_desktop:
		desktop = Resident.new()
		add_child(desktop)
		window = desktop.start(game_id,icon)
	# A missing or damaged domain never forces a rewrite of any other domain.
	return _result(true,"ready",{"settings":settings,"desktop":window})

func load_progress() -> Dictionary:
	if not _progress:
		return _result(false,"not_ready")
	return _progress.read_slot(PROGRESS)

func save_progress(data: Dictionary) -> Dictionary:
	if not _progress:
		return _result(false,"not_ready")
	return _progress.save_slot(PROGRESS,data)

func open_settings() -> Dictionary:
	if not panel:
		return _result(false,"not_ready")
	if panel.active:
		return _result(false,"busy")
	if desktop:
		desktop.interact("settings")
	panel.open()
	return _result(true,"opened")

func close_settings(save: bool) -> Dictionary:
	if not panel or not panel.active:
		return _result(false,"not_open")
	if not save:
		panel.cancel()
		return _result(true,"cancelled")
	if panel.grid.draft.pending_action != "":
		return _result(false,"pending")
	if not panel.save_and_close():
		return _result(false,"save_failed")
	return _result(true,"saved")

func set_desktop(data: Dictionary, persist := false) -> Dictionary:
	if desktop == null:
		return _result(false,"disabled")
	if panel.active:
		return _result(false,"busy")
	var before: Dictionary = desktop.settings()
	if not desktop.configure(data):
		return _result(false,"invalid_data")
	if persist:
		var result: Dictionary = desktop.save()
		if not result.ok:
			desktop.configure(before)
		return result
	return _result(true,"applied",desktop.settings())

func pass_for(seconds := 10.0) -> Dictionary:
	if desktop == null:
		return _result(false,"disabled")
	if panel.active:
		return _result(false,"busy")
	if not desktop.pass_for(seconds):
		return _result(false,"unavailable")
	return _result(true,"passing")

func inject(action: String, down: bool) -> bool:
	return player != null and not panel.active and player.inject(action,down)

func take_frame() -> Dictionary:
	if not player or panel.active:
		return {"down":[],"pressed":[],"released":[],"axis":0}
	return player.take_frame()
