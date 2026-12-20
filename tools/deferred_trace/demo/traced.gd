extends SceneTree

const Trace = preload("res://cielkit/deferred_trace.gd")
const Menu = preload("res://demo/menu.gd")
var receiver = preload("res://demo/worker.gd").new()

func _init() -> void:
	Trace.defer(receiver.update_slot, [0])
	Menu.submit_traced(receiver)
	Trace.defer(receiver.update_slot, [3])
	Trace.defer(receiver.validate)
	quit.call_deferred(0)
