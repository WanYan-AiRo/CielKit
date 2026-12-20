extends Control
## Edits a separate InputHelper. The live game receives only committed bindings.
const S = preload("res://addons/ciel_ui/skin.gd")
const Helper = preload("res://addons/ciel_input/input_helper.gd")
const NAMES := ["左移動","右移動","ジャンプ","ダッシュ"]
signal feedback(message: String, warning: bool)
signal edited
var draft = Helper.new()
var buttons := {}

func _init() -> void:
	custom_minimum_size = Vector2(496,250)
	add_child(draft)
	S.text(self,"操作",Rect2(1,0,110,28),14,S.SOFT)
	S.text(self,"キーボード",Rect2(130,0,174,28),14,S.SOFT,true,HORIZONTAL_ALIGNMENT_CENTER)
	S.text(self,"ゲームパッド",Rect2(318,0,174,28),14,S.SOFT,true,HORIZONTAL_ALIGNMENT_CENTER)
	for i in 4:
		var action: String = Helper.ACTIONS[i]
		S.text(self,NAMES[i],Rect2(1,37+i*53,128,42),16,S.TEXT,true)
		for kind in ["keyboard","pad"]:
			var x := 130 if kind == "keyboard" else 318
			var id: String = kind+"_"+action
			buttons[id] = S.button(self,id,"",Rect2(x,37+i*53,174,42),_listen.bind(action,kind))
	draft.prompts_changed.connect(refresh)
	draft.binding_result.connect(_result)
	refresh()

func _ready() -> void:
	draft.set_process_input(false)

func _listen(action: String, kind: String) -> void:
	draft.begin_rebind(action,kind)
	var target := "キー" if kind == "keyboard" else "パッドのボタン"
	feedback.emit(target + "を押してください。Esc で取り消せます。",false)

func _result(_action: String, result: String) -> void:
	match result:
		"bound":
			edited.emit()
		"conflict":
			feedback.emit("使用中です。別の入力を選ぶか、Esc で取り消してください。",true)
		"unsupported":
			feedback.emit("未対応の入力です。再入力、または Esc で取り消せます。",true)
		"cancelled":
			feedback.emit("割り当て変更を取り消しました。",false)

func refresh() -> void:
	for action in Helper.ACTIONS:
		for kind in ["keyboard","pad"]:
			var button: Button = buttons[kind+"_"+action]
			var listening: bool = draft.pending_action == action and draft.pending_device == kind
			button.text = "入力待ち…" if listening else draft.label(action,kind)
			button.add_theme_stylebox_override("normal",S.box(Color("5b4432") if listening else Color("223551"),9,S.GOLD if listening else Color("3b5270")))
