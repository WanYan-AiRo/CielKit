extends Node
## Self-contained 2D menu/game mixer. Use on the main thread.
## Add to the tree before playback. The caller owns the streams and their loop settings.

const MAX_SE := 4
var _music: Array[AudioStreamPlayer] = []
var _effects: Array[AudioStreamPlayer] = []
var _music_bus: StringName
var _se_bus: StringName
var _bgm_level := 60
var _se_level := 70
var _muted := false
var _target := -1
var _gains := [0.0, 0.0]
var _start := [0.0, 0.0]
var _duration := 0.0
var _elapsed := 0.0

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(2 + MAX_SE):
		var p := AudioStreamPlayer.new()
		p.name = "BGM%d" % i if i < 2 else "SE%d" % (i - 2)
		add_child(p)
		if i < 2:
			_music.append(p)
		else:
			_effects.append(p)

func _enter_tree() -> void:
	_music_bus = _create_bus("BGM")
	_se_bus = _create_bus("SE")
	for p in _music:
		p.bus = _music_bus
	for p in _effects:
		p.bus = _se_bus
	_update_levels()
	set_process(false)

func _exit_tree() -> void:
	stop_all()
	for bus in [_music_bus, _se_bus]:
		var index := AudioServer.get_bus_index(bus)
		if index > 0:
			AudioServer.remove_bus(index)

func _create_bus(category: String) -> StringName:
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, "Ciel_%s_%d" % [category, get_instance_id()])
	AudioServer.set_bus_send(index, &"Master")
	return AudioServer.get_bus_name(index)

func settings() -> Dictionary:
	return {"bgm": _bgm_level, "se": _se_level, "muted": _muted}

func set_levels(bgm: int, se: int, muted: bool) -> bool:
	if bgm < 0 or bgm > 100 or se < 0 or se > 100:
		return false
	_bgm_level = bgm
	_se_level = se
	_muted = muted
	if is_inside_tree():
		_update_levels()
	return true

func _update_levels() -> void:
	_apply_bus(_music_bus, _bgm_level)
	_apply_bus(_se_bus, _se_level)

func _apply_bus(bus: StringName, level: int) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index <= 0:
		return
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, level / 100.0)))
	AudioServer.set_bus_mute(index, _muted or level == 0)

func play_bgm(stream: AudioStream, seconds: float = 0.8) -> bool:
	if not is_inside_tree() or stream == null or not is_finite(seconds) or seconds < 0:
		return false
	# Reuse the same playing track, including a reversal before a fade finishes.
	for i in 2:
		if _music[i].playing and _music[i].stream == stream:
			if i != _target:
				_transition(i, seconds)
			return true
	var slot := 0
	if _music[0].playing:
		slot = 1 if not _music[1].playing or _gains[1] <= _gains[0] else 0
	var p := _music[slot]
	p.stop()
	p.stream = stream
	_gain(slot, 0.0)
	p.play()
	_transition(slot, seconds)
	return true

func stop_bgm(seconds: float = 0.3) -> bool:
	if not is_finite(seconds) or seconds < 0:
		return false
	_transition(-1, seconds)
	return true

func _gain(index: int, amount: float) -> void:
	_gains[index] = amount
	_music[index].volume_linear = amount

func _transition(target: int, seconds: float) -> void:
	_target = target
	_start = _gains.duplicate()
	_duration = seconds
	_elapsed = 0.0
	if seconds == 0.0:
		_mix(1.0)
	else:
		set_process(true)

func _process(delta: float) -> void:
	if _duration > 0.0:
		_elapsed += delta
		_mix(minf(1.0, _elapsed / _duration))

func _mix(progress: float) -> void:
	for i in 2:
		var goal := 1.0 if i == _target else 0.0
		_gain(i, lerpf(_start[i], goal, progress))
		if progress >= 1.0 and i != _target:
			_music[i].stop()
			_music[i].stream = null
	if progress >= 1.0:
		_duration = 0.0
		set_process(false)

func play_se(stream: AudioStream) -> bool:
	if stream == null or not is_inside_tree():
		return false
	for p in _effects:
		if not p.playing:
			p.stream = stream
			p.play()
			return true
	return false

func active_se() -> int:
	var count := 0
	for p in _effects:
		if p.playing:
			count += 1
	return count

func stop_all() -> void:
	stop_bgm(0.0)
	for p in _effects:
		p.stop()
		p.stream = null

func gains() -> Array:
	return _gains.duplicate()
