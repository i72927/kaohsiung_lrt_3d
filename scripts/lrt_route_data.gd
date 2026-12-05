extends RefCounted

var route_name: String = ""
var total_length_m: float = 1960.0
var stations: Array = []
var speed_limits: Array = []
var curves: Array = []
var grades: Array = []
var crossings: Array = []
var landmarks: Array = []
var people: Array = []

func load_from_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_error("找不到路線資料檔: " + path)
		return false
	var raw: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("路線 JSON 解析失敗")
		return false
	var dict: Dictionary = parsed as Dictionary
	route_name = str(dict.get("route_name", "高雄輕軌"))
	total_length_m = float(dict.get("total_length_m", 1960.0))
	stations = dict.get("stations", [])
	speed_limits = dict.get("speed_limits", [])
	curves = dict.get("curves", [])
	grades = dict.get("grades", [])
	crossings = dict.get("crossings", [])
	landmarks = dict.get("landmarks", [])
	people = dict.get("people", [])
	return true

func get_speed_limit_at(s: float) -> float:
	for item in speed_limits:
		var seg: Dictionary = item as Dictionary
		if s >= float(seg["start_s"]) and s < float(seg["end_s"]):
			return float(seg["limit_kmh"])
	return 40.0

func get_upcoming_speed_limit(s: float, lookahead_m: float = 150.0) -> Dictionary:
	var current: float = get_speed_limit_at(s)
	for item in speed_limits:
		var seg: Dictionary = item as Dictionary
		var start_s: float = float(seg["start_s"])
		if start_s > s and start_s <= s + lookahead_m:
			var next_lim: float = float(seg["limit_kmh"])
			if not is_equal_approx(next_lim, current):
				return {"limit": next_lim, "dist": start_s - s}
	return {"limit": -1.0, "dist": -1.0}

func get_curvature_at(s: float) -> float:
	for item in curves:
		var seg: Dictionary = item as Dictionary
		if s >= float(seg["start_s"]) and s < float(seg["end_s"]):
			return float(seg["curvature"])
	return 0.0

func get_grade_at(s: float) -> float:
	for item in grades:
		var seg: Dictionary = item as Dictionary
		if s >= float(seg["start_s"]) and s < float(seg["end_s"]):
			return float(seg["grade"])
	return 0.0

func get_next_crossing_dist(s: float) -> float:
	for item in crossings:
		var c: Dictionary = item as Dictionary
		var cs: float = float(c["s"])
		if cs >= s - 10.0:
			return cs - s
	return 9999.0

func sample_world_transform(s: float, x_offset: float = 0.0) -> Dictionary:
	var step: float = 8.0
	var wx: float = 0.0
	var wz: float = 0.0
	var yaw: float = 0.0
	var cur_s: float = 0.0
	while cur_s < s:
		var ds: float = minf(step, s - cur_s)
		var curv: float = get_curvature_at(cur_s) * 0.0022
		yaw -= curv * ds
		wx += sin(yaw) * ds
		wz -= cos(yaw) * ds
		cur_s += ds

	var wy: float = 0.0
	if s < 60.0:
		wy = 3.2
	elif s < 250.0:
		var t: float = (s - 60.0) / 190.0
		wy = lerpf(3.2, 0.0, t * t * (3.0 - 2.0 * t))

	var right_x: float = cos(yaw)
	var right_z: float = sin(yaw)
	return {
		"pos": Vector3(wx + right_x * x_offset, wy, wz + right_z * x_offset),
		"yaw": yaw
	}
