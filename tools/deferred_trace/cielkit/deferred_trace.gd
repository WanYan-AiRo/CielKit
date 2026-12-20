extends Logger
## Opt-in tracing for synchronous GDScript callbacks deferred on the main thread.
## const Trace = preload("res://cielkit/deferred_trace.gd")
## Trace.defer(receiver.method, [arg1, arg2])

static var _next_id := 0
static var _active_id := 0
var _issues: Array[Dictionary] = []

static func defer(target: Callable, args: Array = []) -> int:
	if not Thread.is_main_thread():
		# Keep the original dispatch semantics outside the supported thread.
		target.bindv(args).call_deferred()
		return 0
	_next_id += 1
	var stack := get_stack()
	var origin: Dictionary = stack[1] if stack.size() > 1 else {}
	var ticket := {
		"id": _next_id,
		"parent": _active_id,
		"origin": origin,
		"method": String(target.get_method()),
	}
	print("CIEL_QUEUE ", JSON.stringify(ticket))
	# Copy the outer argument list. Values retain normal Variant reference semantics.
	_dispatch.call_deferred(ticket, target, args.duplicate())
	return ticket.id

static func _dispatch(ticket: Dictionary, target: Callable, args: Array) -> void:
	if not target.is_valid():
		_finish(ticket, "skipped_invalid_target", [])
		return
	var collector := new()
	var previous := _active_id
	_active_id = ticket.id
	OS.add_logger(collector)
	_invoke(target, args)
	OS.remove_logger(collector)
	_active_id = previous
	var status := "returned"
	for issue in collector._issues:
		if issue.type != Logger.ERROR_TYPE_WARNING:
			status = "error_logged"
			break
		status = "warning_logged"
	_finish(ticket, status, collector._issues)

static func _invoke(target: Callable, args: Array) -> void:
	# Isolate call errors so the dispatcher can always unregister its logger.
	target.bindv(args).call()

func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	if not Thread.is_main_thread():
		return
	# Do not print or emit errors from this logger callback.
	var frames := []
	for trace in script_backtraces:
		for i in trace.get_frame_count():
			frames.append({"source": trace.get_frame_file(i), "line": trace.get_frame_line(i),
					"function": trace.get_frame_function(i)})
	_issues.append({"type": error_type, "message": code if rationale.is_empty() else rationale,
			"reported_at": {"source": file, "line": line, "function": function}, "frames": frames})

static func _finish(ticket: Dictionary, status: String, issues: Array) -> void:
	ticket["status"] = status
	ticket["issues"] = issues
	var parent := " parent=#%d" % ticket.parent if ticket.parent else ""
	print("[Ciel #%d%s] %s -> %s [%s]" % [
			ticket.id, parent, _location(ticket.origin), ticket.method, status])
	for issue in issues:
		var site: Dictionary = issue.frames[0] if not issue.frames.is_empty() else issue.reported_at
		print("  [Ciel #%d] %s | %s" % [ticket.id, _location(site), issue.message])
	print("CIEL_RESULT ", JSON.stringify(ticket))

static func _location(frame: Dictionary) -> String:
	if frame.is_empty():
		return "<origin unavailable>"
	return "%s:%d (%s)" % [frame.source, frame.line, frame.function]
