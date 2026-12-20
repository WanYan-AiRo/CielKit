extends Control
const S = preload("res://demo/skin.gd")
const Resident = preload("res://addons/ciel_resident/desktop_resident.gd")
const CAT := [
	"  n         n  ",
	"  nn       nn  ",
	"  npnnnnnnnpn  ",
	"  nsssssssssn  ",
	" nsssssssssssn ",
	" nssnnsssnnssn ",
	" nssnnsssnnssn ",
	" nsppssnssppsn ",
	"  nsswwwwwssn  ",
	"   nmmmmmmmn   ",
	"   nsssgsssn   ",
	"  nsswwwwwssn  ",
	"  nsswwwwwssn  ",
	"  nsswnwnwssn  ",
	"   nnnnnnnnn   "]
const COLORS := {"n":Color("111b36"),"s":Color("c6d9ff"),"m":S.GREEN,"p":Color("fcacb5"),"w":Color("fcfaff"),"g":S.GOLD}
var resident := Resident.new()
var switches := {}
var pass_button: Button
var tray: Button
var monitor: Button
var margin_btn: Button
var info: Label
var state: Label
var position_label: Label
var step := -1

func icon() -> Texture2D:
	var img := Image.create(16,16,false,Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	for y in CAT.size():
		for x in CAT[y].length():
			if CAT[y][x] != " ":
				img.set_pixel(x,y,COLORS[CAT[y][x]])
	return ImageTexture.create_from_image(img)

func _ready() -> void:
	get_window().title = "CielKit Desktop Lab"
	add_child(resident)
	var result := resident.start("desktop_demo",icon())
	S.text(self,"CIELKIT    /    DESKTOP",Rect2(205,27,325,22),13,S.GREEN,true)
	S.text(self,"デスクトップ設定",Rect2(203,48,360,40),25,S.TEXT,true)
	state = S.text(self,"",Rect2(541,39,185,37),15,S.GREEN,true,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 3:
		var key: String = ["borderless","transparent","topmost"][i]
		switches[key] = S.button(self,key,"",Rect2(205+i*177,100,166,42),toggle.bind(key))
	monitor = S.button(self,"Monitor","",Rect2(205,154,166,42),next_screen)
	margin_btn = S.button(self,"Margin","",Rect2(382,154,166,42),next_gap)
	pass_button = S.button(self,"Pass","クリック透過",Rect2(559,154,166,42),toggle_pass)
	info = S.text(self,"",Rect2(205,204,530,37),14,S.SOFT)
	S.button(self,"Save","設定を保存",Rect2(205,249,166,44),save,true)
	tray = S.button(self,"Minimize","",Rect2(382,249,166,44),resident.minimize)
	S.button(self,"Exit","終了",Rect2(559,249,166,44),get_tree().quit)
	position_label = S.text(self,"",Rect2(20,239,171,34),15,S.TEXT,true,HORIZONTAL_ALIGNMENT_CENTER)
	S.text(self,"BOTTOM   /   CENTER",Rect2(18,267,175,21),11,S.SOFT,true,HORIZONTAL_ALIGNMENT_CENTER)
	resident.changed.connect(refresh)
	resident.recovered.connect(_recovered)
	refresh()
	match result.status:
		"ok": message("設定を読み込みました。クリック透過は解除済みです。")
		"empty": message("クリック透過は10秒で自動解除。上端に1秒置いても戻れます。")
		"recovered": message("破損を検知し、正常な世代の設定に戻しました。",true)
		_: message("設定を読み込めません。  " + result.status,true)
	if not resident.native:
		message("独立ウィンドウで実行してください。",true)
	print("START ",result.status," display=",DisplayServer.get_name()," alpha=",resident.alpha_available," indicator=",resident.has_indicator()," settings=",resident.settings())

func _draw() -> void:
	draw_style_box(S.box(Color("142238"),24,Color("45617b")),Rect2(8,10,744,306))
	draw_line(Vector2(182,36),Vector2(182,290),S.LINE,1)
	draw_circle(Vector2(101,146),71,Color("203953"),true,-1,true)
	draw_arc(Vector2(101,146),71,0.05,4.5,90,Color("426080"),1.5,true)
	for point in [Vector2(67,85),Vector2(142,71),Vector2(45,158),Vector2(146,122)]:
		var d := 4 if point.x>100 else 3
		draw_line(point-Vector2(d,0),point+Vector2(d,0),S.GOLD,2)
		draw_line(point-Vector2(0,d),point+Vector2(0,d),S.GOLD,2)
	draw_line(Vector2(39,196),Vector2(165,196),S.GREEN,3)
	var tail := [Vector2(128,185),Vector2(145,185),Vector2(145,175),Vector2(155,175),Vector2(155,159 + 4*(step%3))]
	draw_polyline(PackedVector2Array(tail),COLORS.n,14)
	draw_polyline(PackedVector2Array(tail),COLORS.s,7)
	for y in CAT.size():
		for x in CAT[y].length():
			var c: String = CAT[y][x]
			if c == " ":
				continue
			if step%24==21 and y==5 and x in [4,5,9,10]:
				c = "s"
			draw_rect(Rect2(53+6*x,105+6*y,6,6),COLORS[c])
	if resident.passing():
		draw_style_box(S.box(S.GOLD,3),Rect2(50,16,660,4))

func _process(_delta: float) -> void:
	var tick := int(Time.get_ticks_msec()/200.0)
	if tick != step:
		step = tick
		if resident.passing():
			state.text = "透過中   %.1f 秒" % resident.seconds_left()
		queue_redraw()

func message(msg: String, warn := false) -> void:
	info.text = msg
	info.add_theme_color_override("font_color",S.RED if warn else S.SOFT)

func refresh() -> void:
	var p := resident.settings()
	var labels := {"borderless":"枠なし","transparent":"背景透明","topmost":"最前面"}
	for key in switches:
		var b: Button = switches[key]
		b.text = labels[key] + ("   ON" if p[key] else "   OFF")
		b.add_theme_color_override("font_color",S.GREEN if p[key] else S.SOFT)
		b.disabled = not resident.native
	if not resident.alpha_available:
		switches.transparent.text = "透明 非対応"
		switches.transparent.disabled = true
	var count := DisplayServer.get_screen_count()
	monitor.text = "画面   %d / %d" % [resident.screen_index+1,count]
	monitor.disabled = count < 2 or not resident.native
	margin_btn.text = "下余白   %d px" % p.gap
	position_label.text = "%d × %d" % [resident.work_area.size.x,resident.work_area.size.y]
	state.text = "透過中" if resident.passing() else "操作モード"
	state.add_theme_color_override("font_color",S.GOLD if resident.passing() else S.GREEN)
	pass_button.text = "上端で復帰" if resident.passing() else "クリック透過"
	tray.text = "最小化 ＋ トレイ" if resident.has_indicator() else "最小化"
	pass_button.disabled = not resident.native or resident.passing()
	for b in [tray,margin_btn]:
		b.disabled = not resident.native
	print("WINDOW ",resident.window.position," area=",resident.work_area," flags=",resident.window.borderless,",",resident.window.transparent,",",resident.window.always_on_top,",",resident.window.mouse_passthrough," screen=",resident.screen_index," count=",count)

func toggle(key: String) -> void:
	var p := resident.settings()
	p[key] = not p[key]
	resident.configure(p)
	message("変更を反映しました。次回も使うには「設定を保存」を押します。")

func next_screen() -> void:
	var p := resident.settings()
	p.screen = (resident.screen_index+1) % maxi(1,DisplayServer.get_screen_count())
	resident.configure(p)
	message("選んだ画面の下端に移動しました。")

func next_gap() -> void:
	var p := resident.settings()
	var options := [0,12,24,48]
	p.gap = options[(options.find(p.gap)+1)%options.size()]
	resident.configure(p)
	message("下余白を変更しました。")

func toggle_pass() -> void:
	if resident.passing():
		resident.interact()
	elif resident.pass_for():
		message("上端にカーソルを1秒置くと復帰。操作中なら Esc でも戻れます。")
	else:
		message("この環境ではクリック透過を開始できません。",true)

func _recovered(reason: String) -> void:
	print("RECOVER ",reason)
	message("クリック透過を解除しました。")

func save() -> void:
	var result := resident.save()
	if result.ok:
		message("保存しました。次回も操作できる状態で起動します。")
	else:
		message("保存できませんでした。  " + result.status,true)
	print("SAVE ",result.status)
