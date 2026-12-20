extends SceneTree

const Trace = preload("res://cielkit/deferred_trace.gd")
var receiver := preload("res://demo/worker.gd").new()

func _init() -> void:
	for index in [0, 3]:
		Trace.defer(receiver.update_slot.bind(index))
	Trace.defer(resume_later)

func resume_later() -> void:
	await process_frame
	push_error("After await, outside scope")
	Trace.defer(receiver.update_slot, [8])
	quit.call_deferred(0)
