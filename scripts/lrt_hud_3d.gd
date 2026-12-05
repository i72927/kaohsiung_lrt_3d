extends Control

# PS4《電車でGO!! 奔走吧山手線》質感全觸控駕駛室介面（純寫實 3D，零鍵盤字母、無 2D 小遊戲）
signal session_started(train_type: String, weather: String)
signal context_pressed()
signal camera_toggled()
signal menu_requested()

var physics
var sound
var world_builder

var selected_train: String = "urbos"
var selected_weather: String = "dusk"

var _feedback_text: String = ""
var _feedback_color: Color = Color(0.30, 0.92, 0.52)
var _feedback_timer: float = 0.0
var _ann_text: String = ""
var _ann_timer: float = 0.0

var _lever_rect: Rect2
var _horn_btn_rect: Rect2
var _ctx_btn_rect: Rect2
var _cam_btn_rect: Rect2
var _bgm_btn_rect: Rect2
var _menu_btn_rect: Rect2
var _fs_btn_rect: Rect2
var _step_rects: Array[Rect2] = []
var _menu_rects: Dictionary = {}

var _dragging_lever: bool = false
var _horn_pressed: bool = false
var _horn_hold_time: float = 0.0
var _raindrops: Array = []
var _rain_spawn_acc: float = 0.0

const NOTCH_LABELS: Array = ["P4", "P3", "P2", "P1", "N", "B1", "B2", "B3", "B4", "EB"]
const ZH_FONT: Font = preload("res://assets/fonts/zh_font.otf")

func bind(p, s, w) -> void:
	physics = p
	sound = s
	world_builder = w
	physics.event_feedback.connect(_on_feedback)
	physics.announcement_triggered.connect(_on_announcement)

func _on_feedback(msg: String, col: Color) -> void:
	_feedback_text = msg
	_feedback_color = col
	_feedback_timer = 4.0

func _on_announcement(code: String, name_zh: String) -> void:
	_ann_text = "【車內廣播】各位旅客您好，下一站：%s %s" % [code, name_zh]
	_ann_timer = 6.5

func _process(delta: float) -> void:
	if _feedback_timer > 0.0:
		_feedback_timer = maxf(_feedback_timer - delta, 0.0)
	if _ann_timer > 0.0:
		_ann_timer = maxf(_ann_timer - delta, 0.0)
	if _horn_pressed:
		_horn_hold_time += delta
		if _horn_hold_time >= 0.28:
			sound.set_air_horn(true)
	_update_raindrops(delta)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var pos: Vector2 = event.position
		if event.pressed:
			if sound != null:
				sound.unlock_web_audio()
			if not physics.active_session:
				_handle_menu_click(pos)
				return
			if physics.route_finished or physics.game_over:
				emit_signal("menu_requested")
				return
			if _ctx_btn_rect.has_point(pos):
				emit_signal("context_pressed")
			elif _cam_btn_rect.has_point(pos):
				emit_signal("camera_toggled")
			elif _bgm_btn_rect.has_point(pos):
				sound.bgm_enabled = not sound.bgm_enabled
			elif _menu_btn_rect.has_point(pos):
				emit_signal("menu_requested")
			elif _fs_btn_rect.has_point(pos):
				_toggle_fullscreen()
				sound.play_notch_click()
			elif _lever_rect.grow(18.0).has_point(pos):
				_dragging_lever = true
				_update_lever_from_y(pos.y)
			elif _horn_btn_rect.has_point(pos):
				_horn_pressed = true
				_horn_hold_time = 0.0
				sound.play_ding_bell()
				physics.trigger_horn()
			else:
				for i in range(_step_rects.size()):
					if _step_rects[i].has_point(pos):
						if i == 0: physics.set_notch(physics.notch + 1)
						elif i == 1: physics.set_notch(0)
						elif i == 2: physics.set_notch(physics.notch - 1)
						else: physics.set_notch(-5)
						sound.play_notch_click()
						break
		else:
			_dragging_lever = false
			if _horn_pressed:
				_horn_pressed = false
				sound.set_air_horn(false)
	elif event is InputEventMouseMotion and _dragging_lever:
		_update_lever_from_y(event.position.y)



func _draw_fs_icon(cx: float, cy: float, sz: float, col: Color) -> void:
	var h: float = sz * 0.5
	var a: float = sz * 0.34
	# Top-left
	draw_line(Vector2(cx - h, cy - h), Vector2(cx - h + a, cy - h), col, 2.4)
	draw_line(Vector2(cx - h, cy - h), Vector2(cx - h, cy - h + a), col, 2.4)
	# Top-right
	draw_line(Vector2(cx + h, cy - h), Vector2(cx + h - a, cy - h), col, 2.4)
	draw_line(Vector2(cx + h, cy - h), Vector2(cx + h, cy - h + a), col, 2.4)
	# Bottom-left
	draw_line(Vector2(cx - h, cy + h), Vector2(cx - h + a, cy + h), col, 2.4)
	draw_line(Vector2(cx - h, cy + h), Vector2(cx - h, cy + h - a), col, 2.4)
	# Bottom-right
	draw_line(Vector2(cx + h, cy + h), Vector2(cx + h - a, cy + h), col, 2.4)
	draw_line(Vector2(cx + h, cy + h), Vector2(cx + h, cy + h - a), col, 2.4)

func _toggle_fullscreen() -> void:
	if OS.has_feature("web"):
		var res: Variant = JavaScriptBridge.eval("window.__klrtToggleFullscreen ? window.__klrtToggleFullscreen() : 'fallback'")
		if str(res) == "ios_hint":
			_on_feedback("iOS 請點瀏覽器「分享」→「加入主畫面」即可真全螢幕遊玩", Color(0.45, 0.88, 1.0))
	else:
		var cur_mode: int = DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _handle_menu_click(pos: Vector2) -> void:
	for k in _menu_rects.keys():
		var r: Rect2 = _menu_rects[k] as Rect2
		if r.has_point(pos):
			sound.play_notch_click()
			var key_str: String = str(k)
			if key_str.begins_with("train_"):
				selected_train = key_str.substr(6)
			elif key_str.begins_with("weather_"):
				selected_weather = key_str.substr(8)
			elif key_str == "fullscreen":
				_toggle_fullscreen()
			elif key_str == "start":
				emit_signal("session_started", selected_train, selected_weather)
			return

func _update_lever_from_y(mouse_y: float) -> void:
	var t: float = clampf((mouse_y - _lever_rect.position.y) / maxf(_lever_rect.size.y, 1.0), 0.0, 1.0)
	var new_notch: int = 4 - int(round(t * 9.0))
	if new_notch != physics.notch:
		physics.set_notch(new_notch)
		sound.play_notch_click()

func _draw() -> void:
	var vp: Vector2 = size
	var font: Font = ZH_FONT if ZH_FONT != null else get_theme_default_font()

	if not physics.active_session:
		_draw_title_menu(vp, font)
		return

	if selected_weather == "rain":
		_draw_rain_glass(vp)

	_draw_yamanote_bottom_strip(vp)
	_draw_top_bar(vp, font)
	_draw_center_left_hud(vp, font)
	_draw_left_touch_controller(vp, font)
	_draw_center_touch_console(vp, font)
	_draw_right_horn_and_speedo(vp, font)

	if _ann_timer > 0.0 and not physics.route_finished and not physics.game_over:
		var abox: Rect2 = Rect2(vp.x * 0.5 - 300, 62, 600, 34)
		draw_rect(abox, Color(0.04, 0.08, 0.07, 0.88))
		draw_rect(abox, Color(0.45, 0.92, 0.25), false, 2.0)
		draw_string(font, Vector2(abox.position.x + 14, abox.position.y + 23), _ann_text, HORIZONTAL_ALIGNMENT_LEFT, 572, 16, Color(0.98, 0.94, 0.65))

	if physics.game_over or physics.route_finished:
		_draw_end_overlay(vp, font)
	elif _feedback_timer > 0.0:
		var fy: float = 102.0 if _ann_timer > 0.0 else 68.0
		var box: Rect2 = Rect2(vp.x * 0.5 - 275, fy, 550, 36)
		draw_rect(box, Color(0.05, 0.07, 0.10, 0.86))
		draw_rect(box, _feedback_color, false, 2.0)
		draw_string(font, Vector2(box.position.x + 14, box.position.y + 24), _feedback_text, HORIZONTAL_ALIGNMENT_LEFT, 522, 15, _feedback_color)


func _update_raindrops(delta: float) -> void:
	if physics == null or not physics.active_session or selected_weather != "rain":
		_raindrops.clear()
		return
	var vp: Vector2 = size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	_rain_spawn_acc += delta * 26.0
	while _rain_spawn_acc >= 1.0 and _raindrops.size() < 60:
		_rain_spawn_acc -= 1.0
		var rad: float = randf_range(4.2, 10.5)
		_raindrops.append({
			"pos": Vector2(randf_range(16.0, vp.x - 16.0), randf_range(16.0, vp.y * 0.86)),
			"r": rad,
			"age": 0.0,
			"life": randf_range(1.6, 3.2),
			"vy": randf_range(10.0, 34.0) * (rad / 6.5),
			"vx": randf_range(-3.0, 3.0)
		})
	var wiper_on: bool = (world_builder != null and world_builder.is_wiper_active())
	var w_ang: float = world_builder.get_wiper_angle() if world_builder != null else 0.0
	var w_pivot: Vector2 = Vector2(vp.x * 0.26, vp.y * 0.92)
	var w_dir: Vector2 = Vector2(cos(-w_ang), sin(-w_ang))
	var w_len: float = vp.y * 0.92
	var kept: Array = []
	for d_var in _raindrops:
		var d: Dictionary = d_var as Dictionary
		var age: float = float(d["age"]) + delta
		var life: float = float(d["life"])
		var pos: Vector2 = (d["pos"] as Vector2) + Vector2(float(d["vx"]), float(d["vy"])) * delta
		if age >= life or pos.y > vp.y:
			continue
		if wiper_on:
			var rel: Vector2 = pos - w_pivot
			var proj: float = rel.dot(w_dir)
			if proj >= 0.0 and proj <= w_len:
				var perp: float = absf(rel.cross(w_dir))
				if perp < 34.0:
					continue
		d["age"] = age
		d["pos"] = pos
		kept.append(d)
	_raindrops = kept

func _draw_rain_glass(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.18, 0.26, 0.34, 0.07))
	for d_var in _raindrops:
		var d: Dictionary = d_var as Dictionary
		var pos: Vector2 = d["pos"] as Vector2
		var r: float = float(d["r"])
		var age: float = float(d["age"])
		var life: float = float(d["life"])
		var fade_in: float = clampf(age / 0.08, 0.0, 1.0)
		var fade_out: float = pow(clampf(1.0 - age / life, 0.0, 1.0), 1.4)
		var alpha: float = fade_in * fade_out
		if alpha <= 0.01:
			continue
		if age < 0.16:
			var sp_a: float = (1.0 - age / 0.16) * 0.42
			draw_arc(pos, r * (1.0 + age * 7.5), 0.0, TAU, 16, Color(0.86, 0.94, 1.0, sp_a), 1.5)
		draw_line(pos - Vector2(0.0, r * 2.1), pos, Color(0.75, 0.88, 0.98, alpha * 0.15), maxf(r * 0.42, 2.0))
		draw_arc(pos, r, 0.0, TAU, 16, Color(0.20, 0.32, 0.44, alpha * 0.34), 1.4)
		draw_circle(pos, r * 0.90, Color(0.76, 0.88, 0.98, alpha * 0.24))
		draw_circle(pos + Vector2(-r * 0.32, -r * 0.34), maxf(r * 0.26, 1.4), Color(1.0, 1.0, 1.0, alpha * 0.78))

func _draw_yamanote_bottom_strip(vp: Vector2) -> void:
	var cell: float = 12.0
	var cols: int = int(ceil(vp.x / cell))
	for c in range(cols):
		for r in range(2):
			if ((c + r) % 2) == 0:
				var alpha: float = 0.68 - float(r) * 0.24
				draw_rect(Rect2(float(c) * cell, vp.y - float(r + 1) * cell, cell - 1.0, cell - 1.0), Color(0.48, 0.88, 0.18, alpha))

func _draw_title_menu(vp: Vector2, font: Font) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.03, 0.05, 0.08, 0.62))
	var card: Rect2 = Rect2(vp.x * 0.5 - 380, vp.y * 0.5 - 210, 760, 420)
	draw_rect(card, Color(0.05, 0.09, 0.12, 0.94))
	draw_rect(card, Color(0.48, 0.88, 0.18), false, 3.0)
	_menu_rects.clear()

	draw_string(font, Vector2(card.position.x + 24, card.position.y + 42), "高雄輕軌 3D 電車GO｜山手線寫實 PBR 質感版", HORIZONTAL_ALIGNMENT_LEFT, 600, 26, Color(0.55, 0.95, 0.28))
	draw_string(font, Vector2(card.position.x + 24, card.position.y + 68), "C11 真愛碼頭 -> C14 哈瑪星｜寫實 PBR 街景・全景天空・全觸控駕駛室", HORIZONTAL_ALIGNMENT_LEFT, 680, 15, Color(0.76, 0.84, 0.88))
	var fs_m: Rect2 = Rect2(card.position.x + card.size.x - 208, card.position.y + 14, 188, 60)
	draw_rect(fs_m, Color(0.10, 0.22, 0.30, 0.88))
	draw_rect(fs_m, Color(0.45, 0.88, 1.0), false, 2.5)
	_draw_fs_icon(fs_m.position.x + 32, fs_m.position.y + 30, 20.0, Color.WHITE)
	draw_string(font, Vector2(fs_m.position.x + 54, fs_m.position.y + 40), "全螢幕", HORIZONTAL_ALIGNMENT_LEFT, 120, 24, Color.WHITE)
	_menu_rects["fullscreen"] = fs_m

	draw_string(font, Vector2(card.position.x + 24, card.position.y + 128), "選擇 3D 天氣與時段", HORIZONTAL_ALIGNMENT_LEFT, 240, 18, Color(1.0, 0.86, 0.30))
	var weathers: Array = [["dusk", "港灣黃昏"], ["day", "晴朗白天"], ["night", "亞灣夜景"], ["rain", "港都陣雨"]]
	for i in range(weathers.size()):
		var w_id: String = str(weathers[i][0])
		var r: Rect2 = Rect2(card.position.x + 24 + i * 180, card.position.y + 142, 166, 98)
		var sel: bool = (selected_weather == w_id)
		draw_rect(r, Color(0.16, 0.30, 0.42) if sel else Color(0.10, 0.15, 0.19))
		draw_rect(r, Color(0.45, 0.88, 1.0) if sel else Color(0.32, 0.40, 0.46), false, 2.5 if sel else 1.5)
		draw_string(font, Vector2(r.position.x + 26, r.position.y + 58), str(weathers[i][1]), HORIZONTAL_ALIGNMENT_LEFT, 130, 24, Color.WHITE)
		_menu_rects["weather_" + w_id] = r

	var sbtn: Rect2 = Rect2(card.position.x + 24, card.position.y + 286, 712, 102)
	draw_rect(sbtn, Color(0.45, 0.88, 0.18))
	draw_rect(sbtn, Color(0.85, 1.0, 0.72), false, 2.5)
	draw_string(font, Vector2(sbtn.position.x + 155, sbtn.position.y + 62), "▶ 進入 3D 駕駛室・開始出發", HORIZONTAL_ALIGNMENT_LEFT, 440, 30, Color(0.03, 0.10, 0.05))
	_menu_rects["start"] = sbtn

func _draw_top_bar(vp: Vector2, font: Font) -> void:
	var cur: Dictionary = physics.get_current_station()
	var nxt: Dictionary = physics.get_next_station()
	var pill: Rect2 = Rect2(18, 10, 268, 48)
	draw_rect(pill, Color(0.14, 0.38, 0.12, 0.50))
	draw_rect(pill, Color(0.62, 0.96, 0.30, 0.85), false, 2.5)
	draw_string(font, Vector2(pill.position.x + 14, pill.position.y + 22), "%s %s -> %s %s" % [cur.get("code", "C11"), cur.get("name", ""), nxt.get("code", "C14"), nxt.get("name", "終點")], HORIZONTAL_ALIGNMENT_LEFT, 244, 14, Color.WHITE)
	var total_s: int = int(physics.elapsed_sec)
	draw_string(font, Vector2(pill.position.x + 14, pill.position.y + 41), "時刻 17:%02d:%02d｜實車寫實駕駛" % [10 + floori(float(total_s) / 60.0), total_s % 60], HORIZONTAL_ALIGNMENT_LEFT, 240, 13, Color(0.84, 1.0, 0.70))

	var bar: Rect2 = Rect2(vp.x * 0.5 - 165, 12, 330, 38)
	draw_rect(bar, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(bar, Color(0.45, 0.54, 0.58, 0.80), false, 2.0)
	var time_ratio: float = clampf(physics.remaining_time / 180.0, 0.0, 1.0)
	var lr: Rect2 = Rect2(bar.position.x + 14, bar.position.y + 10, 180, 18)
	draw_rect(lr, Color(0.08, 0.10, 0.12, 0.65))
	draw_rect(Rect2(lr.position, Vector2(lr.size.x * time_ratio, lr.size.y)), Color(0.48, 0.90, 0.22) if physics.remaining_time >= 35.0 else Color(0.98, 0.30, 0.28))
	draw_rect(lr, Color(0.75, 0.82, 0.85), false, 1.5)
	draw_string(font, Vector2(bar.position.x + 204, bar.position.y + 26), "剩餘 %.1f 秒" % physics.remaining_time, HORIZONTAL_ALIGNMENT_LEFT, 120, 17, Color(1.0, 0.88, 0.28))

	var rbox: Rect2 = Rect2(vp.x - 210, 12, 192, 38)
	draw_rect(rbox, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(rbox, Color(0.45, 0.54, 0.58, 0.80), false, 1.5)
	draw_string(font, Vector2(rbox.position.x + 14, rbox.position.y + 25), "總里程 %d / 2050 m" % int(physics.s_meters), HORIZONTAL_ALIGNMENT_LEFT, 170, 15, Color(0.88, 0.94, 0.98))

	_fs_btn_rect = Rect2(vp.x - 394, 8, 176, 66)
	draw_rect(_fs_btn_rect, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(_fs_btn_rect, Color(0.45, 0.88, 1.0, 0.90), false, 2.5)
	_draw_fs_icon(_fs_btn_rect.position.x + 30, _fs_btn_rect.position.y + 33, 20.0, Color(0.90, 0.98, 1.0))
	draw_string(font, Vector2(_fs_btn_rect.position.x + 52, _fs_btn_rect.position.y + 43), "全螢幕", HORIZONTAL_ALIGNMENT_LEFT, 114, 24, Color(0.90, 0.98, 1.0))

func _draw_center_left_hud(vp: Vector2, font: Font) -> void:
	var up: Dictionary = physics.route.get_upcoming_speed_limit(physics.s_meters, 180.0)
	if float(up["limit"]) > 0.0:
		var sign_r: Rect2 = Rect2(32, vp.y * 0.23, 215, 38)
		draw_rect(sign_r, Color(0.06, 0.26, 0.58, 0.50))
		draw_rect(sign_r, Color(0.45, 0.78, 1.0, 0.85), false, 2.0)
		draw_string(font, Vector2(sign_r.position.x + 12, sign_r.position.y + 25), "前方 %dm 速限 %d km/h" % [int(up["dist"]), int(up["limit"])], HORIZONTAL_ALIGNMENT_LEFT, 195, 14, Color.WHITE)

	var panel: Rect2 = Rect2(32, vp.y * 0.32, 294, 114)
	draw_rect(panel, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(panel, Color(0.48, 0.88, 0.18, 0.85), false, 2.0)
	var nxt: Dictionary = physics.get_next_station()
	var dist: float = physics.get_dist_to_next_station()
	draw_string(font, Vector2(panel.position.x + 14, panel.position.y + 24), "距停靠線｜%s %s" % [nxt.get("code", ""), nxt.get("name", "終點")], HORIZONTAL_ALIGNMENT_LEFT, 185, 14, Color(0.84, 0.95, 0.72))
	if dist <= 30.0 and dist >= -10.0:
		draw_string(font, Vector2(panel.position.x + 14, panel.position.y + 60), "%+.1f m" % dist, HORIZONTAL_ALIGNMENT_LEFT, 175, 30, Color(0.45, 0.96, 0.28) if absf(dist) <= 5.0 else Color(1.0, 0.42, 0.35))
	else:
		draw_string(font, Vector2(panel.position.x + 14, panel.position.y + 60), "%d m" % int(maxf(dist, 0.0)), HORIZONTAL_ALIGNMENT_LEFT, 175, 30, Color(1.0, 0.90, 0.28))

	var fill_r: float = 1.0 - clampf(dist / 640.0, 0.0, 1.0)
	for i in range(10):
		draw_rect(Rect2(panel.position.x + 14 + i * 15, panel.position.y + 78, 11, 16), Color(0.45, 0.88, 0.20) if (float(i + 1) / 10.0) <= fill_r else Color(0.18, 0.22, 0.26, 0.65))

	var limit: int = int(physics.route.get_speed_limit_at(physics.s_meters))
	var cc: Vector2 = Vector2(panel.position.x + 240, panel.position.y + 56)
	draw_circle(cc, 38.0, Color(0.90, 0.16, 0.16))
	draw_circle(cc, 29.0, Color(1.0, 0.84, 0.84) if physics.is_overspeeding else Color.WHITE)
	draw_string(font, Vector2(cc.x - 18, cc.y + 10), "%02d" % limit, HORIZONTAL_ALIGNMENT_LEFT, 42, 28, Color(0.06, 0.06, 0.08))

	if physics.is_overspeeding:
		var wb: Rect2 = Rect2(panel.position.x, panel.position.y + 120, 294, 28)
		draw_rect(wb, Color(0.58, 0.08, 0.08, 0.78))
		draw_string(font, Vector2(wb.position.x + 12, wb.position.y + 20), "超速注意！%.1f 秒後扣 3 秒" % maxf(10.0 - physics.overspeed_timer, 0.0), HORIZONTAL_ALIGNMENT_LEFT, 272, 14, Color(1.0, 0.94, 0.70))

func _draw_left_touch_controller(vp: Vector2, font: Font) -> void:
	# 左下角：加大版單柄主控器（上推 P1~P4 加速、中段 N、下拉 B1~EB 減速）＋ 加大一倍快捷按鈕
	var box: Rect2 = Rect2(12, vp.y - 344, 376, 326)
	draw_rect(box, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(box, Color(0.35, 0.56, 0.32, 0.80), false, 2.0)

	var scale_bg: Rect2 = Rect2(box.position.x + 84, box.position.y + 14, 92, 298)
	draw_rect(scale_bg, Color(0.04, 0.04, 0.05, 0.85))
	_lever_rect = Rect2(box.position.x + 14, box.position.y + 26, 62, 274)
	draw_rect(_lever_rect, Color(0.03, 0.03, 0.04, 0.92))
	draw_rect(Rect2(_lever_rect.position.x + 22, _lever_rect.position.y + 6, 18, _lever_rect.size.y - 12), Color(0.01, 0.01, 0.02))

	var step_h: float = _lever_rect.size.y / 9.0
	var y_n: float = _lever_rect.position.y + 4.0 * step_h
	draw_rect(Rect2(scale_bg.position.x + 6, _lever_rect.position.y, 7, y_n - _lever_rect.position.y - 2), Color(0.16, 0.72, 0.96))
	draw_rect(Rect2(scale_bg.position.x + 6, y_n + 2, 7, (_lever_rect.position.y + _lever_rect.size.y) - y_n - 2), Color(0.92, 0.28, 0.26))

	var mascon_labels: Array = ["P4", "P3", "P2", "P1", "N", "B1", "B2", "B3", "B4", "EB"]
	for i in range(10):
		var y: float = _lever_rect.position.y + float(i) * step_h
		var nv: int = 4 - i
		var act: bool = (nv == physics.notch)
		var tick_col: Color = Color(0.92, 0.30, 0.28) if i == 9 else (Color(0.55, 0.92, 0.20) if i == 4 else Color.WHITE)
		var tick_w: float = 36.0 if i == 4 else 28.0
		draw_line(Vector2(scale_bg.position.x + 6, y), Vector2(scale_bg.position.x + 6 + tick_w, y), tick_col, 3.5 if i == 4 else 2.2)
		var lbl_col: Color = Color(0.96, 0.32, 0.28) if i == 9 else (Color(0.55, 0.92, 0.20) if i == 4 else (Color.WHITE if act else (Color(0.58, 0.86, 1.0) if i < 4 else Color(0.95, 0.65, 0.62))))
		draw_string(font, Vector2(scale_bg.position.x + 48, y + 6), str(mascon_labels[i]), HORIZONTAL_ALIGNMENT_LEFT, 40, 17, lbl_col)

	var ky: float = _lever_rect.position.y + float(4 - physics.notch) * step_h
	draw_rect(Rect2(_lever_rect.position.x + 21, ky - 6, 20, 20), Color(0.18, 0.20, 0.22))
	var grip: Rect2 = Rect2(_lever_rect.position.x - 10, ky - 16, 72, 30)
	draw_rect(grip, Color(0.08, 0.09, 0.11))
	draw_rect(Rect2(grip.position.x + 3, grip.position.y + 3, grip.size.x - 6, 8), Color(0.26, 0.28, 0.32))
	draw_rect(grip, Color(0.45, 0.48, 0.52), false, 1.5)
	draw_rect(Rect2(grip.position.x + grip.size.x, ky - 9, 10, 16), Color(0.84, 0.87, 0.90))

	_step_rects.clear()
	var s_labels: Array = ["▲ 加速", "● 滑行", "▼ 煞車", "■ 急煞"]
	for i in range(4):
		var sr: Rect2 = Rect2(box.position.x + 186, box.position.y + 14 + i * 76, 178, 68)
		draw_rect(sr, Color(0.45, 0.10, 0.10, 0.80) if i == 3 else Color(0.08, 0.14, 0.12, 0.78))
		draw_rect(sr, Color(0.95, 0.32, 0.32) if i == 3 else Color(0.45, 0.85, 0.32), false, 2.5)
		draw_string(font, Vector2(sr.position.x + 38, sr.position.y + 44), str(s_labels[i]), HORIZONTAL_ALIGNMENT_LEFT, 130, 24, Color.WHITE)
		_step_rects.append(sr)

func _draw_center_touch_console(vp: Vector2, font: Font) -> void:
	# 右下角：加大一倍觸控雙主按鈕（左側開燈/雨刷/開車、右側喇叭）＋ 加大一倍視角/音樂/選單按鈕
	var mid: Rect2 = Rect2(vp.x - 504, vp.y - 282, 492, 264)
	draw_rect(mid, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(mid, Color(0.35, 0.56, 0.32, 0.80), false, 2.0)

	var dtxt: String = "上下客完畢・準備發車" if physics.ready_to_depart else ("車門開啟・上下客中" if physics.doors_open else "車門已鎖定・行駛中")
	draw_string(font, Vector2(mid.position.x + 132, mid.position.y + 28), dtxt, HORIZONTAL_ALIGNMENT_LEFT, 280, 18, Color(0.48, 0.94, 0.30))

	_ctx_btn_rect = Rect2(mid.position.x + 16, mid.position.y + 44, 224, 104)
	var ctx_label: String = "▶ 可以開車" if physics.ready_to_depart else ("▶ 雨刷開關" if selected_weather == "rain" else "▶ 頭燈開關")
	draw_rect(_ctx_btn_rect, Color(0.35, 0.86, 0.22) if physics.ready_to_depart else Color(0.24, 0.56, 0.82))
	draw_rect(_ctx_btn_rect, Color(0.04, 0.06, 0.08), false, 3.0)
	draw_string(font, Vector2(_ctx_btn_rect.position.x + 32, _ctx_btn_rect.position.y + 62), ctx_label, HORIZONTAL_ALIGNMENT_LEFT, 180, 26, Color.WHITE if not physics.ready_to_depart else Color(0.04, 0.06, 0.08))

	_horn_btn_rect = Rect2(mid.position.x + 252, mid.position.y + 44, 224, 104)
	var horn_near: bool = physics.route.get_next_crossing_dist(physics.s_meters) <= 95.0
	var horn_label: String = "▶ 喇叭 (+2秒)" if horn_near else "▶ 喇叭"
	draw_rect(_horn_btn_rect, Color(1.0, 0.94, 0.38) if _horn_pressed else Color(0.98, 0.78, 0.14))
	draw_rect(_horn_btn_rect, Color(0.04, 0.06, 0.08), false, 3.0)
	draw_string(font, Vector2(_horn_btn_rect.position.x + (18 if horn_near else 62), _horn_btn_rect.position.y + 62), horn_label, HORIZONTAL_ALIGNMENT_LEFT, 196, 26, Color(0.04, 0.06, 0.08))

	_cam_btn_rect = Rect2(mid.position.x + 16, mid.position.y + 164, 146, 82)
	_bgm_btn_rect = Rect2(mid.position.x + 173, mid.position.y + 164, 146, 82)
	_menu_btn_rect = Rect2(mid.position.x + 330, mid.position.y + 164, 146, 82)
	for pair in [[_cam_btn_rect, world_builder.get_camera_label() if world_builder != null else "視角切換"], [_bgm_btn_rect, "音樂 開" if sound.bgm_enabled else "音樂 關"], [_menu_btn_rect, "路線選單"]]:
		var r: Rect2 = pair[0] as Rect2
		draw_rect(r, Color(0.08, 0.12, 0.16, 0.78))
		draw_rect(r, Color(0.42, 0.56, 0.50), false, 2.0)
		draw_string(font, Vector2(r.position.x + 20, r.position.y + 50), str(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, 120, 22, Color.WHITE)

func _draw_right_horn_and_speedo(vp: Vector2, font: Font) -> void:
	# 緊鄰左側加減速視窗：放大 1.2 倍之圓形時速錶 ＋ 數位方形時速錶 ＋ 50% 半透明背景
	var rb: Rect2 = Rect2(398, vp.y - 260, 366, 242)
	draw_rect(rb, Color(0.02, 0.03, 0.04, 0.50))
	draw_rect(rb, Color(0.35, 0.56, 0.32, 0.80), false, 2.0)

	var spd_c: Vector2 = Vector2(rb.position.x + 92, rb.position.y + 121)
	draw_circle(spd_c, 74.0, Color(0.12, 0.15, 0.18))
	draw_circle(spd_c, 68.0, Color(0.95, 0.96, 0.98))
	for k in range(7):
		var tick_ang: float = deg_to_rad(135.0 + (float(k) / 6.0) * 270.0)
		var dir: Vector2 = Vector2(cos(tick_ang), sin(tick_ang))
		draw_line(spd_c + dir * 52.0, spd_c + dir * 64.0, Color(0.12, 0.14, 0.16), 3.2)
	var kmh: float = physics.get_speed_kmh()
	var ang: float = deg_to_rad(135.0 + clampf(kmh / 60.0, 0.0, 1.0) * 270.0)
	draw_line(spd_c, spd_c + Vector2(cos(ang), sin(ang)) * 52.0, Color(0.88, 0.16, 0.14), 4.5)
	draw_circle(spd_c, 7.6, Color(0.14, 0.16, 0.18))
	draw_string(font, Vector2(spd_c.x - 19, spd_c.y + 42), "%02d" % int(round(kmh)), HORIZONTAL_ALIGNMENT_LEFT, 52, 25, Color(0.06, 0.08, 0.10))

	var sb: Rect2 = Rect2(rb.position.x + 182, rb.position.y + 84, 168, 74)
	draw_rect(sb, Color(0.02, 0.03, 0.04, 0.65))
	draw_rect(sb, Color(0.45, 0.85, 0.32), false, 2.2)
	draw_string(font, Vector2(sb.position.x + 16, sb.position.y + 50), "%02d km/h" % int(round(kmh)), HORIZONTAL_ALIGNMENT_LEFT, 144, 29, Color(0.48, 0.94, 0.30))

func _draw_end_overlay(vp: Vector2, font: Font) -> void:
	var p: Rect2 = Rect2(vp.x * 0.5 - 280, vp.y * 0.16, 560, 320)
	draw_rect(p, Color(0.05, 0.08, 0.11, 0.95))
	draw_rect(p, Color(0.98, 0.28, 0.28) if physics.game_over else Color(0.48, 0.90, 0.22), false, 3.0)
	var title: String = "時間歸零・挑戰結束" if physics.game_over else "C11-C14 高雄輕軌完走！最終時間 %.1f 秒" % physics.remaining_time
	draw_string(font, Vector2(p.position.x + 28, p.position.y + 48), title, HORIZONTAL_ALIGNMENT_LEFT, 504, 22, Color(1.0, 0.84, 0.30))
	var ry: float = p.position.y + 96.0
	for res_var in physics.station_results:
		var res: Dictionary = res_var as Dictionary
		var d_s: float = float(res["delta_s"])
		draw_string(font, Vector2(p.position.x + 28, ry), "%s｜誤差 %+.1fm｜%s%ds" % [str(res["name"]), float(res["dist_m"]), "+" if d_s >= 0.0 else "", int(d_s)], HORIZONTAL_ALIGNMENT_LEFT, 504, 16, Color.WHITE)
		ry += 38.0
	draw_string(font, Vector2(p.position.x + 140, p.position.y + 288), "點擊畫面任意處回到路線選單", HORIZONTAL_ALIGNMENT_LEFT, 320, 17, Color(0.48, 0.94, 0.30))
