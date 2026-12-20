extends SceneTree

const Mixer = preload("res://addons/ciel_audio/audio_manager.gd")
const Prefs = preload("res://addons/ciel_audio/preferences.gd")
const Sounds = preload("res://demo/sounds.gd")
var mixer = Mixer.new()
var prefs = Prefs.new("ciel_audio_test")
var capture: AudioEffectCapture
var effect_index := -1
var failures := 0
var checks := 0
var rate := 44100

func _init() -> void:
	call_deferred("run")

func check(label: String, ok: bool, values: Dictionary = {}) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("CHECK ", JSON.stringify({"test": label, "pass": ok, "values": values}))

func tone(hz: float) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(rate * 2)
	for i in rate:
		data.encode_s16(i * 2, roundi(8192 * sin(TAU * hz * i / rate)))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.data = data
	stream.mix_rate = rate
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = rate
	return stream

func sample_rms() -> float:
	# Discard mixer buffers produced before the latest parameter change.
	await create_timer(0.18).timeout
	capture.clear_buffer()
	await create_timer(0.18).timeout
	var frames := capture.get_buffer(capture.get_frames_available())
	if frames.size() < 1000:
		return -1.0
	var energy := 0.0
	for v in frames:
		energy += v.x * v.x
	return sqrt(energy / frames.size())

func write_audio(frames: PackedVector2Array) -> Error:
	var raw := PackedByteArray()
	raw.resize(4 * frames.size())
	for i in frames.size():
		raw.encode_s16(4 * i, roundi(clampf(frames[i].x, -1, 1) * 32767))
		raw.encode_s16(4 * i + 2, roundi(clampf(frames[i].y, -1, 1) * 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = rate
	wav.data = raw
	return wav.save_to_wav("res://preview.wav")

func band_level(frames: PackedVector2Array, offset: int, count: int, hz: float) -> float:
	var re := 0.0
	var im := 0.0
	for i in count:
		var phase := TAU * hz * i / rate
		re += frames[offset + i].x * cos(phase)
		im += frames[offset + i].x * sin(phase)
	return 2.0 * sqrt(re * re + im * im) / count

func test_mixer() -> void:
	var initial := AudioServer.bus_count
	var master := AudioServer.get_bus_volume_db(0)
	var master_mute := AudioServer.is_bus_mute(0)
	root.add_child(mixer)
	var a = mixer.get_node("BGM0")
	var b = mixer.get_node("BGM1")
	var se = mixer.get_node("SE0")
	check("buses", AudioServer.bus_count == initial + 2 and a.bus == b.bus and a.bus != se.bus and AudioServer.get_bus_index(a.bus) > 0 and AudioServer.get_bus_index(se.bus) > 0)
	check("defaults", mixer.settings() == {"bgm":60, "se":70, "muted":false})
	check("invalid_levels", not mixer.set_levels(-1, 80, true) and not mixer.set_levels(20, 101, false) and mixer.settings() == {"bgm":60,"se":70,"muted":false})
	check("invalid_play", not mixer.play_bgm(null) and not mixer.play_se(null) and not mixer.play_bgm(tone(440), -1) and not mixer.stop_bgm(NAN))
	var first := tone(440)
	var second := tone(880)
	var third := tone(660)
	var bell := Sounds.chime()
	rate = int(AudioServer.get_mix_rate())
	capture = AudioEffectCapture.new()
	capture.buffer_length = 7.0
	effect_index = AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, capture)
	mixer.set_levels(100, 0, false)
	mixer.play_bgm(first, 0)
	var full := await sample_rms()
	check("pcm_tone", a.playing and not b.playing and full > 0.08 and full < 0.26, {"rms": full, "hz":440})
	var pos: float = a.get_playback_position()
	mixer.play_bgm(first, 0.2)
	check("same_track", pos > 0.05 and a.get_playback_position() >= pos - 0.01 and not b.playing)
	mixer.set_levels(50, 0, false)
	var half := await sample_rms()
	check("pcm_half", full > 0 and absf(half / full - 0.5) < 0.04, {"rms":half, "ratio":half / maxf(full, 0.00001)})
	mixer.set_levels(50, 60, true)
	mixer.play_se(first)
	var quiet := await sample_rms()
	check("pcm_mute", quiet >= 0 and quiet < 0.0001 and a.playing and se.playing, {"rms":quiet})
	mixer.set_levels(0, 100, false)
	var fx := await sample_rms()
	check("pcm_se_only", full > 0 and absf(fx / full - 1.0) < 0.05, {"rms":fx})
	mixer.set_levels(0,0,false)
	var zero := await sample_rms()
	check("pcm_zero", zero >= 0 and zero < 0.0001, {"rms":zero})
	mixer.stop_all()
	mixer.set_levels(70,70,false)
	mixer.play_bgm(first, 0.32)
	await create_timer(0.12).timeout
	var part: float = mixer.gains()[0]
	await create_timer(0.3).timeout
	check("fade_in", part > 0 and part < 1 and mixer.gains() == [1.0,0.0], {"partial":part})
	capture.clear_buffer()
	mixer.play_bgm(second, 0.5)
	var observed := false
	var steady := true
	var previous := 0.0
	var samples := 0
	while mixer.is_processing() and samples < 400:
		await process_frame
		var g: Array = mixer.gains()
		steady = steady and absf(g[0]+g[1]-1.0) < 0.0001 and g[1] >= previous
		if g[1] > 0.2 and g[1] < 0.8 and a.playing and b.playing:
			observed = true
		previous = g[1]
		samples += 1
	check("crossfade", observed and steady and not a.playing and b.playing and b.stream == second and mixer.gains() == [0.0,1.0], {"frames":samples})
	await create_timer(0.14).timeout
	var mix := capture.get_buffer(capture.get_frames_available())
	var n := int(rate / 20.0)
	var overlap := 0.0
	for offset in range(0, mix.size() - n, n):
		var low := band_level(mix, offset, n, 440.0)
		var high := band_level(mix, offset, n, 880.0)
		overlap = maxf(overlap, minf(low,high))
	check("pcm_overlap", overlap > 0.045, {"max_weaker_amplitude":overlap,"window_ms":50})
	mixer.play_bgm(first, 0.45)
	await create_timer(0.14).timeout
	var mid: Array = mixer.gains()
	mixer.play_bgm(second, 0.2)
	var continuous: bool = mid == mixer.gains()
	await create_timer(0.31).timeout
	check("reverse", continuous and not a.playing and b.playing and b.stream == second and mixer.gains() == [0.0,1.0])
	mixer.play_bgm(first, 0.5)
	await create_timer(0.12).timeout
	mixer.play_bgm(third, 0.22)
	await create_timer(0.3).timeout
	check("interrupt", (a.playing != b.playing) and (a.stream == third or b.stream == third))
	mixer.stop_bgm(0.32)
	await create_timer(0.13).timeout
	var fading: float = mixer.gains()[0] + mixer.gains()[1]
	await create_timer(0.3).timeout
	check("fade_out", fading > 0 and fading < 1 and not a.playing and not b.playing and mixer.gains() == [0.0,0.0])
	var accepted := 0
	for i in 5:
		if mixer.play_se(bell):
			accepted += 1
	check("se_limit", accepted == 4 and mixer.active_se() == 4, {"accepted":accepted,"requested":5})
	await create_timer(0.75).timeout
	check("se_reuse", mixer.active_se() == 0 and mixer.play_se(bell) and mixer.active_se() == 1)
	mixer.play_bgm(first, 0.3)
	mixer.stop_all()
	check("stop_all", mixer.active_se() == 0 and not a.playing and not b.playing and not mixer.is_processing())
	var music_a = Sounds.song(false)
	var music_b = Sounds.song(true)
	var short_loop := tone(550)
	short_loop.loop_end = int(rate * 0.1)
	mixer.play_bgm(short_loop, 0)
	var loop_rms := await sample_rms()
	check("loop", a.playing and a.get_playback_position() < 0.12 and loop_rms > 0.04 and music_a.loop_end == (music_a.data.size() >> 1) and music_b.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	mixer.stop_all()
	await create_timer(0.15).timeout
	capture.clear_buffer()
	mixer.play_bgm(music_a, 0.17)
	await create_timer(1.1).timeout
	mixer.play_se(bell)
	await create_timer(0.5).timeout
	mixer.play_bgm(music_b, 1.0)
	await create_timer(1.45).timeout
	mixer.play_se(bell)
	await create_timer(0.65).timeout
	mixer.stop_bgm(0.45)
	await create_timer(0.75).timeout
	var wave := capture.get_buffer(capture.get_frames_available())
	var peak := 0.0
	for frame in wave:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	check("record", wave.size() > 3 * rate and peak > 0.01 and peak < 0.99 and write_audio(wave) == OK, {"frames":wave.size(), "rate":rate,"peak":peak})
	AudioServer.remove_bus_effect(0, effect_index)
	capture = null
	var other = Mixer.new()
	root.add_child(other)
	other.play_bgm(first, 0.0)
	mixer.free()
	check("coexist", AudioServer.bus_count == initial+2 and AudioServer.get_bus_index(other.get_node("BGM0").bus)>0 and other.get_node("BGM0").playing)
	other.free()
	check("cleanup", AudioServer.bus_count == initial and AudioServer.get_bus_volume_db(0) == master and AudioServer.is_bus_mute(0) == master_mute)

func test_save() -> void:
	root.add_child(mixer)
	check("empty", prefs.restore(mixer).status == "empty" and mixer.settings().bgm == 60)
	mixer.set_levels(24,81,true)
	var older: Dictionary = prefs.save(mixer)
	mixer.set_levels(73,36,false)
	var newer: Dictionary = prefs.save(mixer)
	check("save", older.ok and newer.ok and newer.generation == 2)
	check("schema", Prefs.decode(1, {"bgm":1.4,"se":1,"muted":false}) == null and Prefs.decode(1,{"bgm":50,"se":20,"muted":1}) == null and Prefs.decode(2,mixer.settings()) == null)
	mixer.free()

func test_load() -> void:
	root.add_child(mixer)
	var read: Dictionary = prefs.restore(mixer)
	check("restart", read.ok and read.status == "ok" and mixer.settings() == {"bgm":73,"se":36,"muted":false}, mixer.settings())
	var dir := "user://cielkit_saves/game_ciel_audio_test/"
	for side in ["b","a"]:
		var f := FileAccess.open(dir + "slot_audio." + side + ".sav", FileAccess.WRITE)
		f.store_string("truncated")
		f.close()
		read = prefs.restore(mixer)
		if side == "b":
			check("backup", read.status == "recovered" and mixer.settings() == {"bgm":24,"se":81,"muted":true} and AudioServer.is_bus_mute(AudioServer.get_bus_index(mixer.get_node("BGM0").bus)), mixer.settings())
		else:
			check("corrupt", read.status == "corrupt" and prefs.save(mixer).status == "corrupt" and mixer.settings() == {"bgm":24,"se":81,"muted":true})
	mixer.free()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not str(ProjectSettings.get_setting("application/config/name")).begins_with("audio_test_"):
		printerr("Use tests/verify.py in an isolated test copy")
		quit(2)
		return
	rate = int(AudioServer.get_mix_rate())
	print("AUDIO ",AudioServer.get_driver_name()," ",rate)
	match args[0]:
		"mix":
			await test_mixer()
		"save":
			test_save()
		"load":
			test_load()
		"demo":
			await test_demo()
		_:
			quit(2)
			return
	await create_timer(0.16).timeout
	print("DONE ",checks," failed=",failures)
	quit(0 if failures == 0 else 1)

func test_demo() -> void:
	mixer.free()
	var page = load("res://demo/main.tscn").instantiate()
	root.add_child(page)
	await process_frame
	page.get_node("Dawn").pressed.emit()
	page.get_node("Orbit").pressed.emit()
	page.get_node("Burst").pressed.emit()
	check("demo_buttons", page.selected == "Orbit" and page.accepted == 4 and page.mixer.active_se() == 4)
	page.bgm.value = 35
	page.se.value = 45
	page.get_node("Mute").pressed.emit()
	page.get_node("Save").pressed.emit()
	page.bgm.value = 12
	page.get_node("Mute").pressed.emit()
	page.get_node("Load").pressed.emit()
	check("demo_settings", page.bgm.value == 35 and page.se.value == 45 and page.mixer.settings().muted)
	page.get_node("Stop").pressed.emit()
	await create_timer(0.75).timeout
	check("demo_stop", page.mixer.gains() == [0.0,0.0] and page.mixer.active_se() == 0)
	page.free()
