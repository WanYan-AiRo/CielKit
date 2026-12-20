extends RefCounted

const Trace = preload("res://cielkit/deferred_trace.gd")

static func submit(receiver) -> void:
	receiver.call_deferred("update_slot", 3)

static func submit_traced(receiver) -> void:
	Trace.defer(receiver.update_slot, [3])
