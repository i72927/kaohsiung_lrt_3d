extends Node3D

const RouteDataScript = preload("res://scripts/lrt_route_data.gd")

@onready var world_builder = $WorldBuilder
@onready var physics = $TrainPhysics
@onready var sound = $SoundSynth
@onready var hud = $HUDLayer/LrtHud3D

var _route = RouteDataScript.new()
var _cam_mode: int = 0
var _headlight_on: bool = false

func _ready() -> void:
	_route.load_from_file("res://data/route_c10_c14.json")
	world_builder.build_world(_route)
	world_builder.update_tram_pose(_route, 0.0)
	world_builder.apply_weather_and_livery("dusk", "urbos", false)

	hud.bind(physics, sound, world_builder)
	hud.session_started.connect(_on_session_started)
	hud.context_pressed.connect(_on_context_pressed)
	hud.camera_toggled.connect(_on_camera_toggled)
	hud.menu_requested.connect(_on_menu_requested)

	physics.announcement_triggered.connect(func(_c: String, n: String): sound.speak_mandarin_announcement(n))
	physics.door_state_changed.connect(func(_o: bool): sound.play_door_beep())
	physics.depart_ready_triggered.connect(sound.play_depart_ready_bell)
	sound.set_bgm_mode("menu")

func _on_session_started(train_type: String, weather: String) -> void:
	_headlight_on = (weather == "night" or weather == "rain")
	world_builder.apply_weather_and_livery(weather, train_type, _headlight_on)
	world_builder.set_camera_mode(_cam_mode)
	physics.start_session(_route, train_type, weather)
	sound.set_bgm_mode("drive")
	sound.speak_mandarin_announcement("真愛碼頭")

func _on_context_pressed() -> void:
	if physics.ready_to_depart:
		physics.confirm_depart()
	elif hud.selected_weather == "rain":
		world_builder.toggle_wiper()
		sound.play_notch_click()
	else:
		_headlight_on = not _headlight_on
		world_builder.apply_weather_and_livery(hud.selected_weather, hud.selected_train, _headlight_on)
		sound.play_notch_click()

func _on_camera_toggled() -> void:
	_cam_mode = (_cam_mode + 1) % 3
	world_builder.set_camera_mode(_cam_mode)
	sound.play_notch_click()

func _on_menu_requested() -> void:
	physics.active_session = false
	sound.set_bgm_mode("menu")

func _physics_process(delta: float) -> void:
	physics.step_physics(delta)
	var curve: float = _route.get_curvature_at(physics.s_meters)
	if physics.active_session:
		world_builder.update_tram_pose(_route, physics.s_meters)
		sound.update_train_audio(physics.get_speed_kmh(), physics.notch, physics.s_meters, curve)
	else:
		sound.update_train_audio(0.0, 0, physics.s_meters, 0.0)
