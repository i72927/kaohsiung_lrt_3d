extends Node

# 純 3D 寫實鐵道模擬物理核心（無 2D 橫向卷軸小遊戲）
signal event_feedback(text: String, color: Color)
signal announcement_triggered(station_code: String, name_zh: String)
signal door_state_changed(is_open: bool)
signal depart_ready_triggered()
signal route_completed(remaining_sec: float)
signal game_over_triggered()

const NOTCH_ACCEL: Dictionary = {
	4: 1.25,
	3: 0.92,
	2: 0.64,
	1: 0.36,
	0: 0.0,
	-1: -0.45,
	-2: -0.78,
	-3: -1.12,
	-4: -1.48,
	-5: -2.85
}

const INITIAL_TIME_SEC: float = 135.0

var route
var train_type: String = "urbos"
var weather: String = "dusk"

var s_meters: float = 0.0
var speed_mps: float = 0.0
var notch: int = 0
var elapsed_sec: float = 0.0
var remaining_time: float = INITIAL_TIME_SEC
var overspeed_timer: float = 0.0
var is_overspeeding: bool = false

var doors_open: bool = false
var boarding_timer: float = 0.0
var ready_to_depart: bool = false
var route_finished: bool = false
var game_over: bool = false
var active_session: bool = false
var station_results: Array = []

var _announced_stations: Dictionary = {}
var _awarded_crossings: Dictionary = {}
var _c_idx: int = 0
var _n_idx: int = 1

func start_session(r, p_train: String, p_weather: String) -> void:
	route = r
	train_type = p_train
	weather = p_weather
	reset_run()
	active_session = true

func reset_run() -> void:
	s_meters = 0.0
	speed_mps = 0.0
	notch = 0
	elapsed_sec = 0.0
	remaining_time = INITIAL_TIME_SEC
	overspeed_timer = 0.0
	is_overspeeding = false
	doors_open = false
	boarding_timer = 0.0
	ready_to_depart = false
	route_finished = false
	game_over = false
	_c_idx = 0
	_n_idx = 1
	station_results.clear()
	_announced_stations.clear()
	_awarded_crossings.clear()
	emit_signal("event_feedback", "C11 真愛碼頭發車！剩餘時間 135 秒，滑動推桿出發", Color(0.30, 0.92, 0.52))

func get_speed_kmh() -> float:
	return speed_mps * 3.6

func get_next_station() -> Dictionary:
	if route == null or _n_idx >= route.stations.size():
		return {}
	return route.stations[_n_idx] as Dictionary

func get_current_station() -> Dictionary:
	if route == null or _c_idx >= route.stations.size():
		return {}
	return route.stations[_c_idx] as Dictionary

func get_dist_to_next_station() -> float:
	var st: Dictionary = get_next_station()
	if st.is_empty():
		return 0.0
	return float(st["stop_s"]) - s_meters

func set_notch(new_notch: int) -> void:
	if not active_session or route_finished or game_over:
		return
	var clamped: int = clampi(new_notch, -5, 4)
	if (doors_open or ready_to_depart) and clamped > 0:
		emit_signal("event_feedback", "請先點擊「可以開車」關閉車門！", Color(1.0, 0.84, 0.30))
		return
	notch = clamped

func confirm_depart() -> void:
	if not ready_to_depart or route_finished or game_over:
		return
	ready_to_depart = false
	doors_open = false
	emit_signal("door_state_changed", false)
	var st: Dictionary = get_next_station()
	if not st.is_empty():
		emit_signal("event_feedback", "車門關閉，可以開車！下一站 %s %s" % [st["code"], st["name"]], Color(0.30, 0.94, 0.52))

func trigger_horn() -> void:
	if route == null or not active_session or route_finished or game_over:
		return
	for idx in range(route.crossings.size()):
		if _awarded_crossings.has(idx):
			continue
		var cr: Dictionary = route.crossings[idx] as Dictionary
		var dist: float = float(cr["s"]) - s_meters
		if dist >= 15.0 and dist <= 95.0:
			_awarded_crossings[idx] = true
			remaining_time = minf(remaining_time + 2.0, 240.0)
			emit_signal("event_feedback", "平交道叮噹安全鳴笛！獎勵 +2 秒", Color(1.0, 0.84, 0.30))
			return

func step_physics(dt: float) -> void:
	if route == null or not active_session or route_finished or game_over:
		return

	elapsed_sec += dt

	if doors_open:
		speed_mps = 0.0
		if not ready_to_depart:
			boarding_timer -= dt
			if boarding_timer <= 0.0:
				if _n_idx >= route.stations.size():
					doors_open = false
					route_finished = true
					emit_signal("route_completed", remaining_time)
				else:
					ready_to_depart = true
					emit_signal("depart_ready_triggered")
					emit_signal("event_feedback", "乘客上下車完畢！請按「可以開車」按鈕出發", Color(0.35, 0.96, 0.56))
		return

	var accel: float = float(NOTCH_ACCEL.get(notch, 0.0))
	if train_type == "urbos" and accel > 0.0:
		accel *= 1.10
	elif train_type == "citadis" and accel < 0.0:
		accel *= 1.12
	if weather == "rain" and accel < 0.0:
		accel *= 0.86

	var grade: float = route.get_grade_at(s_meters)
	var drag: float = -0.055 * speed_mps - (0.04 if speed_mps > 0.05 else 0.0)
	speed_mps = clampf(speed_mps + (accel - 9.81 * grade + drag) * dt, 0.0, 60.0 / 3.6)
	s_meters += speed_mps * dt

	var dist_to_stop: float = get_dist_to_next_station()
	var nxt: Dictionary = get_next_station()
	if not nxt.is_empty() and dist_to_stop <= 165.0 and dist_to_stop > 30.0 and not _announced_stations.has(_n_idx):
		_announced_stations[_n_idx] = true
		emit_signal("announcement_triggered", str(nxt["code"]), str(nxt.get("name_zh", nxt["name"])))

	var limit: float = route.get_speed_limit_at(s_meters)
	if get_speed_kmh() > limit + 1.0:
		is_overspeeding = true
		overspeed_timer += dt
		if overspeed_timer >= 10.0:
			overspeed_timer = 0.0
			_add_time(-3.0)
			emit_signal("event_feedback", "超速滿 10 秒未減速！扣 3 秒", Color(1.0, 0.30, 0.30))
	else:
		is_overspeeding = false
		overspeed_timer = 0.0

	if dist_to_stop < 25.0 and dist_to_stop > -25.0 and speed_mps < 0.08 and notch <= 0:
		_evaluate_station_stop(dist_to_stop)
	elif dist_to_stop <= -25.0:
		var penalty: float = -ceilf(absf(dist_to_stop) - 5.0)
		_add_time(penalty)
		station_results.append({"name": "%s %s" % [nxt["code"], nxt["name"]], "dist_m": dist_to_stop, "late_s": 0, "delta_s": penalty})
		emit_signal("event_feedback", "過站超停！扣 %d 秒" % int(absf(penalty)), Color(1.0, 0.30, 0.30))
		_c_idx = _n_idx
		_n_idx += 1
		if _n_idx >= route.stations.size() and not game_over:
			route_finished = true
			emit_signal("route_completed", remaining_time)

func _add_time(delta_sec: float) -> void:
	remaining_time += delta_sec
	if remaining_time <= 0.0:
		remaining_time = 0.0
		game_over = true
		speed_mps = 0.0
		notch = 0
		emit_signal("game_over_triggered")

func _evaluate_station_stop(dist_m: float) -> void:
	var st: Dictionary = get_next_station()
	var abs_m: float = absf(dist_m)
	var late_sec: float = maxf(elapsed_sec - float(st["target_time_sec"]), 0.0)
	var late_pen: float = ceilf(late_sec) if late_sec > 0.5 else 0.0
	var pos_delta: float = 5.0 if abs_m <= 5.0 else -ceilf(abs_m - 5.0)
	var net_delta: float = 10.0 + pos_delta - late_pen

	_add_time(net_delta)
	station_results.append({"name": "%s %s" % [st["code"], st["name"]], "dist_m": dist_m, "late_s": late_pen, "delta_s": net_delta})
	emit_signal("event_feedback", "%s 到站 +10秒（合計 %+d秒）" % [st["name"], int(net_delta)], Color(0.32, 0.94, 0.54) if net_delta >= 0.0 else Color(1.0, 0.42, 0.35))

	if game_over:
		return
	_c_idx = _n_idx
	_n_idx += 1
	doors_open = true
	boarding_timer = 2.6
	ready_to_depart = false
	notch = 0
	emit_signal("door_state_changed", true)
