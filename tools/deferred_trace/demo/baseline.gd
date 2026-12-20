extends SceneTree

const Menu = preload("res://demo/menu.gd")
var receiver = preload("res://demo/worker.gd").new()

func _init() -> void:
	receiver.update_slot.call_deferred(0)
	Menu.submit(receiver)
	receiver.update_slot.call_deferred(3)
	receiver.validate.call_deferred()
	quit.call_deferred(0)
