extends Node3D

# 專業 AI 級寫實 PBR 3D 高雄輕軌世界（零割裂感連續曲帶網格 + 統一 ACES Filmic 色調 + 6 張 AI 級 PBR 法線貼圖 + 6 座 .glb 模型）

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SunLight
@onready var tram_node: Node3D = $Tram3D
@onready var cab_cam: Camera3D = $Tram3D/CabCamera
@onready var chase_cam: Camera3D = $Tram3D/ChaseCamera
@onready var side_cam: Camera3D = $Tram3D/SideCamera
@onready var headlight_l: SpotLight3D = $Tram3D/HeadlightL
@onready var headlight_r: SpotLight3D = $Tram3D/HeadlightR
@onready var tram_body_mat_holder: Node3D = $Tram3D/BodyVisual
@onready var cab_interior: Node3D = $Tram3D/CabInterior
@onready var wiper_pivot: Node3D = $Tram3D/CabInterior/WiperPivot
@onready var rain_particles: GPUParticles3D = $Tram3D/RainParticles

var _built: bool = false
var _emissive_mats: Array[StandardMaterial3D] = []
var _water_mat: ShaderMaterial
var _wiper_active: bool = false
var _wiper_t: float = 0.0
var _sway_t: float = 0.0
var _last_s: float = 0.0
var _cam_mode: int = 0
var _oncoming_trams: Array = []
var _moving_vehicles: Array = []
var _route_ref

var _tex_track_al: Texture2D
var _tex_track_nm: Texture2D
var _tex_asphalt_al: Texture2D
var _tex_asphalt_nm: Texture2D
var _tex_paving_al: Texture2D
var _tex_paving_nm: Texture2D
var _tex_brick_al: Texture2D
var _tex_brick_nm: Texture2D
var _tex_roof_al: Texture2D
var _tex_roof_nm: Texture2D
var _tex_sky_al: Texture2D
var _tex_sky_em: Texture2D
var _tex_kmu_al: Texture2D
var _tex_palm: Texture2D
var _tex_foliage: Texture2D
var _sky_dusk: Texture2D
var _sky_day: Texture2D
var _sky_night: Texture2D

func _ready() -> void:
	_tex_track_al = load("res://textures/rail_trackbed_albedo.jpg") as Texture2D
	_tex_track_nm = load("res://textures/rail_trackbed_normal.png") as Texture2D
	_tex_asphalt_al = load("res://textures/asphalt_albedo.jpg") as Texture2D
	_tex_asphalt_nm = load("res://textures/asphalt_normal.png") as Texture2D
	_tex_paving_al = load("res://textures/paving_albedo.jpg") as Texture2D
	_tex_paving_nm = load("res://textures/paving_normal.png") as Texture2D
	_tex_brick_al = load("res://textures/brick_warehouse_albedo.jpg") as Texture2D
	_tex_brick_nm = load("res://textures/brick_warehouse_normal.png") as Texture2D
	_tex_roof_al = load("res://textures/roof_tile_albedo.jpg") as Texture2D
	_tex_roof_nm = load("res://textures/roof_tile_normal.png") as Texture2D
	_tex_sky_al = load("res://textures/skyscraper_albedo.png") as Texture2D
	_tex_sky_em = load("res://textures/skyscraper_emission.png") as Texture2D
	_tex_kmu_al = load("res://textures/kmu_honeycomb_albedo.png") as Texture2D
	_tex_palm = load("res://textures/palm_frond_albedo.png") as Texture2D
	_tex_foliage = load("res://textures/tree_foliage_albedo.png") as Texture2D
	_sky_dusk = load("res://textures/sky_dusk_pano.jpg") as Texture2D
	_sky_day = load("res://textures/sky_day_pano.jpg") as Texture2D
	_sky_night = load("res://textures/sky_night_pano.jpg") as Texture2D
	_build_detailed_wiper()
	_enhance_rain_particles()
	_configure_web_renderer()

func _process(delta: float) -> void:
	if _route_ref != null and _oncoming_trams.size() > 0:
		for ot_var in _oncoming_trams:
			var ot: Dictionary = ot_var as Dictionary
			var os: float = float(ot["s"]) - float(ot["speed"]) * delta
			if os < 0.0:
				os = _route_ref.total_length_m - 20.0
			ot["s"] = os
			var op: Dictionary = _route_ref.sample_world_transform(os, 0.0)
			var opos: Vector3 = op["pos"] as Vector3
			var oyaw: float = float(op["yaw"])
			var orv: Vector3 = Vector3(cos(oyaw), 0.0, sin(oyaw))
			var onode: Node3D = ot["node"] as Node3D
			onode.position = opos - orv * 1.85
			onode.rotation.y = -oyaw + PI
	if _route_ref != null and _moving_vehicles.size() > 0:
		for mv_var in _moving_vehicles:
			var mv: Dictionary = mv_var as Dictionary
			var ms: float = float(mv["s"]) + float(mv["speed"]) * delta
			if ms > _route_ref.total_length_m:
				ms = 20.0
			elif ms < 0.0:
				ms = _route_ref.total_length_m - 20.0
			mv["s"] = ms
			var mp: Dictionary = _route_ref.sample_world_transform(ms, 0.0)
			var mpos: Vector3 = mp["pos"] as Vector3
			var myaw: float = float(mp["yaw"])
			var mrv: Vector3 = Vector3(cos(myaw), 0.0, sin(myaw))
			var mnode: Node3D = mv["node"] as Node3D
			var rshift: float = _station_road_shift(_route_ref, ms)
			mnode.position = mpos + mrv * (float(mv["x_off"]) + rshift)
			mnode.rotation.y = -myaw + (PI if float(mv["speed"]) >= 0.0 else 0.0)
	if wiper_pivot != null:
		if _wiper_active:
			_wiper_t += delta * 4.0
			wiper_pivot.rotation.z = 0.12 + (0.5 - 0.5 * cos(_wiper_t)) * 1.72
		else:
			wiper_pivot.rotation.z = lerpf(wiper_pivot.rotation.z, 0.08, clampf(delta * 8.0, 0.0, 1.0))



func _configure_web_renderer() -> void:
	if not OS.has_feature("web"):
		return
	if get_viewport() != null:
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	if rain_particles != null:
		if rain_particles != null: rain_particles.emitting = false
		rain_particles.visible = false
		rain_particles.queue_free()
		rain_particles = null
	if cab_cam != null:
		cab_cam.near = 0.25
		cab_cam.far = 900.0
	if chase_cam != null:
		chase_cam.near = 0.25
		chase_cam.far = 900.0
	if sun_light != null:
		sun_light.shadow_enabled = false
		sun_light.light_energy = 1.35
	if world_env != null and world_env.environment != null:
		var env: Environment = world_env.environment
		var psky: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
		psky.sky_top_color = Color(0.24, 0.42, 0.68)
		psky.sky_horizon_color = Color(0.86, 0.64, 0.46)
		psky.ground_bottom_color = Color(0.18, 0.22, 0.26)
		psky.ground_horizon_color = Color(0.62, 0.56, 0.50)
		var sky_res: Sky = Sky.new()
		sky_res.sky_material = psky
		env.background_mode = Environment.BG_SKY
		env.sky = sky_res
		env.ssao_enabled = false
		env.glow_enabled = false
		env.fog_enabled = false
		env.adjustment_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.76, 0.78, 0.82)
		env.ambient_light_energy = 0.85

func toggle_wiper() -> void:
	_wiper_active = not _wiper_active

func is_wiper_active() -> bool:
	return _wiper_active

func get_wiper_angle() -> float:
	return wiper_pivot.rotation.z if wiper_pivot != null else 0.0

func _build_detailed_wiper() -> void:
	if wiper_pivot == null:
		return
	var old_arm: Node = wiper_pivot.get_node_or_null("WiperArm")
	if old_arm != null:
		old_arm.visible = false
	var gunmetal: StandardMaterial3D = _make_mat(Color(0.16, 0.18, 0.21), 0.28, 0.85)
	var chrome: StandardMaterial3D = _make_mat(Color(0.78, 0.82, 0.86), 0.18, 0.94)
	var anodized: StandardMaterial3D = _make_mat(Color(0.11, 0.12, 0.14), 0.34, 0.72)
	var rubber: StandardMaterial3D = _make_mat(Color(0.05, 0.05, 0.06), 0.64, 0.08)
	# 底座軸承與鍍鉻螺帽
	_add_cyl(wiper_pivot, Vector3(0.0, 0.0, 0.0), 0.044, 0.05, gunmetal)
	_add_cyl(wiper_pivot, Vector3(0.0, 0.0, 0.015), 0.019, 0.06, chrome)
	# 雙臂平行連桿 (0 ~ 0.62m)
	_add_box(wiper_pivot, Vector3(0.31, 0.019, 0.0), Vector3(0.62, 0.014, 0.018), gunmetal)
	_add_box(wiper_pivot, Vector3(0.31, -0.019, 0.0), Vector3(0.62, 0.014, 0.018), gunmetal)
	# 鉸接關節與張力彈簧座 (x = 0.58m)
	_add_cyl(wiper_pivot, Vector3(0.58, 0.0, 0.0), 0.026, 0.036, chrome)
	# 空氣力學導流骨架 (0.56 ~ 1.54m，幾乎覆蓋整個前擋風玻璃高度)
	_add_box(wiper_pivot, Vector3(1.05, 0.008, 0.0), Vector3(0.98, 0.026, 0.022), anodized)
	_add_box(wiper_pivot, Vector3(0.96, 0.012, 0.0), Vector3(0.065, 0.032, 0.028), chrome)
	for cx in [0.68, 0.88, 1.14, 1.38]:
		_add_box(wiper_pivot, Vector3(float(cx), -0.006, 0.0), Vector3(0.024, 0.022, 0.026), chrome)
	# 貼合玻璃之消光橡膠刮水條
	_add_box(wiper_pivot, Vector3(1.06, -0.016, -0.004), Vector3(1.00, 0.012, 0.014), rubber)

func _enhance_rain_particles() -> void:
	if rain_particles == null:
		return
	rain_particles.amount = 1400
	rain_particles.lifetime = 0.95
	var drop_mat: StandardMaterial3D = StandardMaterial3D.new()
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.76, 0.88, 0.98, 0.44)
	drop_mat.roughness = 0.12
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.014, 0.72, 0.014)
	bm.material = drop_mat
	rain_particles.draw_pass_1 = bm


func _apply_web_unshaded_recursive(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.material_override is StandardMaterial3D:
			(mi.material_override as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var mat: Material = mi.get_active_material(s_idx)
				if mat is StandardMaterial3D:
					var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					dup.normal_enabled = false
					mi.set_surface_override_material(s_idx, dup)
	for ch in n.get_children():
		_apply_web_unshaded_recursive(ch)

func build_world(route) -> void:
	if _built:
		return
	_built = true
	_route_ref = route
	var root: Node3D = Node3D.new()
	root.name = "GeneratedWorld"
	add_child(root)

	_mount_glb_tram_body()
	_build_harbor_water(root)
	_build_smooth_corridor(root, route)
	_build_shoushan_mountains(root)
	_build_stations(root, route)
	_build_crossings(root, route)
	_build_landmarks(root, route)
	_build_people(root, route)

func apply_weather_and_livery(weather: String, train_type: String, headlight_on: bool) -> void:
	var env: Environment = world_env.environment
	var sky_mat: PanoramaSkyMaterial = env.sky.sky_material as PanoramaSkyMaterial
	var night_emit: float = 0.35

	if weather == "day":
		if sky_mat != null and _sky_day != null:
			sky_mat.panorama = _sky_day
		env.ambient_light_energy = 0.36
		env.tonemap_exposure = 0.84
		env.fog_light_color = Color(0.66, 0.78, 0.88)
		env.fog_density = 0.00022
		sun_light.light_color = Color(1.0, 0.96, 0.90)
		sun_light.light_energy = 1.25
		sun_light.rotation_degrees = Vector3(-44, 34, 0)
		if rain_particles != null: rain_particles.emitting = false
		_wiper_active = false
		night_emit = 0.10
		if _water_mat != null:
			_water_mat.set_shader_parameter("sky_tint", Color(0.32, 0.56, 0.78, 1.0))
	elif weather == "night":
		if sky_mat != null and _sky_night != null:
			sky_mat.panorama = _sky_night
		env.ambient_light_energy = 0.16
		env.tonemap_exposure = 0.95
		env.fog_light_color = Color(0.05, 0.09, 0.16)
		env.fog_density = 0.00042
		sun_light.light_color = Color(0.42, 0.58, 0.88)
		sun_light.light_energy = 0.38
		sun_light.rotation_degrees = Vector3(-35, -35, 0)
		if rain_particles != null: rain_particles.emitting = false
		_wiper_active = false
		night_emit = 2.2
		if _water_mat != null:
			_water_mat.set_shader_parameter("sky_tint", Color(0.10, 0.18, 0.34, 1.0))
	elif weather == "rain":
		if sky_mat != null and _sky_day != null:
			sky_mat.panorama = _sky_day
		env.ambient_light_energy = 0.28
		env.tonemap_exposure = 0.82
		env.fog_light_color = Color(0.46, 0.52, 0.58)
		env.fog_density = 0.00075
		sun_light.light_color = Color(0.72, 0.78, 0.84)
		sun_light.light_energy = 0.72
		sun_light.rotation_degrees = Vector3(-42, 20, 0)
		if rain_particles != null: rain_particles.emitting = true
		_wiper_active = true
		night_emit = 0.85
		if _water_mat != null:
			_water_mat.set_shader_parameter("sky_tint", Color(0.36, 0.44, 0.52, 1.0))
	else:
		if sky_mat != null and _sky_dusk != null:
			sky_mat.panorama = _sky_dusk
		env.ambient_light_energy = 0.30
		env.tonemap_exposure = 0.86
		env.fog_light_color = Color(0.74, 0.58, 0.48)
		env.fog_density = 0.00028
		sun_light.light_color = Color(1.0, 0.84, 0.64)
		sun_light.light_energy = 1.18
		sun_light.rotation_degrees = Vector3(-22, 42, 0)
		if rain_particles != null: rain_particles.emitting = false
		_wiper_active = false
		night_emit = 0.55
		if _water_mat != null:
			_water_mat.set_shader_parameter("sky_tint", Color(0.72, 0.48, 0.30, 1.0))

	if OS.has_feature("web"):
		env.fog_enabled = false
		env.ssao_enabled = false
		env.glow_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_energy = 0.55 if weather == "night" else 0.85
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var ps: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial
			if weather == "day":
				ps.sky_top_color = Color(0.22, 0.54, 0.88)
				ps.sky_horizon_color = Color(0.76, 0.86, 0.94)
			elif weather == "night":
				ps.sky_top_color = Color(0.04, 0.07, 0.16)
				ps.sky_horizon_color = Color(0.10, 0.16, 0.28)
			elif weather == "rain":
				ps.sky_top_color = Color(0.32, 0.38, 0.44)
				ps.sky_horizon_color = Color(0.56, 0.62, 0.68)
			else:
				ps.sky_top_color = Color(0.26, 0.42, 0.66)
				ps.sky_horizon_color = Color(0.88, 0.62, 0.42)

	for m in _emissive_mats:
		m.emission_energy_multiplier = night_emit

	var show_hl: bool = headlight_on or weather == "night" or weather == "rain"
	headlight_l.visible = show_hl
	headlight_r.visible = show_hl

	var glb_m: Node = tram_body_mat_holder.get_node_or_null("TramGLBModel")
	if glb_m is Node3D:
		_apply_livery_to_glb(glb_m as Node3D, train_type)
	var stripe_mesh: MeshInstance3D = tram_body_mat_holder.get_node("LiveryStripe") as MeshInstance3D
	var smat: StandardMaterial3D = stripe_mesh.get_surface_override_material(0) as StandardMaterial3D
	if smat != null:
		if train_type == "citadis":
			smat.albedo_color = Color(0.10, 0.44, 0.72)
		elif train_type == "mikan":
			smat.albedo_color = Color(0.86, 0.48, 0.14)
		else:
			smat.albedo_color = Color(0.10, 0.52, 0.24)



func _enable_vertex_colors(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var mat: Material = mi.get_active_material(s_idx)
				var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D if (mat is StandardMaterial3D) else StandardMaterial3D.new()
				dup.vertex_color_use_as_albedo = true
				mi.set_surface_override_material(s_idx, dup)
	for ch in n.get_children():
		_enable_vertex_colors(ch)

func _apply_livery_to_glb(glb_node: Node3D, train_type: String) -> void:
	if glb_node == null:
		return
	var stripe_col: Color = Color(0.10, 0.56, 0.24)
	var hull_col: Color = Color(0.78, 0.81, 0.84)
	var roof_col: Color = Color(0.28, 0.31, 0.35)
	if train_type == "citadis":
		stripe_col = Color(0.06, 0.42, 0.80)
		hull_col = Color(0.78, 0.84, 0.90)
	elif train_type == "mikan":
		stripe_col = Color(0.90, 0.40, 0.08)
		hull_col = Color(0.95, 0.76, 0.34)
		roof_col = Color(0.38, 0.22, 0.12)
	_recolor_recursive(glb_node, stripe_col, hull_col, roof_col)

func _recolor_recursive(n: Node, stripe_col: Color, hull_col: Color, roof_col: Color) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var mat: Material = mi.get_active_material(s_idx)
				if mat is StandardMaterial3D:
					var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					if dup.resource_name == "LRTGreen" or (dup.albedo_color.g > dup.albedo_color.r + 0.15):
						dup.albedo_color = stripe_col
						dup.resource_name = "LRTGreen"
					elif dup.resource_name == "WhiteHull" or (dup.albedo_color.r > 0.70 and dup.albedo_color.g > 0.70):
						dup.albedo_color = hull_col
						dup.resource_name = "WhiteHull"
					elif dup.resource_name == "RoofPod":
						dup.albedo_color = roof_col
						dup.resource_name = "RoofPod"
					mi.set_surface_override_material(s_idx, dup)
	for ch in n.get_children():
		_recolor_recursive(ch, stripe_col, hull_col, roof_col)

func get_camera_label() -> String:
	if _cam_mode == 1:
		return "視角:追尾"
	elif _cam_mode == 2:
		return "視角:塗裝"
	return "視角:駕駛"

func set_camera_mode(mode: int) -> void:
	_cam_mode = mode
	cab_cam.current = (mode == 0)
	chase_cam.current = (mode == 1)
	side_cam.current = (mode == 2)
	if cab_interior != null:
		cab_interior.visible = (mode == 0)
	if tram_body_mat_holder != null:
		tram_body_mat_holder.visible = (mode != 0)

func update_tram_pose(route, s: float) -> void:
	var pose: Dictionary = route.sample_world_transform(s, 1.85)
	var pos: Vector3 = pose["pos"] as Vector3
	var yaw: float = float(pose["yaw"])
	var grade: float = route.get_grade_at(s)
	tram_node.position = pos
	tram_node.rotation = Vector3(atan(grade), -yaw, 0.0)

	var ds: float = absf(s - _last_s)
	_last_s = s
	var speed_est: float = clampf(ds * 60.0, 0.0, 16.0)
	_sway_t += ds * 0.65
	if cab_cam != null:
		var sway_x: float = sin(_sway_t * 2.1) * 0.012 * clampf(speed_est / 8.0, 0.0, 1.0)
		var sway_y: float = absf(sin(_sway_t * 4.2)) * 0.009 * clampf(speed_est / 8.0, 0.0, 1.0)
		cab_cam.position = Vector3(sway_x, 2.22 + sway_y, -15.35)
		cab_cam.fov = lerpf(cab_cam.fov, 58.0 + clampf(speed_est * 0.40, 0.0, 5.0), 0.12)

func _make_pbr_mat(tex_al: Texture2D, tex_nm: Texture2D = null, tile_scale: Vector3 = Vector3(1.0, 1.0, 1.0), rough: float = 0.80, metal: float = 0.0, triplanar: bool = false) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	if tex_al != null:
		m.albedo_texture = tex_al
	if tex_nm != null and not OS.has_feature("web"):
		m.normal_enabled = true
		m.normal_texture = tex_nm
		m.normal_scale = 0.85
	m.roughness = rough
	m.metallic = metal
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	m.uv1_scale = tile_scale
	if not triplanar:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if OS.has_feature("web"):
		m.uv1_triplanar = false
		m.uv1_world_triplanar = false
	return m

func _make_mat(col: Color, rough: float = 0.72, metal: float = 0.0, emit: Color = Color.BLACK) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emit != Color.BLACK:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = 0.55
		_emissive_mats.append(m)
	return m

func _station_road_shift(route, s: float) -> float:
	var best_shift: float = 0.0
	for st_var in route.stations:
		var st: Dictionary = st_var as Dictionary
		var st_s: float = float(st.get("stop_s", st.get("s", 0.0)))
		var d: float = absf(s - st_s)
		if d <= 20.0:
			return -4.20
		elif d < 48.0:
			var w: float = 0.5 * (1.0 + cos(PI * (d - 20.0) / 28.0))
			best_shift = minf(best_shift, -4.20 * w)
	return best_shift

func _build_ribbon(parent: Node3D, route, x_left: float, x_right: float, y_top: float, mat: Material, u_repeat: float, meters_per_v: float, height_wall: float = 0.0, use_road_shift: bool = false) -> void:
	# 連續平滑曲帶網格：徹底消除分段方塊的鋸齒與割裂感
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step_m: float = 4.0
	var s_min: float = -40.0
	var s_max: float = route.total_length_m + 80.0
	var pts_l: Array[Vector3] = []
	var pts_r: Array[Vector3] = []
	var vs: Array[float] = []

	var s: float = s_min
	while s <= s_max:
		var p: Dictionary = route.sample_world_transform(s, 0.0)
		var pos: Vector3 = p["pos"] as Vector3
		var yaw: float = float(p["yaw"])
		var right_v: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))
		var rshift: float = _station_road_shift(route, s) if use_road_shift else 0.0
		pts_l.append(pos + right_v * (x_left + rshift) + Vector3(0.0, y_top, 0.0))
		pts_r.append(pos + right_v * (x_right + rshift) + Vector3(0.0, y_top, 0.0))
		vs.append(s / meters_per_v)
		s += step_m

	for i in range(pts_l.size() - 1):
		var a: Vector3 = pts_l[i]
		var b: Vector3 = pts_r[i]
		var c: Vector3 = pts_r[i + 1]
		var d: Vector3 = pts_l[i + 1]
		var v0: float = vs[i]
		var v1: float = vs[i + 1]
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.0, v0)); st.add_vertex(a)
		st.set_uv(Vector2(u_repeat, v1)); st.add_vertex(c)
		st.set_uv(Vector2(u_repeat, v0)); st.add_vertex(b)
		st.set_uv(Vector2(0.0, v0)); st.add_vertex(a)
		st.set_uv(Vector2(0.0, v1)); st.add_vertex(d)
		st.set_uv(Vector2(u_repeat, v1)); st.add_vertex(c)

		if height_wall > 0.001:
			var ab: Vector3 = a - Vector3(0.0, height_wall, 0.0)
			var bb: Vector3 = b - Vector3(0.0, height_wall, 0.0)
			var cb: Vector3 = c - Vector3(0.0, height_wall, 0.0)
			var db: Vector3 = d - Vector3(0.0, height_wall, 0.0)
			# Right side face
			st.set_normal(Vector3.RIGHT)
			st.set_uv(Vector2(0.0, v0)); st.add_vertex(b)
			st.set_uv(Vector2(0.2, v0)); st.add_vertex(bb)
			st.set_uv(Vector2(0.2, v1)); st.add_vertex(cb)
			st.set_uv(Vector2(0.0, v0)); st.add_vertex(b)
			st.set_uv(Vector2(0.2, v1)); st.add_vertex(cb)
			st.set_uv(Vector2(0.0, v1)); st.add_vertex(c)
			# Left side face
			st.set_normal(Vector3.LEFT)
			st.set_uv(Vector2(0.0, v0)); st.add_vertex(ab)
			st.set_uv(Vector2(0.2, v0)); st.add_vertex(a)
			st.set_uv(Vector2(0.2, v1)); st.add_vertex(d)
			st.set_uv(Vector2(0.0, v0)); st.add_vertex(ab)
			st.set_uv(Vector2(0.2, v1)); st.add_vertex(d)
			st.set_uv(Vector2(0.0, v1)); st.add_vertex(db)

	if not OS.has_feature("web"):
		st.generate_tangents()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)

func _add_box(parent: Node3D, pos: Vector3, sz: Vector3, mat: Material, yaw: float = 0.0) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	parent.add_child(mi)
	return mi

func _add_gable_roof(parent: Node3D, pos: Vector3, sz: Vector3, mat: Material, yaw: float = 0.0) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PrismMesh = PrismMesh.new()
	pm.size = sz
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	parent.add_child(mi)
	return mi

func _add_cyl(parent: Node3D, pos: Vector3, r: float, h: float, mat: Material, rot_z: float = 0.0) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = r * 0.85
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.z = rot_z
	parent.add_child(mi)
	return mi

func _add_palm_tree(parent: Node3D, pos: Vector3, h: float, trunk_mat: Material, frond_mat: Material) -> void:
	var tree: Node3D = Node3D.new()
	tree.position = pos
	parent.add_child(tree)
	_add_cyl(tree, Vector3(0.0, h * 0.5, 0.0), 0.22, h, trunk_mat)
	var crown: Node3D = Node3D.new()
	crown.position = Vector3(0.0, h - 0.15, 0.0)
	tree.add_child(crown)
	for i in range(9):
		var a: float = (float(i) / 9.0) * TAU + pos.z * 0.17
		var piv: Node3D = Node3D.new()
		piv.rotation.y = a
		piv.rotation.x = -0.58 - (float(i % 2) * 0.22)
		crown.add_child(piv)
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(1.55, 3.4)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = qm
		mi.material_override = frond_mat
		mi.position = Vector3(0.0, 0.0, 1.65)
		mi.rotation.x = -PI * 0.5
		piv.add_child(mi)

func _add_leafy_tree(parent: Node3D, pos: Vector3, h: float, trunk_mat: Material, leaf_mat: Material) -> void:
	var tree: Node3D = Node3D.new()
	tree.position = pos
	parent.add_child(tree)
	_add_cyl(tree, Vector3(0.0, h * 0.34, 0.0), 0.26, h * 0.68, trunk_mat)
	var crown_y: float = h * 0.72
	for i in range(4):
		var qm: QuadMesh = QuadMesh.new()
		var sz: float = h * 0.80
		qm.size = Vector2(sz, sz)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = qm
		mi.material_override = leaf_mat
		mi.position = Vector3(0.0, crown_y, 0.0)
		mi.rotation.y = float(i) * (PI * 0.25)
		tree.add_child(mi)

var _glb_cache: Dictionary = {}

const WEB_HEAVY_GLBS: Array = [
	"demon_slayer_-_rengoku_kyoujurou.glb",
	"taiwan_stall_noodle.glb",
	"taiwan_stall_133.glb",
	"bentley_taxi.glb",
	"eve_stellar_blade_2.glb",
	"corner_grocer.glb",
	"nezuko_kamado_demon_slayer__kimetsu_no_yaiba.glb"
]

func _instantiate_glb(res_path: String) -> Node3D:
	if OS.has_feature("web"):
		var fname: String = res_path.get_file()
		if fname in WEB_HEAVY_GLBS:
			if fname == "kaohsiung_lrt_caf_urbos3.glb":
				res_path = "res://models/kaohsiung_lrt_tram.glb"
			elif fname.begins_with("taiwan_stall_"):
				res_path = "res://models/pier2_market_stall.glb"
			elif fname == "taiwan_metal_chair.glb":
				res_path = "res://models/taiwan_plastic_chair.glb"
			else:
				return null
	if _glb_cache.has(res_path):
		var cached: Resource = _glb_cache[res_path] as Resource
		if cached is PackedScene:
			var c_inst: Node = (cached as PackedScene).instantiate()
			if c_inst is Node3D:
				return c_inst as Node3D
	if ResourceLoader.exists(res_path):
		var packed: Resource = load(res_path)
		if packed is PackedScene:
			_glb_cache[res_path] = packed
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Node3D:
				return inst as Node3D
	if OS.has_feature("web"):
		return null
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if doc.append_from_file(abs_path, state) == OK:
		var gen: Node = doc.generate_scene(state)
		if gen is Node3D:
			return gen as Node3D
	return null


func _compute_aabb(node: Node3D) -> AABB:
	var box: AABB = AABB()
	var has_box: bool = false
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back() as Array
		var cur: Node = item[0] as Node
		var xf: Transform3D = item[1] as Transform3D
		if cur.is_queued_for_deletion():
			continue
		if cur is Node3D:
			var n3: Node3D = cur as Node3D
			var cur_xf: Transform3D = xf * n3.transform if cur != node else Transform3D.IDENTITY
			if cur is MeshInstance3D:
				var mi: MeshInstance3D = cur as MeshInstance3D
				var a: AABB = mi.get_aabb()
				var corners: Array = [
					a.position,
					a.position + Vector3(a.size.x, 0, 0),
					a.position + Vector3(0, a.size.y, 0),
					a.position + Vector3(0, 0, a.size.z),
					a.position + Vector3(a.size.x, a.size.y, 0),
					a.position + Vector3(a.size.x, 0, a.size.z),
					a.position + Vector3(0, a.size.y, a.size.z),
					a.position + a.size
				]
				for c_var in corners:
					var wc: Vector3 = cur_xf * (c_var as Vector3)
					if not has_box:
						box = AABB(wc, Vector3.ZERO)
						has_box = true
					else:
						box = box.expand(wc)
			for ch in cur.get_children():
				stack.append([ch, cur_xf])
	return box

func _strip_stray_planes(n: Node) -> void:
	var nname: String = n.name.to_lower()
	if nname.begins_with("image_") or nname.contains("google_earth_snapshot"):
		n.queue_free()
		return
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		var a: AABB = mi.get_aabb()
		var max_s: float = maxf(a.size.x, maxf(a.size.y, a.size.z))
		var min_s: float = minf(a.size.x, minf(a.size.y, a.size.z))
		if max_s > 12000.0 and min_s < 2.0:
			mi.queue_free()
			return
	for ch in n.get_children():
		_strip_stray_planes(ch)

func _wrap_fitted_glb(res_path: String, target_height: float, align_long_z: bool = false, max_footprint: float = 0.0) -> Node3D:
	var raw: Node3D = _instantiate_glb(res_path)
	if raw == null:
		return null
	_strip_stray_planes(raw)
	var wrapper: Node3D = Node3D.new()
	wrapper.add_child(raw)
	var box: AABB = _compute_aabb(raw)
	if box.size.y > 0.05:
		if align_long_z and box.size.x > box.size.z:
			raw.rotation.y = PI * 0.5
			box = _compute_aabb(raw)
		var sc: float = target_height / box.size.y if target_height > 0.0 else 1.0
		if max_footprint > 0.0:
			var max_xz: float = maxf(box.size.x, box.size.z)
			if max_xz > 0.05:
				sc = minf(sc, max_footprint / max_xz)
		raw.scale = Vector3(sc, sc, sc)
		var min_y: float = box.position.y * sc
		var cx: float = (box.position.x + box.size.x * 0.5) * sc
		var cz: float = (box.position.z + box.size.z * 0.5) * sc
		raw.position = Vector3(-cx, -min_y, -cz)
	return wrapper

func _mount_glb_tram_body() -> void:
	if tram_body_mat_holder == null:
		return
	var tram_glb: Node3D = _wrap_fitted_glb("res://models/kaohsiung_lrt_caf_urbos3.glb", 3.45, true)
	if tram_glb == null:
		tram_glb = _instantiate_glb("res://models/kaohsiung_lrt_tram.glb")
	if tram_glb != null:
		for c in tram_body_mat_holder.get_children():
			if c is Node3D:
				(c as Node3D).visible = false
		tram_glb.name = "TramGLBModel"
		tram_body_mat_holder.add_child(tram_glb)
		tram_body_mat_holder.visible = chase_cam.current

func _build_harbor_water(parent: Node3D) -> void:
	var plane: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1600, 860)
	pm.subdivide_width = 28
	pm.subdivide_depth = 28
	plane.mesh = pm
	if OS.has_feature("web"):
		var w_std: StandardMaterial3D = _make_mat(Color(0.08, 0.24, 0.38), 0.22, 0.20)
		plane.material_override = w_std
	else:
		_water_mat = ShaderMaterial.new()
		_water_mat.shader = load("res://shaders/harbor_water.gdshader") as Shader
		plane.material_override = _water_mat
	plane.position = Vector3(-818.0, -0.78, -320.0)
	parent.add_child(plane)

func _build_smooth_corridor(parent: Node3D, route) -> void:
	var track_mat: StandardMaterial3D = _make_pbr_mat(_tex_track_al, _tex_track_nm, Vector3(1.0, 1.0, 1.0), 0.84, 0.08, false)
	var asphalt_mat: StandardMaterial3D = _make_pbr_mat(_tex_asphalt_al, _tex_asphalt_nm, Vector3(1.0, 1.0, 1.0), 0.86, 0.02, false)
	var pave_mat: StandardMaterial3D = _make_pbr_mat(_tex_paving_al, _tex_paving_nm, Vector3(1.0, 1.0, 1.0), 0.82, 0.0, false)
	var curb_mat: StandardMaterial3D = _make_mat(Color(0.58, 0.59, 0.57), 0.86)
	var seawall_mat: StandardMaterial3D = _make_mat(Color(0.52, 0.53, 0.51), 0.88)
	var rail_mat: StandardMaterial3D = _make_mat(Color(0.68, 0.72, 0.76), 0.20, 0.94)
	var pole_mat: StandardMaterial3D = _make_mat(Color(0.20, 0.23, 0.26), 0.42, 0.65)
	var lamp_emit: StandardMaterial3D = _make_mat(Color(1.0, 0.90, 0.68), 0.2, 0.0, Color(1.0, 0.84, 0.50))
	var trunk_mat: StandardMaterial3D = _make_mat(Color(0.30, 0.23, 0.18), 0.92)

	# 1. 連續平滑曲帶：雙股 AI 草皮嵌入式輕軌路權 + 混凝土路緣 + 海濱柏油車道 + 港灣花崗岩步道 + 海堤 + 駁二廣場
	_build_ribbon(parent, route, -3.70,  3.70,  0.00, track_mat,   2.0,  5.5, 0.0)
	_build_ribbon(parent, route, -4.05, -3.70,  0.10, curb_mat,    1.0,  6.0, 0.14)
	_build_ribbon(parent, route,  3.70,  4.05,  0.10, curb_mat,    1.0,  6.0, 0.14)
	_build_ribbon(parent, route,  -8.40, -3.70, -0.04, pave_mat,    1.5, 4.5, 0.0)
	_build_ribbon(parent, route, -11.20, -4.05, -0.02, asphalt_mat, 1.0, 9.0, 0.0, true)
	_build_ribbon(parent, route, -17.00, -11.20, 0.04, pave_mat,    2.0, 4.5, 0.10, true)
	_build_ribbon(parent, route, -17.65, -17.00, 0.78, seawall_mat, 1.0, 6.0, 1.40, true)
	_build_ribbon(parent, route,  4.05,  42.00,  0.00, pave_mat,   10.0, 4.5, 0.0)
	# C12 駁二大義之後進入鹽埕/哈瑪星純陸地區段：左側不再是海，改為寬闊綠帶與街區地面
	var inland_grass: StandardMaterial3D = _make_pbr_mat(_tex_track_al, _tex_track_nm, Vector3(0.18, 0.18, 0.18), 0.90, 0.0, true)
	var inland_land: MeshInstance3D = MeshInstance3D.new()
	var ipm: PlaneMesh = PlaneMesh.new()
	ipm.size = Vector2(260.0, 1450.0)
	inland_land.mesh = ipm
	inland_land.material_override = inland_grass
	inland_land.position = Vector3(-148.0, -0.05, -1460.0)
	parent.add_child(inland_land)

	# 2. 連續平滑 3D 反光鋼軌（沿彎道無縫延伸）
	for rx in [-2.42, -1.28, 1.28, 2.42]:
		_build_ribbon(parent, route, rx - 0.045, rx + 0.045, 0.035, rail_mat, 1.0, 6.0, 0.04)

	# 3. 沿線棕櫚樹、闊葉樹與現代路燈
	var palm_mat: StandardMaterial3D = StandardMaterial3D.new()
	palm_mat.albedo_texture = _tex_palm
	palm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	palm_mat.alpha_scissor_threshold = 0.45
	palm_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	palm_mat.roughness = 0.78

	var leaf_mat: StandardMaterial3D = StandardMaterial3D.new()
	leaf_mat.albedo_texture = _tex_foliage
	leaf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	leaf_mat.alpha_scissor_threshold = 0.42
	leaf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf_mat.roughness = 0.80

	var s: float = 0.0
	while s <= route.total_length_m:
		var p: Dictionary = route.sample_world_transform(s, 0.0)
		var pos: Vector3 = p["pos"] as Vector3
		var yaw: float = float(p["yaw"])
		var right_v: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))

		if int(s) % 32 == 0:
			var rshift: float = _station_road_shift(route, s)
			var lpos: Vector3 = pos + right_v * (-11.6 + rshift)
			_add_cyl(parent, lpos + Vector3(0.0, 3.6, 0.0), 0.09, 7.2, pole_mat)
			_add_box(parent, lpos + right_v * 0.9 + Vector3(0.0, 7.1, 0.0), Vector3(1.9, 0.10, 0.24), pole_mat, -yaw)
			_add_box(parent, lpos + right_v * 1.5 + Vector3(0.0, 6.98, 0.0), Vector3(0.58, 0.08, 0.26), lamp_emit, -yaw)
			_add_palm_tree(parent, pos + right_v * (-15.2 + rshift), 7.8 + float(int(s) % 15) * 0.12, trunk_mat, palm_mat)

		if int(s) % 40 == 20:
			_add_leafy_tree(parent, pos + right_v * 8.2, 6.8 + float(int(s) % 12) * 0.10, trunk_mat, leaf_mat)
		s += 4.0

func _build_shoushan_mountains(parent: Node3D) -> void:
	var mmat: StandardMaterial3D = _make_mat(Color(0.20, 0.28, 0.26), 0.96)
	var mmat2: StandardMaterial3D = _make_mat(Color(0.26, 0.32, 0.36), 0.96)
	var peaks: Array = [
		Vector3(340, 48, -1650), Vector3(240, 64, -1980),
		Vector3(140, 82, -2380), Vector3(-60, 58, -2620)
	]
	for i in range(peaks.size()):
		var p: Vector3 = peaks[i] as Vector3
		var mi: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 18.0
		cm.bottom_radius = 240.0
		cm.height = p.y * 2.4
		mi.mesh = cm
		mi.material_override = mmat if i < 2 else mmat2
		mi.position = Vector3(p.x, p.y * 0.85, p.z)
		parent.add_child(mi)

func _build_stations(parent: Node3D, route) -> void:
	for st_var in route.stations:
		var st: Dictionary = st_var as Dictionary
		var s: float = float(st.get("stop_s", st.get("s", 0.0)))
		var p: Dictionary = route.sample_world_transform(s, 0.0)
		var pos: Vector3 = p["pos"] as Vector3
		var yaw: float = float(p["yaw"])
		var right_v: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))

		var st_glb: Node3D = _wrap_fitted_glb("res://models/01_klrt_standard_station.glb", 4.2, true)
		if st_glb != null:
			st_glb.position = pos
			st_glb.rotation.y = -yaw
			parent.add_child(st_glb)

		var lbl: Label3D = Label3D.new()
		lbl.text = "%s %s" % [str(st.get("code", "")), str(st.get("name", ""))]
		lbl.font_size = 58
		lbl.modulate = Color(0.95, 0.98, 0.94)
		lbl.outline_modulate = Color(0.06, 0.20, 0.10)
		lbl.outline_size = 10
		lbl.position = pos + right_v * 4.8 + Vector3(0.0, 3.6, 14.0)
		lbl.rotation.y = -yaw
		parent.add_child(lbl)

	# 各站月台不重複動漫與遊戲角色等車（13 位角色平均分配於 C11~C14，絕不重複）
	var station_chars: Array = [
		["tanjiro_kamado_demon_slayer_kimetsu_no_yaiba.glb", 0.0, 4.0, 4.95, 1.68, 0.0],
		["nezuko_kamado_demon_slayer__kimetsu_no_yaiba.glb", 0.0, 5.8, 4.95, 1.52, 0.0],
		["zenitsu_-_kimetsu_no_yaiba__figure.glb", 0.0, 4.5, -4.95, 1.66, 0.0],
		["inosuke_hashibira.glb", 0.0, 6.5, -4.95, 1.70, 0.0],
		["demon_slayer_-_rengoku_kyoujurou.glb", 680.0, -3.2, 4.95, 1.78, 0.0],
		["kamado_nezuko_kimetsu_no_yaiba.glb", 680.0, -1.2, 4.95, 1.52, 0.0],
		["kamen_rider_black.glb", 680.0, 2.5, -4.95, 1.78, 0.0],
		["gokuz.glb", 1320.0, -2.5, 4.95, 1.75, 0.0],
		["dragon_ball_z_super_saiyan_vegeta.glb", 1320.0, -0.5, 4.95, 1.66, 0.0],
		["dragon_ball_z_trunks.glb", 1320.0, 2.0, -4.95, 1.72, 0.0],
		["kamen_rider.glb", 1920.0, -3.2, 4.95, 1.78, 0.0],
		["2b_nier_automata.glb", 1920.0, -1.0, 4.95, 1.70, 0.0],
		["eve_stellar_blade_2.glb", 1920.0, 2.0, -4.95, 1.70, 0.0]
	]
	for ch_var in station_chars:
		var ch: Array = ch_var as Array
		var ch_s: float = float(ch[1]) + float(ch[2])
		var cp: Dictionary = route.sample_world_transform(ch_s, 0.0)
		var cpos: Vector3 = cp["pos"] as Vector3
		var cyaw: float = float(cp["yaw"])
		var cr: Vector3 = Vector3(cos(cyaw), 0.0, sin(cyaw))
		var x_side: float = float(ch[3])
		var ch_node: Node3D = _wrap_fitted_glb("res://models/" + str(ch[0]), float(ch[4]), false, 1.8)
		if ch_node != null:
			ch_node.position = cpos + cr * x_side + Vector3(0.0, 0.65, 0.0)
			ch_node.rotation.y = -cyaw + float(ch[5])
			parent.add_child(ch_node)

func _build_crossings(parent: Node3D, route) -> void:
	var road_mat: StandardMaterial3D = _make_pbr_mat(_tex_asphalt_al, _tex_asphalt_nm, Vector3(0.16, 0.16, 0.16), 0.86, 0.02, true)
	var stripe_mat: StandardMaterial3D = _make_mat(Color(0.84, 0.85, 0.84), 0.72)

	for cx_var in route.crossings:
		var cx: Dictionary = cx_var as Dictionary
		var s: float = float(cx.get("s", 0.0))
		var p: Dictionary = route.sample_world_transform(s, 0.0)
		var pos: Vector3 = p["pos"] as Vector3
		var yaw: float = float(p["yaw"])
		var right_v: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))

		_add_box(parent, pos + Vector3(0.0, -0.01, 0.0), Vector3(34.0, 0.06, 11.0), road_mat, -yaw)
		for zx in range(-4, 5):
			_add_box(parent, pos + right_v * (float(zx) * 1.4) + Vector3(0.0, 0.03, 6.2), Vector3(0.65, 0.02, 2.2), stripe_mat, -yaw)

		# 真實輕軌號誌燈與立柱（03_klrt_signal_catenary.glb）
		var sig_glb: Node3D = _wrap_fitted_glb("res://models/03_klrt_signal_catenary.glb", 5.6, false)
		if sig_glb != null:
			sig_glb.position = pos + right_v * 5.2
			sig_glb.rotation.y = -yaw
			parent.add_child(sig_glb)

		# 路口停等小黃計程車（10_taiwan_yellow_taxi.glb）與台灣機車群（11_taiwan_scooter.glb）
		var taxi_glb: Node3D = _wrap_fitted_glb("res://models/10_taiwan_yellow_taxi.glb", 1.55, true)
		if taxi_glb != null:
			taxi_glb.position = pos + right_v * 10.6
			taxi_glb.rotation.y = -yaw - PI * 0.5
			parent.add_child(taxi_glb)

		for sc_i in range(3):
			var sc_glb: Node3D = _wrap_fitted_glb("res://models/11_taiwan_scooter.glb", 1.15, true)
			if sc_glb != null:
				_attach_scooter_rider(sc_glb, sc_i)
				sc_glb.position = pos + right_v * (7.2 + float(sc_i) * 1.1) + Vector3(0.0, 0.0, 2.4 - float(sc_i) * 1.2)
				sc_glb.rotation.y = -yaw - PI * 0.5
				parent.add_child(sc_glb)

func _attach_scooter_rider(sc_node: Node3D, idx: int) -> void:
	var jacket_cols: Array = [
		Color(0.92, 0.36, 0.14),
		Color(0.16, 0.62, 0.86),
		Color(0.88, 0.22, 0.26),
		Color(0.22, 0.72, 0.42),
		Color(0.94, 0.76, 0.18)
	]
	var helmet_cols: Array = [
		Color(0.96, 0.97, 0.98),
		Color(0.92, 0.20, 0.20),
		Color(0.98, 0.82, 0.14),
		Color(0.18, 0.56, 0.92)
	]
	var j_mat: StandardMaterial3D = _make_mat(jacket_cols[idx % jacket_cols.size()] as Color, 0.72)
	var h_mat: StandardMaterial3D = _make_mat(helmet_cols[idx % helmet_cols.size()] as Color, 0.28, 0.15)
	var p_mat: StandardMaterial3D = _make_mat(Color(0.16, 0.19, 0.24), 0.85)
	var v_mat: StandardMaterial3D = _make_mat(Color(0.06, 0.08, 0.10), 0.15, 0.50)
	# 騎士上半身（坐於椅墊 z=-0.18，挺立清楚可見）
	_add_box(sc_node, Vector3(0.0, 1.08, -0.18), Vector3(0.42, 0.56, 0.26), j_mat)
	# 雙臂向前伸握把手
	_add_box(sc_node, Vector3(-0.24, 1.05, 0.08), Vector3(0.11, 0.12, 0.50), j_mat)
	_add_box(sc_node, Vector3(0.24, 1.05, 0.08), Vector3(0.11, 0.12, 0.50), j_mat)
	# 雙腿跨坐於踏板
	_add_box(sc_node, Vector3(-0.18, 0.64, 0.04), Vector3(0.14, 0.46, 0.34), p_mat)
	_add_box(sc_node, Vector3(0.18, 0.64, 0.04), Vector3(0.14, 0.46, 0.34), p_mat)
	# 安全帽與黑色鏡片
	var hlm: MeshInstance3D = MeshInstance3D.new()
	var hsm: SphereMesh = SphereMesh.new()
	hsm.radius = 0.175
	hsm.height = 0.35
	hlm.mesh = hsm
	hlm.material_override = h_mat
	hlm.position = Vector3(0.0, 1.52, -0.14)
	sc_node.add_child(hlm)
	_add_box(sc_node, Vector3(0.0, 1.51, 0.02), Vector3(0.25, 0.11, 0.08), v_mat)

func _build_landmarks(parent: Node3D, route) -> void:
	var brick_mat: StandardMaterial3D = _make_pbr_mat(_tex_brick_al, _tex_brick_nm, Vector3(0.14, 0.14, 0.14), 0.86, 0.04, true)
	var roof_mat: StandardMaterial3D = _make_pbr_mat(_tex_roof_al, _tex_roof_nm, Vector3(0.20, 0.20, 0.20), 0.82, 0.05, true)
	var iron_mat: StandardMaterial3D = _make_mat(Color(0.14, 0.16, 0.18), 0.42, 0.72)
	var plinth_mat: StandardMaterial3D = _make_mat(Color(0.46, 0.45, 0.43), 0.88)

	var sky_mat: StandardMaterial3D = _make_pbr_mat(_tex_sky_al, null, Vector3(0.08, 0.08, 0.08), 0.24, 0.45, true)
	sky_mat.emission_enabled = true
	sky_mat.emission_texture = _tex_sky_em
	sky_mat.emission_energy_multiplier = 0.55
	_emissive_mats.append(sky_mat)

	var sky_mat_warm: StandardMaterial3D = _make_pbr_mat(_tex_sky_al, null, Vector3(0.10, 0.10, 0.10), 0.32, 0.25, true)
	sky_mat_warm.albedo_color = Color(0.92, 0.84, 0.76)
	sky_mat_warm.emission_enabled = true
	sky_mat_warm.emission_texture = _tex_sky_em
	sky_mat_warm.emission_energy_multiplier = 0.45
	_emissive_mats.append(sky_mat_warm)

	var sky_mat_cool: StandardMaterial3D = _make_pbr_mat(_tex_sky_al, null, Vector3(0.07, 0.07, 0.07), 0.18, 0.55, true)
	sky_mat_cool.albedo_color = Color(0.76, 0.86, 0.96)
	sky_mat_cool.emission_enabled = true
	sky_mat_cool.emission_texture = _tex_sky_em
	sky_mat_cool.emission_energy_multiplier = 0.60
	_emissive_mats.append(sky_mat_cool)

	var sky_mats: Array = [sky_mat, sky_mat_warm, sky_mat_cool]
	var container_blue: StandardMaterial3D = _make_mat(Color(0.12, 0.34, 0.54), 0.56, 0.28)
	var container_orange: StandardMaterial3D = _make_mat(Color(0.74, 0.36, 0.16), 0.56, 0.28)

	# 1. C11 真愛碼頭水岸區：高流館專用陸地半島 ＋ 真實高流館 ＋ 黃色小鴨 ＋ 兩側連接陸地之大港橋
	var land_pave: StandardMaterial3D = _make_pbr_mat(_tex_paving_al, _tex_paving_nm, Vector3(0.22, 0.22, 0.22), 0.82, 0.0, true)
	var land_wall: StandardMaterial3D = _make_mat(Color(0.50, 0.51, 0.49), 0.88)

	# 高雄流行音樂中心陸地半島（從海堤 -17m 延伸至 -88m，確保高流館穩固座落於陸地廣場）
	_add_box(parent, Vector3(-52.5, -0.35, -140.0), Vector3(71.0, 1.1, 130.0), land_wall)
	_add_box(parent, Vector3(-52.5, 0.22, -140.0), Vector3(70.6, 0.12, 129.6), land_pave)
	var kmu_glb: Node3D = _wrap_fitted_glb("res://models/kmu_music_center.glb", 42.0, false, 48.0)
	if kmu_glb != null:
		kmu_glb.position = Vector3(-50.0, 0.28, -140.0)
		parent.add_child(kmu_glb)

	# 路邊超人氣熊本熊吉祥物（駁二步道旁迎接輕軌列車）
	for km_s in [235.0, 860.0]:
		var kmp: Dictionary = route.sample_world_transform(km_s, 0.0)
		var kmpos: Vector3 = kmp["pos"] as Vector3
		var kmyaw: float = float(kmp["yaw"])
		var kmr: Vector3 = Vector3(cos(kmyaw), 0.0, sin(kmyaw))
		var kuma_glb: Node3D = _wrap_fitted_glb("res://models/kumamon.glb", 2.0, false, 2.0)
		if kuma_glb != null:
			kuma_glb.position = kmpos + kmr * 5.8
			kuma_glb.rotation.y = -kmyaw - PI * 0.5
			_enable_vertex_colors(kuma_glb)
			parent.add_child(kuma_glb)

	# 愛河灣三層樓高黃色小鴨（浮於大港橋與高流館之間水面）
	var duck_glb: Node3D = _wrap_fitted_glb("res://models/yellow_duck.glb", 10.5, false, 13.0)
	if duck_glb != null:
		duck_glb.position = Vector3(-42.0, -0.82, -265.0)
		duck_glb.rotation.y = 0.65
		parent.add_child(duck_glb)

	# 大港橋 ＋ 左右兩側完整陸地引道連接（東側接駁二海堤、西側接蓬萊商港陸地半島）
	var br_p: Dictionary = route.sample_world_transform(560.0, 0.0)
	var br_pos: Vector3 = br_p["pos"] as Vector3
	var br_yaw: float = float(br_p["yaw"])
	var br_r: Vector3 = Vector3(cos(br_yaw), 0.0, sin(br_yaw))
	# 東側陸地引道與緩升坡道（從海堤路面緩升銜接至大港橋東端橋面）
	_add_box(parent, br_pos - br_r * 22.0 + Vector3(0.0, -0.25, 0.0), Vector3(26.0, 1.3, 36.0), land_wall, -br_yaw)
	_add_box(parent, br_pos - br_r * 22.0 + Vector3(0.0, 0.42, 0.0), Vector3(25.6, 0.12, 35.6), land_pave, -br_yaw)
	var ramp_e: MeshInstance3D = _add_box(parent, br_pos - br_r * 31.0 + Vector3(0.0, 1.45, 0.0), Vector3(14.0, 0.45, 8.2), land_pave, -br_yaw)
	ramp_e.rotation.z = -0.16
	# 西側蓬萊陸地半島與緩升坡道（銜接大港橋西端橋面）
	_add_box(parent, br_pos - br_r * 102.0 + Vector3(0.0, -0.25, 0.0), Vector3(52.0, 1.3, 64.0), land_wall, -br_yaw)
	_add_box(parent, br_pos - br_r * 102.0 + Vector3(0.0, 0.42, 0.0), Vector3(51.6, 0.12, 63.6), land_pave, -br_yaw)
	var ramp_w: MeshInstance3D = _add_box(parent, br_pos - br_r * 79.0 + Vector3(0.0, 1.45, 0.0), Vector3(14.0, 0.45, 8.2), land_pave, -br_yaw)
	ramp_w.rotation.z = 0.16

	var br_glb: Node3D = _wrap_fitted_glb("res://models/great_harbor_bridge.glb", 22.0, true, 64.0)
	if br_glb != null:
		br_glb.position = br_pos - br_r * 54.0 + Vector3(0.0, 0.35, 0.0)
		br_glb.rotation.y = -br_yaw + PI * 0.5
		parent.add_child(br_glb)

	# 高雄港旅運中心（設於海堤陸側廣場）與高雄展覽館
	var ct_bay: Node3D = _wrap_fitted_glb("res://models/08_kaohsiung_cruise_terminal.glb", 28.0, false, 38.0)
	if ct_bay != null:
		_add_box(parent, Vector3(-42.0, -0.35, -365.0), Vector3(54.0, 1.1, 56.0), land_wall)
		_add_box(parent, Vector3(-42.0, 0.22, -365.0), Vector3(53.6, 0.12, 55.6), land_pave)
		ct_bay.position = Vector3(-42.0, 0.28, -365.0)
		parent.add_child(ct_bay)

	var exh_bay: Node3D = _wrap_fitted_glb("res://models/07_kaohsiung_exhibition_center.glb", 26.0, false, 40.0)
	if exh_bay != null:
		exh_bay.position = Vector3(88.0, 0.0, -150.0)
		parent.add_child(exh_bay)

	# 2. 亞灣天際線與商業區：真實 85 大樓（限制最大底座寬度，避免遮天）＋ 夢時代購物中心
	var t85: Node3D = _wrap_fitted_glb("res://models/kaohsiung_85_tower.glb", 180.0, false, 46.0)
	if t85 != null:
		t85.position = Vector3(135.0, 0.0, -240.0)
		parent.add_child(t85)

	var dm_p: Dictionary = route.sample_world_transform(360.0, 0.0)
	var dm_glb: Node3D = _wrap_fitted_glb("res://models/dream_mall.glb", 28.0, false, 42.0)
	if dm_glb != null:
		dm_glb.position = (dm_p["pos"] as Vector3) + Vector3(76.0, 0.0, 0.0)
		parent.add_child(dm_glb)

	# 3. 駁二藝術特區紅磚雙坡倉庫群（330m 保留為 ν鋼彈專屬開闊廣場避免穿模）
	for wh_s in range(110, 1180, 44):
		if wh_s == 330:
			continue
		var wp: Dictionary = route.sample_world_transform(float(wh_s), 0.0)
		var wpos: Vector3 = wp["pos"] as Vector3
		var wyaw: float = float(wp["yaw"])
		var wr: Vector3 = Vector3(cos(wyaw), 0.0, sin(wyaw))
		var bpos: Vector3 = wpos + wr * 21.5
		_add_box(parent, bpos + Vector3(0.0, 0.45, 0.0), Vector3(15.2, 0.9, 28.6), plinth_mat, -wyaw)
		_add_box(parent, bpos + Vector3(0.0, 4.7, 0.0), Vector3(14.6, 7.8, 28.0), brick_mat, -wyaw)
		_add_gable_roof(parent, bpos - wr * 3.65 + Vector3(0.0, 10.4, 0.0), Vector3(7.8, 3.6, 29.0), roof_mat, -wyaw)
		_add_gable_roof(parent, bpos + wr * 3.65 + Vector3(0.0, 10.4, 0.0), Vector3(7.8, 3.6, 29.0), roof_mat, -wyaw)
		_add_box(parent, bpos - wr * 8.2 + Vector3(0.0, 3.2, 0.0), Vector3(2.2, 0.14, 26.0), iron_mat, -wyaw)

	# 駁二藝術倉庫群（09_pier2_warehouse_art.glb）與高雄街道設施（12_kaohsiung_street_props.glb）
	for pa_s in [210.0, 490.0, 760.0, 1060.0]:
		var pap: Dictionary = route.sample_world_transform(pa_s, 0.0)
		var papos: Vector3 = pap["pos"] as Vector3
		var payaw: float = float(pap["yaw"])
		var par: Vector3 = Vector3(cos(payaw), 0.0, sin(payaw))
		var pa_glb: Node3D = _wrap_fitted_glb("res://models/09_pier2_warehouse_art.glb", 9.0, false, 16.0)
		if pa_glb != null:
			pa_glb.position = papos + par * 24.0
			pa_glb.rotation.y = -payaw
			parent.add_child(pa_glb)

	for sp_s in range(90, 1850, 95):
		var spp: Dictionary = route.sample_world_transform(float(sp_s), 0.0)
		var sppos: Vector3 = spp["pos"] as Vector3
		var spyaw: float = float(spp["yaw"])
		var spr: Vector3 = Vector3(cos(spyaw), 0.0, sin(spyaw))
		var sp_glb: Node3D = _wrap_fitted_glb("res://models/12_kaohsiung_street_props.glb", 2.6, false)
		if sp_glb != null:
			sp_glb.position = sppos + spr * 6.4
			sp_glb.rotation.y = -spyaw
			parent.add_child(sp_glb)

	# 馬路上動態行駛之台灣小黃計程車、賓利計程車與「有人騎乘的機車」（另有停放路邊的空機車）
	_moving_vehicles.clear()
	var rider_helmet: StandardMaterial3D = _make_mat(Color(0.92, 0.94, 0.96), 0.35)
	var rider_jacket: StandardMaterial3D = _make_mat(Color(0.18, 0.24, 0.36), 0.78)
	var rider_pants: StandardMaterial3D = _make_mat(Color(0.14, 0.16, 0.20), 0.85)
	for vh_i in range(10):
		var vh_s: float = 120.0 + float(vh_i) * 180.0
		var yt_car: Node3D = _wrap_fitted_glb("res://models/10_taiwan_yellow_taxi.glb", 1.55, true, 4.6)
		if yt_car != null:
			parent.add_child(yt_car)
			_moving_vehicles.append({"node": yt_car, "s": vh_s, "x_off": -6.0, "speed": 9.5 + float(vh_i % 3) * 1.5})

		var sc_road: Node3D = _wrap_fitted_glb("res://models/11_taiwan_scooter.glb", 1.15, true, 1.9)
		if sc_road != null:
			_attach_scooter_rider(sc_road, vh_i)
			parent.add_child(sc_road)
			_moving_vehicles.append({"node": sc_road, "s": vh_s + 75.0, "x_off": -9.2, "speed": -(8.5 + float(vh_i % 2) * 1.6)})

	# 停放於路邊人行道旁的無人機車
	for pk_sc_s in [190.0, 350.0, 620.0, 890.0, 1180.0, 1520.0]:
		var psp: Dictionary = route.sample_world_transform(pk_sc_s, 0.0)
		var pspos: Vector3 = psp["pos"] as Vector3
		var psyaw: float = float(psp["yaw"])
		var psr: Vector3 = Vector3(cos(psyaw), 0.0, sin(psyaw))
		var parked_sc: Node3D = _wrap_fitted_glb("res://models/11_taiwan_scooter.glb", 1.15, true, 1.9)
		if parked_sc != null:
			parked_sc.position = pspos + psr * 5.6
			parked_sc.rotation.y = -psyaw + 0.35
			parent.add_child(parked_sc)

	# 4. 鐵軌邊台灣在地攤販市集（4 款台灣攤販 .glb）＋ 旁邊擺放台灣紅塑膠椅與折疊鐵椅
	var stall_models: Array = [
		"res://models/taiwan_stall_guava.glb",
		"res://models/taiwan_stall_amei.glb",
		"res://models/taiwan_stall_133.glb",
		"res://models/taiwan_stall_noodle.glb",
		"res://models/pier2_market_stall.glb"
	]
	var stall_idx: int = 0
	for ms in range(180, 1420, 16):
		var mp: Dictionary = route.sample_world_transform(float(ms), 0.0)
		var mpos: Vector3 = mp["pos"] as Vector3
		var myaw: float = float(mp["yaw"])
		var mr: Vector3 = Vector3(cos(myaw), 0.0, sin(myaw))
		var m_path: String = str(stall_models[stall_idx % stall_models.size()])
		var mkt: Node3D = _wrap_fitted_glb(m_path, 2.95, false)
		if mkt != null:
			mkt.position = mpos + mr * (8.8 + float(stall_idx % 3) * 0.8)
			mkt.rotation.y = -myaw - PI * 0.5
			parent.add_child(mkt)
		if stall_idx % 2 == 0:
			var ch_p: String = "res://models/taiwan_plastic_chair.glb" if (stall_idx % 4 == 0) else "res://models/taiwan_metal_chair.glb"
			var ch: Node3D = _wrap_fitted_glb(ch_p, 0.82, false)
			if ch != null:
				ch.position = mpos + mr * 7.6 + Vector3(0.0, 0.0, 1.4)
				ch.rotation.y = -myaw + float(stall_idx % 3) * 0.5
				parent.add_child(ch)
		stall_idx += 1

	# 5. 平交路口旁設置台灣測速照相機（taiwan_speedcamera.glb）
	for cx_var in route.crossings:
		var cx: Dictionary = cx_var as Dictionary
		var cs_val: float = float(cx.get("s", 0.0))
		var cp_d: Dictionary = route.sample_world_transform(cs_val - 28.0, 0.0)
		var cpos_d: Vector3 = cp_d["pos"] as Vector3
		var cyaw_d: float = float(cp_d["yaw"])
		var cr_d: Vector3 = Vector3(cos(cyaw_d), 0.0, sin(cyaw_d))
		var cam_prop: Node3D = _wrap_fitted_glb("res://models/taiwan_speedcamera.glb", 3.2, false)
		if cam_prop != null:
			cam_prop.position = cpos_d - cr_d * 4.8
			cam_prop.rotation.y = -cyaw_d
			parent.add_child(cam_prop)

	# 6. 15 倍高密度台灣兩側街區建築（駁二段密集雙坡倉庫＋後方 3-5 層低矮鹽埕老街屋，C12 後左右兩側全滿）
	var bldg_pool: Array = [
		["res://models/yancheng_townhouse.glb", 11.5, 11.0],
		["res://models/taiwan_house_d.glb", 10.5, 13.0],
		["res://models/seven_eleven.glb", 4.2, 10.5],
		["res://models/peanut_candy_shop.glb", 7.5, 11.5],
		["res://models/old_brick_building.glb", 11.0, 12.0],
		["res://models/old_building_single.glb", 11.5, 12.0],
		["res://models/abandoned_building.glb", 11.0, 12.0],
		["res://models/taiwan_building_a.glb", 13.0, 13.0],
		["res://models/taiwan_building_b.glb", 13.5, 13.0],
		["res://models/taiwan_building_c.glb", 13.5, 13.0],
		["res://models/old_building_pack.glb", 12.5, 13.5],
		["res://models/old_concrete_pack.glb", 13.0, 13.5]
	]
	var b_idx: int = 0
	for ys in range(60, 1920, 12):
		var yp: Dictionary = route.sample_world_transform(float(ys), 0.0)
		var ypos: Vector3 = yp["pos"] as Vector3
		var yyaw: float = float(yp["yaw"])
		var yr: Vector3 = Vector3(cos(yyaw), 0.0, sin(yyaw))

		# 右側第一排緊密街屋／倉庫後方（退縮 26m 以上不穿模，駁二段壓低為 2-4 層，C12 後 3-5 層）
		var b_spec: Array = bldg_pool[b_idx % bldg_pool.size()] as Array
		var h_r1: float = minf(float(b_spec[1]), 11.0) if (ys >= 180 and ys < 1340) else float(b_spec[1])
		var yt_r: Node3D = _wrap_fitted_glb(str(b_spec[0]), h_r1, false, float(b_spec[2]))
		if yt_r != null:
			yt_r.position = ypos + yr * 38.0 if (ys >= 180 and ys < 1340) else (ypos + yr * 27.5)
			yt_r.rotation.y = -yyaw
			parent.add_child(yt_r)

		# 右側第二、三排縱深低矮街區（填滿空洞感，高度控制在 10-18m 維持台灣老城天際線）
		for r_row in range(2):
			var b_spec2: Array = bldg_pool[(b_idx + 2 + r_row * 3) % bldg_pool.size()] as Array
			var yt_r2: Node3D = _wrap_fitted_glb(str(b_spec2[0]), float(b_spec2[1]), false, float(b_spec2[2]))
			if yt_r2 != null:
				yt_r2.position = ypos + yr * (58.0 + float(r_row) * 24.0)
				yt_r2.rotation.y = -yyaw
				parent.add_child(yt_r2)

		# 離開臨港水岸後（s >= 760m），左側同樣配置三排緊密台灣透天與街屋
		if ys >= 760:
			for l_row in range(3):
				var b_spec_l: Array = bldg_pool[(b_idx + 1 + l_row * 4) % bldg_pool.size()] as Array
				var yt_l: Node3D = _wrap_fitted_glb(str(b_spec_l[0]), float(b_spec_l[1]), false, float(b_spec_l[2]))
				if yt_l != null:
					yt_l.position = ypos - yr * (28.5 + float(l_row) * 22.0)
					yt_l.rotation.y = -yyaw + PI
					parent.add_child(yt_l)
		b_idx += 1

	# 立體停車場與街角老商店
	var pk_p: Dictionary = route.sample_world_transform(1440.0, 0.0)
	var pk_glb: Node3D = _wrap_fitted_glb("res://models/parking_garage.glb", 13.5, false, 16.0)
	if pk_glb != null:
		var pky: float = float(pk_p["yaw"])
		var pkr: Vector3 = Vector3(cos(pky), 0.0, sin(pky))
		pk_glb.position = (pk_p["pos"] as Vector3) + pkr * 29.0
		pk_glb.rotation.y = -pky
		parent.add_child(pk_glb)

	for cg_s in [1380.0, 1620.0]:
		var cgp: Dictionary = route.sample_world_transform(cg_s, 0.0)
		var cgy: float = float(cgp["yaw"])
		var cgr: Vector3 = Vector3(cos(cgy), 0.0, sin(cgy))
		var cg_glb: Node3D = _wrap_fitted_glb("res://models/corner_grocer.glb", 10.5, false, 12.0)
		if cg_glb != null:
			cg_glb.position = (cgp["pos"] as Vector3) + cgr * 26.5
			cg_glb.rotation.y = -cgy
			parent.add_child(cg_glb)

	# 各輕軌站出口廣場配置 YouBike 微笑單車站（1.15m 真實單車高度，比人矮）
	for yb_s in [45.0, 610.0, 1180.0, 1915.0]:
		var ybp: Dictionary = route.sample_world_transform(yb_s, 0.0)
		var ypos_b: Vector3 = ybp["pos"] as Vector3
		var yyaw_b: float = float(ybp["yaw"])
		var yrv: Vector3 = Vector3(cos(yyaw_b), 0.0, sin(yyaw_b))
		var yb_glb: Node3D = _wrap_fitted_glb("res://models/youbike_station.glb", 1.15, false, 2.2)
		if yb_glb != null:
			yb_glb.position = ypos_b + yrv * 10.8
			yb_glb.rotation.y = -yyaw_b
			parent.add_child(yb_glb)

	# 馬路上動態行駛之賓利計程車（bentley_taxi.glb）與霹靂遊俠（knight_rider.glb）
	for b_i in range(3):
		var bt_glb: Node3D = _wrap_fitted_glb("res://models/bentley_taxi.glb", 1.55, true, 4.8)
		if bt_glb != null:
			parent.add_child(bt_glb)
			_moving_vehicles.append({"node": bt_glb, "s": 240.0 + float(b_i) * 580.0, "x_off": -6.0, "speed": 10.5})
	for kr_i in range(3):
		var kr_glb: Node3D = _wrap_fitted_glb("res://models/knight_rider.glb", 1.38, true, 4.9)
		if kr_glb != null:
			parent.add_child(kr_glb)
			_moving_vehicles.append({"node": kr_glb, "s": 160.0 + float(kr_i) * 620.0, "x_off": -6.0, "speed": 12.0})

	# 開闊視野配置：無敵鐵金剛、神威鋼彈、RX-0獨角獸佇立於港灣海中（大腿以上露出水面）；ν鋼彈（V鋼彈）站立於駁二開闊廣場前緣；蓋特1號佇立於軌道右側近景
	var giant_mechas: Array = [
		["mazinger_z.glb", 210.0, -48.0, -10.0, 22.0, 0.75],
		["rx-93_nu_gundam.glb", 330.0, 21.0, 0.0, 20.0, -0.25],
		["gf13-017njii_god_gundam.glb", 440.0, -52.0, -10.0, 22.0, 0.25],
		["rx-0_full_armor_unicorn_gundam.glb", 560.0, -34.0, -8.8, 22.0, 1.25],
		["getter_1.glb", 1640.0, 24.0, 0.0, 24.0, -0.35]
	]
	for gm_var in giant_mechas:
		var gm: Array = gm_var as Array
		var gmp: Dictionary = route.sample_world_transform(float(gm[1]), 0.0)
		var gmpos: Vector3 = gmp["pos"] as Vector3
		var gmyaw: float = float(gmp["yaw"])
		var gmr: Vector3 = Vector3(cos(gmyaw), 0.0, sin(gmyaw))
		var gm_node: Node3D = _wrap_fitted_glb("res://models/" + str(gm[0]), float(gm[4]), false, 38.0)
		if gm_node != null:
			gm_node.position = gmpos + gmr * float(gm[2]) + Vector3(0.0, float(gm[3]), 0.0)
			gm_node.rotation.y = -gmyaw + PI * float(gm[5])
			parent.add_child(gm_node)

	# 8. 對向股道動態會車輕軌（只保留與玩家相同的 CAF Urbos 3 實車模型，且全線僅 1 列車循環會車，1 分鐘內絕不同時出現兩台）
	_oncoming_trams.clear()
	var opp_tram: Node3D = _wrap_fitted_glb("res://models/kaohsiung_lrt_caf_urbos3.glb", 3.45, true)
	if opp_tram != null:
		parent.add_child(opp_tram)
		_oncoming_trams.append({"node": opp_tram, "s": 680.0, "speed": 8.0})

	# 9. 貨櫃咖啡與文創裝置
	for cs in [480.0, 520.0, 1020.0]:
		var cp: Dictionary = route.sample_world_transform(cs, 0.0)
		var cpos: Vector3 = (cp["pos"] as Vector3) + Vector3(13.5, 0.0, 0.0)
		_add_box(parent, cpos + Vector3(0.0, 1.6, 0.0), Vector3(5.2, 3.2, 12.0), container_blue)
		_add_box(parent, cpos + Vector3(1.5, 4.8, -2.0), Vector3(5.2, 3.2, 10.0), container_orange, 0.2)

	# 10. 哈瑪星鐵道文化園區：舊打狗驛＋蒸汽火車頭＋柴電機車頭＋藍皮客車廂＋台鐵 15G8000 敞車
	var tk_p: Dictionary = route.sample_world_transform(1880.0, 0.0)
	var tk_glb: Node3D = _instantiate_glb("res://models/old_takao_station.glb")
	if tk_glb != null:
		tk_glb.position = (tk_p["pos"] as Vector3) + Vector3(20.0, 0.0, 0.0)
		parent.add_child(tk_glb)

	var train_exhibits: Array = [
		["ct259_locomotive.glb", 1840.0, 11.0, 3.8],
		["dr_passenger_car.glb", 1862.0, 11.0, 3.8],
		["tra_15g8000_gondola.glb", 1886.0, 11.0, 2.8],
		["diesel_locomotive.glb", 1810.0, -14.0, 3.8],
		["dr_passenger_car.glb", 1832.0, -14.0, 3.8],
		["tra_15g8000_gondola.glb", 1854.0, -14.0, 2.8],
		["ct259_locomotive.glb", 1900.0, -19.0, 3.8],
		["diesel_locomotive.glb", 1765.0, 14.5, 3.8]
	]
	for ex_var in train_exhibits:
		var ex: Array = ex_var as Array
		var ep: Dictionary = route.sample_world_transform(float(ex[1]), 0.0)
		var epos: Vector3 = ep["pos"] as Vector3
		var eyaw: float = float(ep["yaw"])
		var er: Vector3 = Vector3(cos(eyaw), 0.0, sin(eyaw))
		var e_glb: Node3D = _wrap_fitted_glb("res://models/" + str(ex[0]), float(ex[3]), true)
		if e_glb != null:
			e_glb.position = epos + er * float(ex[2])
			e_glb.rotation.y = -eyaw
			parent.add_child(e_glb)

func _build_people(parent: Node3D, route) -> void:
	# 5 倍行人密度（~520 人）＋ 8 種立體角色類型：
	# 0:休閒背包客  1:單車騎士  2:親子遊客  3:西裝上班族  4:攝影鐵道迷  5:市集購物客  6:學生  7:散步長輩
	var skin: StandardMaterial3D = _make_mat(Color(0.86, 0.70, 0.58), 0.76)
	var hair_mats: Array = [
		_make_mat(Color(0.10, 0.09, 0.08), 0.85),
		_make_mat(Color(0.24, 0.16, 0.10), 0.85),
		_make_mat(Color(0.70, 0.72, 0.74), 0.85)
	]
	var shirts: Array = [
		_make_mat(Color(0.78, 0.26, 0.24), 0.80),
		_make_mat(Color(0.20, 0.46, 0.74), 0.80),
		_make_mat(Color(0.86, 0.68, 0.22), 0.80),
		_make_mat(Color(0.88, 0.90, 0.92), 0.80),
		_make_mat(Color(0.22, 0.58, 0.42), 0.80),
		_make_mat(Color(0.62, 0.34, 0.68), 0.80),
		_make_mat(Color(0.22, 0.24, 0.28), 0.80)
	]
	var pants_mats: Array = [
		_make_mat(Color(0.18, 0.22, 0.30), 0.88),
		_make_mat(Color(0.28, 0.25, 0.22), 0.88),
		_make_mat(Color(0.32, 0.36, 0.42), 0.88)
	]
	var shoe_mat: StandardMaterial3D = _make_mat(Color(0.14, 0.14, 0.16), 0.75)
	var bag_mat: StandardMaterial3D = _make_mat(Color(0.78, 0.48, 0.18), 0.72)
	var bike_mat: StandardMaterial3D = _make_mat(Color(0.18, 0.54, 0.76), 0.35, 0.65)
	var metal_mat: StandardMaterial3D = _make_mat(Color(0.24, 0.26, 0.28), 0.40, 0.75)

	# 共用 Mesh 資源以確保 520+ 位立體行人依然維持流暢幀率
	var leg_m: CylinderMesh = CylinderMesh.new(); leg_m.top_radius = 0.068; leg_m.bottom_radius = 0.068; leg_m.height = 0.80
	var shoe_m: BoxMesh = BoxMesh.new(); shoe_m.size = Vector3(0.11, 0.09, 0.20)
	var torso_m: BoxMesh = BoxMesh.new(); torso_m.size = Vector3(0.38, 0.56, 0.21)
	var arm_m: CylinderMesh = CylinderMesh.new(); arm_m.top_radius = 0.048; arm_m.bottom_radius = 0.048; arm_m.height = 0.48
	var neck_m: CylinderMesh = CylinderMesh.new(); neck_m.top_radius = 0.052; neck_m.bottom_radius = 0.052; neck_m.height = 0.10
	var head_m: SphereMesh = SphereMesh.new(); head_m.radius = 0.12; head_m.height = 0.24
	var hair_m_mesh: SphereMesh = SphereMesh.new(); hair_m_mesh.radius = 0.128; hair_m_mesh.height = 0.21
	var bag_m: BoxMesh = BoxMesh.new(); bag_m.size = Vector3(0.28, 0.36, 0.14)
	var wheel_m: CylinderMesh = CylinderMesh.new(); wheel_m.top_radius = 0.32; wheel_m.bottom_radius = 0.32; wheel_m.height = 0.06
	var frame_m: BoxMesh = BoxMesh.new(); frame_m.size = Vector3(0.06, 0.06, 1.05)

	var total_people: int = 520
	for i in range(total_people):
		var s_pos: float = 18.0 + (float(i) / float(total_people)) * (route.total_length_m - 40.0)
		var p: Dictionary = route.sample_world_transform(s_pos, 0.0)
		var pos: Vector3 = p["pos"] as Vector3
		var yaw: float = float(p["yaw"])
		var right_v: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))

		var side_sign: float = -1.0 if (i % 3 == 0) else 1.0
		var safe_x: float = (-12.8 - float(i % 6) * 0.65) if side_sign < 0.0 else (6.2 + float(i % 10) * 0.95)
		var role: int = i % 8

		var person: Node3D = Node3D.new()
		person.position = pos + right_v * safe_x
		person.rotation.y = -yaw + (0.0 if role == 1 else (PI * 0.5 if side_sign < 0.0 else -PI * 0.5) + float((i % 7) - 3) * 0.25)
		parent.add_child(person)

		var shirt_mat: Material = shirts[6] as Material if role == 3 else (shirts[3] as Material if role == 6 else (shirts[i % shirts.size()] as Material))
		var p_mat: Material = pants_mats[i % pants_mats.size()] as Material
		var h_mat: Material = hair_mats[2] as Material if role == 7 else (hair_mats[i % 2] as Material)

		_spawn_human(person, 1.0, leg_m, shoe_m, torso_m, arm_m, neck_m, head_m, hair_m_mesh, shirt_mat, p_mat, skin, h_mat, shoe_mat)

		if role == 0 or role == 6:
			# 背包客 / 學生：背上雙肩背包
			var bp: MeshInstance3D = MeshInstance3D.new()
			bp.mesh = bag_m; bp.material_override = bag_mat if role == 0 else p_mat
			bp.position = Vector3(0.0, 1.12, 0.16)
			person.add_child(bp)
		elif role == 1:
			# 單車騎士：加上車架與前後雙輪
			for wz in [-0.52, 0.52]:
				var wh: MeshInstance3D = MeshInstance3D.new()
				wh.mesh = wheel_m; wh.material_override = metal_mat
				wh.position = Vector3(0.0, 0.34, wz); wh.rotation.z = PI * 0.5
				person.add_child(wh)
			var fr: MeshInstance3D = MeshInstance3D.new()
			fr.mesh = frame_m; fr.material_override = bike_mat
			fr.position = Vector3(0.0, 0.62, 0.0)
			person.add_child(fr)
		elif role == 2:
			# 親子遊客：旁邊牽著一位小朋友
			var child: Node3D = Node3D.new()
			child.position = Vector3(0.46, 0.0, 0.05)
			person.add_child(child)
			_spawn_human(child, 0.64, leg_m, shoe_m, torso_m, arm_m, neck_m, head_m, hair_m_mesh, shirts[(i + 2) % shirts.size()] as Material, p_mat, skin, h_mat, shoe_mat)
		elif role == 4:
			# 攝影客/鐵道迷：舉起黑色相機
			var cam_b: MeshInstance3D = MeshInstance3D.new()
			cam_b.mesh = bag_m; cam_b.scale = Vector3(0.55, 0.35, 0.65); cam_b.material_override = metal_mat
			cam_b.position = Vector3(0.0, 1.46, -0.22)
			person.add_child(cam_b)
		elif role == 5:
			# 市集購物客：手提購物袋
			var tote: MeshInstance3D = MeshInstance3D.new()
			tote.mesh = bag_m; tote.scale = Vector3(0.6, 0.8, 0.8); tote.material_override = bag_mat
			tote.position = Vector3(0.28, 0.62, 0.0)
			person.add_child(tote)
		elif role == 7:
			# 散步長輩：拄拐杖
			var cane: MeshInstance3D = MeshInstance3D.new()
			cane.mesh = arm_m; cane.scale = Vector3(0.5, 1.75, 0.5); cane.material_override = bag_mat
			cane.position = Vector3(0.28, 0.44, -0.10)
			person.add_child(cane)

func _spawn_human(root: Node3D, sc: float, leg_m: Mesh, shoe_m: Mesh, torso_m: Mesh, arm_m: Mesh, neck_m: Mesh, head_m: Mesh, hair_m: Mesh, shirt: Material, pants: Material, skin: Material, hair: Material, shoe: Material) -> void:
	root.scale = Vector3(sc, sc, sc)
	for lx in [-0.10, 0.10]:
		var lg: MeshInstance3D = MeshInstance3D.new()
		lg.mesh = leg_m; lg.material_override = pants; lg.position = Vector3(lx, 0.42, 0.0)
		root.add_child(lg)
		var sh: MeshInstance3D = MeshInstance3D.new()
		sh.mesh = shoe_m; sh.material_override = shoe; sh.position = Vector3(lx, 0.05, 0.04)
		root.add_child(sh)
	var trs: MeshInstance3D = MeshInstance3D.new()
	trs.mesh = torso_m; trs.material_override = shirt; trs.position = Vector3(0.0, 1.10, 0.0)
	root.add_child(trs)
	for ax in [-0.25, 0.25]:
		var arm: MeshInstance3D = MeshInstance3D.new()
		arm.mesh = arm_m; arm.material_override = shirt; arm.position = Vector3(ax, 1.08, 0.0)
		arm.rotation.z = 0.12 if ax < 0.0 else -0.12
		root.add_child(arm)
	var nk: MeshInstance3D = MeshInstance3D.new()
	nk.mesh = neck_m; nk.material_override = skin; nk.position = Vector3(0.0, 1.42, 0.0)
	root.add_child(nk)
	var hd: MeshInstance3D = MeshInstance3D.new()
	hd.mesh = head_m; hd.material_override = skin; hd.position = Vector3(0.0, 1.56, 0.0)
	root.add_child(hd)
	var hr: MeshInstance3D = MeshInstance3D.new()
	hr.mesh = hair_m; hr.material_override = hair; hr.position = Vector3(0.0, 1.60, -0.02)
	root.add_child(hr)
