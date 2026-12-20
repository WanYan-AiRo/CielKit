extends RefCounted
## Original PCM synthesized in memory. No audio file import required.
const RATE := 22050

static func _wav(bytes: PackedByteArray, looping: bool) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = bytes.size() >> 1
	return stream

static func song(night: bool) -> AudioStreamWAV:
	var steps := [64, 67, 71, 74, 72, 67, 64, 62, 60, 64, 67, 71, 69, 67, 62, 59]
	if night:
		steps = [57, 64, 69, 71, 72, 71, 64, 60, 53, 60, 65, 69, 67, 62, 59, 55]
	var notes := int(RATE * (0.25 if night else 0.35))
	var raw := PackedByteArray()
	raw.resize(notes * steps.size() * 2)
	for j in steps.size():
		var hz := 440.0 * pow(2.0, (steps[j] - 69) / 12.0)
		var bass := 440.0 * pow(2.0, (steps[j - j % 4] - 81) / 12.0)
		for k in notes:
			var t := float(k) / RATE
			var env := minf(1, k / 220.0) * minf(1, (notes - k) / 450.0)
			var phase := TAU * hz * t
			var pluck := (sin(phase) + 0.2 * sin(2 * phase)) * exp(-6 * t)
			var sample := env * (0.21 * pluck + 0.09 * sin(TAU * bass * t))
			raw.encode_s16((j * notes + k) * 2, roundi(sample * 32767))
	return _wav(raw, true)

static func chime() -> AudioStreamWAV:
	var raw := PackedByteArray()
	var frames := int(RATE * 0.36)
	raw.resize(2 * frames)
	for i in frames:
		var t := float(i) / RATE
		var env := minf(1.0, t * 300) * exp(-12 * t) * minf(1.0, (frames - i) / 200.0)
		var sample := env * (0.105 * sin(TAU * 988 * t) + 0.05 * sin(TAU * 1480 * t))
		raw.encode_s16(2 * i, roundi(sample * 32767))
	return _wav(raw, false)
