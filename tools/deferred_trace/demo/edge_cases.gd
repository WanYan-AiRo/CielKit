extends SceneTree

const Trace = preload("res://cielkit/deferred_trace.gd")
const Worker = preload("res://demo/worker.gd")
var receiver := Worker.new()

func _init() -> void:
	Trace.defer(schedule_child)
	var temporary := Node.new()
	Trace.defer(temporary.queue_free)
	temporary.free()
	Trace.defer(warn_only)
	Trace.defer(two_errors)
	Trace.defer(receiver.update_slot, [])
	Trace.defer(worker_during_callback)
	var args := [0]
	Trace.defer(receiver.update_slot, args)
	args[0] = 99
	untracked.call_deferred()

func schedule_child() -> void:
	Trace.defer(receiver.update_slot, [7])

func warn_only() -> void:
	push_warning("Intentional warning")

func two_errors() -> void:
	push_error("First diagnostic")
	push_error("Second diagnostic")

func worker_during_callback() -> void:
	var thread := Thread.new()
	thread.start(background)
	thread.wait_to_finish()

func background() -> void:
	push_error("Background error, outside scope")

func untracked() -> void:
	push_error("Untraced error, outside scope")
	# The nested callback was already queued by schedule_child().
	quit.call_deferred(0)
