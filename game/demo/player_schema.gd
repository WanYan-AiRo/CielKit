extends RefCounted

const VERSION := 2

static func _number(n: Variant, maximum: int) -> bool:
	return (typeof(n) == TYPE_FLOAT or typeof(n) == TYPE_INT) and is_finite(float(n)) and n >= 0 and n <= maximum and n == int(n)

# v1 {name, hp, coins} -> v2 {name, hp, gold, stage}
static func decode(version: int, data: Dictionary) -> Variant:
	if typeof(data.get("name")) != TYPE_STRING or data.name.is_empty() or data.name.length() > 64:
		return null
	if not _number(data.get("hp"), 100):
		return null
	var currency: Variant
	var level: Variant
	if version == 1 and data.size() == 3:
		currency = data.get("coins")
		level = 1
	elif version == 2 and data.size() == 4:
		currency = data.get("gold")
		level = data.get("stage")
	else:
		return null
	if not _number(currency, 999999) or not _number(level, 999) or level == 0:
		return null
	return {"name": data.name, "hp": int(data.hp), "gold": int(currency), "stage": int(level)}
