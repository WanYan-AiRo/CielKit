extends RefCounted
## Two generations per slot. Synchronous, one writer at a time.
## decode(version, data) must return a current, validated Dictionary or null.
## read_slot() is read-only, including migration and recovery.

const ROOT := "user://cielkit_saves"
const MAX_BYTES := 1048576
const MAX_COUNT := 2147483647
var _game: String
var _version: int
var _decode: Callable

func _init(game: String, current_version: int, decode: Callable) -> void:
	_game = game
	_version = current_version
	_decode = decode

func _key_ok(key: String) -> bool:
	if key.is_empty() or key.length() > 40:
		return false
	for c in key:
		if not "abcdefghijklmnopqrstuvwxyz0123456789_-".contains(c):
			return false
	return true

func _natural(x: Variant) -> bool:
	return (typeof(x) == TYPE_INT or typeof(x) == TYPE_FLOAT) and is_finite(float(x)) and x >= 1 and x <= MAX_COUNT and x == int(x)

func _path(slot: String, side: String) -> String:
	return ROOT + "/game_" + _game + "/slot_" + slot + "." + side + ".sav"

func _fail(code: String) -> Dictionary:
	return {"ok": false, "status": code}

func _valid_config(slot: String) -> bool:
	return _key_ok(_game) and _key_ok(slot) and _natural(_version) and _decode.is_valid()

func _read_file(path: String, slot: String) -> Dictionary:
	if DirAccess.dir_exists_absolute(path):
		return _fail("io_error")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		if FileAccess.get_open_error() == ERR_FILE_NOT_FOUND and not FileAccess.file_exists(path):
			return _fail("empty")
		return _fail("io_error")
	var length := f.get_length()
	if length > MAX_BYTES:
		return _fail("too_large")
	if length < 67:
		return _fail("corrupt")
	var raw := f.get_buffer(length)
	f.close()
	if raw.size() != length:
		return _fail("io_error")
	var body := raw.slice(65)
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK or hash.update(body) != OK:
		return _fail("io_error")
	if raw[64] != 10 or raw.slice(0, 64) != hash.finish().hex_encode().to_ascii_buffer():
		return _fail("corrupt")
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return _fail("corrupt")
	var row: Dictionary = json.data
	if row.get("game") != _game or row.get("slot") != slot:
		return _fail("wrong_slot")
	if not _natural(row.get("version")) or not _natural(row.get("generation")):
		return _fail("corrupt")
	var version := int(row.version)
	if version > _version:
		return _fail("future_version")
	if typeof(row.get("data")) != TYPE_DICTIONARY:
		return _fail("invalid_data")
	var normalized: Variant = _decode.call(version, row.data)
	if typeof(normalized) != TYPE_DICTIONARY:
		return _fail("invalid_data")
	return {"ok": true, "status": "ok", "generation": int(row.generation),
			"source_version": version, "migrated": version < _version, "data": normalized}

func read_slot(slot: String) -> Dictionary:
	if not _valid_config(slot):
		return _fail("invalid_config")
	var newest := {}
	var damaged := false
	for side in ["a", "b"]:
		var record := _read_file(_path(slot, side), slot)
		if record.status == "empty":
			continue
		if record.status == "corrupt":
			damaged = true
			continue
		# Never silently roll back a newer format, a failed migration or an I/O error.
		if not record.ok:
			return record
		if not newest.is_empty() and record.generation == newest.generation:
			return _fail("conflict")
		if newest.is_empty() or record.generation > newest.generation:
			newest = record
			newest["side"] = side
	if newest.is_empty():
		return _fail("corrupt" if damaged else "empty")
	if damaged:
		newest.status = "recovered"
	return newest

func save_slot(slot: String, data: Dictionary) -> Dictionary:
	var previous := read_slot(slot)
	if not previous.ok and previous.status != "empty":
		return previous
	var normalized: Variant = _decode.call(_version, data.duplicate(true))
	if typeof(normalized) != TYPE_DICTIONARY:
		return _fail("invalid_data")
	var generation := int(previous.get("generation", 0)) + 1
	if generation > MAX_COUNT:
		return _fail("limit")
	var side := "b" if previous.get("side", "") == "a" else "a"
	var destination := _path(slot, side)
	var stage := destination + ".tmp"
	var row := {"game": _game, "slot": slot, "version": _version, "generation": generation, "data": normalized}
	var body := JSON.stringify(row, "", true, true)
	var raw := (body.sha256_text() + "\n" + body).to_utf8_buffer()
	if raw.size() > MAX_BYTES:
		return _fail("too_large")
	if DirAccess.make_dir_recursive_absolute(destination.get_base_dir()) != OK:
		return _fail("io_error")
	var f := FileAccess.open(stage, FileAccess.WRITE)
	if f == null:
		return _fail("io_error")
	var wrote := f.store_buffer(raw)
	f.flush()
	var error := f.get_error()
	f.close()
	if not wrote or error != OK:
		return _fail("io_error")
	var staged := _read_file(stage, slot)
	if not staged.ok or staged.generation != generation or staged.data != normalized:
		return _fail("verification_failed")
	if _commit(stage, destination) != OK:
		return _fail("commit_failed")
	var saved := _read_file(destination, slot)
	if not saved.ok or saved.generation != generation or saved.data != normalized:
		return _fail("verification_failed")
	saved["side"] = side
	return saved

# Overridden in tests only to stop the process at the commit boundary.
func _commit(stage: String, destination: String) -> Error:
	return DirAccess.rename_absolute(stage, destination)
