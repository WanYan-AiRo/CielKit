extends RefCounted

func update_slot(index: int) -> void:
	var slots := ["ready"]
	print("Slot ", index, " = ", slots[index])

func validate() -> void:
	push_error("Missing animation: Dash")
