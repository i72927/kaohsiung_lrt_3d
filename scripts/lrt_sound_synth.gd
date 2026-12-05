extends Node

# 高雄輕軌 3D 寫實多層次合成音訊引擎：
# 1. 六樂器輕快配樂（木吉他、平台鋼琴、弦樂襯底、電貝斯、爵士鼓、鐵琴），支援選單與駕駛雙模式＋真人廣播自動閃避
# 2. 參考北捷 C381 型 IGBT-VVVF ＋ 磨軌加速音（非同步載波 -> 階梯磁通換檔 -> 磨軌共振 -> 高速齒輪鳴音）
# 3. 參考經典鐵軌行駛韻律「丁丁—丁丁」雙軸敲擊聲（枕木悶震＋鋼軌接縫清脆泛音）
# 4. 參考高雄輕軌實車機械鈴鐺喇叭（短按連敲「叮叮」、長按急促連續「叮叮叮叮」）
# 5. 內建四站真人神經網路女聲國語廣播（audio/ann_c11~c14.ogg）

var _motor_player: AudioStreamPlayer
var _motor_playback: AudioStreamGeneratorPlayback
var _bgm_player: AudioStreamPlayer
var _bgm_playback: AudioStreamGeneratorPlayback
var _sfx_player: AudioStreamPlayer
var _sfx_playback: AudioStreamGeneratorPlayback
var _ann_player: AudioStreamPlayer
var _ann_streams: Dictionary = {}
var _real_rail_player: AudioStreamPlayer
var _real_vvvf_player: AudioStreamPlayer
var _real_bell_player: AudioStreamPlayer
var _real_bgm_player: AudioStreamPlayer
var _real_click_player: AudioStreamPlayer
var _has_real_click: bool = false
var _has_real_bgm: bool = false
var _has_real_rail: bool = false
var _has_real_vvvf: bool = false
var _vvvf_vol_db: float = -28.0
var _has_real_bell: bool = false

var _sample_rate: float = 22050.0
var _speed_kmh: float = 0.0
var _notch: int = 0
var _curvature: float = 0.0
var muted: bool = false
var bgm_enabled: bool = true
var bgm_mode: String = "menu"

var _vvvf_phase: float = 0.0
var _vvvf_harm_phase: float = 0.0
var _vvvf_sub_phase: float = 0.0
var _vvvf_carrier_phase: float = 0.0
var _gear_phase: float = 0.0
var _grind_phase: float = 0.0
var _flange_phase: float = 0.0
var _rumble_lp: float = 0.0

var _last_joint_bucket: int = 0
var _clack_a: float = 0.0
var _clack_b: float = 0.0
var _clack_delay: float = 0.0
var _clack_c_delay: float = 0.0
var _clack_d_delay: float = 0.0
var _clack_thud_phase: float = 0.0
var _clack_ring_phase: float = 0.0
var _clack_metal2_phase: float = 0.0
var _clack_metal3_phase: float = 0.0
var _clack_strike: float = 0.0

var _bgm_step_timer: float = 0.0
var _bgm_step: int = 0
var _bgm_duck_timer: float = 0.0
var _voices: Array = []

# 輕軌機械鈴鐺喇叭狀態
var _horn_active: bool = false
var _horn_burst_count: int = 0
var _horn_repeat_timer: float = 0.0
var _tram_bell_env: float = 0.0
var _tram_bell_p1: float = 0.0
var _tram_bell_p2: float = 0.0
var _tram_bell_p3: float = 0.0
var _tram_bell_p4: float = 0.0

var _click_timer: float = 0.0
var _chime_notes: Array = []
var _chime_timer: float = 0.0
var _chime_phase: float = 0.0
var _chime_freq: float = 0.0
var _tts_zh_voice: String = ""

var _web_audio_unlocked: bool = false

func _ready() -> void:
	if not OS.has_feature("web"):
		var lim: AudioEffectLimiter = AudioEffectLimiter.new()
		lim.ceiling_db = -1.2
		lim.threshold_db = -3.0
		AudioServer.add_bus_effect(0, lim)
	if not OS.has_feature("web"):
		_motor_player = _make_player(-8.8)
		_bgm_player = _make_player(-4.5)
		_sfx_player = _make_player(-7.3)
		_motor_playback = _motor_player.get_stream_playback() as AudioStreamGeneratorPlayback
		_bgm_playback = _bgm_player.get_stream_playback() as AudioStreamGeneratorPlayback
		_sfx_playback = _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if not OS.has_feature("web"):
		_init_tts()

	_ann_player = AudioStreamPlayer.new()
	_ann_player.volume_db = -5.5
	add_child(_ann_player)
	for code_k in ["C11", "C12", "C13", "C14"]:
		var res_p: String = "res://audio/ann_%s.ogg" % code_k.to_lower()
		if ResourceLoader.exists(res_p):
			var strm: Resource = load(res_p)
			if strm is AudioStream:
				_ann_streams[code_k] = strm
		if not _ann_streams.has(code_k):
			var abs_p: String = ProjectSettings.globalize_path(res_p)
			if FileAccess.file_exists(abs_p):
				_ann_streams[code_k] = AudioStreamOggVorbis.load_from_file(abs_p)

	var s_rail: AudioStream = _load_audio_any("rail_clack")
	if s_rail != null:
		if s_rail is AudioStreamOggVorbis:
			(s_rail as AudioStreamOggVorbis).loop = true
		_real_rail_player = AudioStreamPlayer.new()
		_real_rail_player.stream = s_rail
		add_child(_real_rail_player)
		_has_real_rail = true

	var s_vvvf: AudioStream = _load_audio_any("vvvf_accel")
	if s_vvvf != null:
		if s_vvvf is AudioStreamOggVorbis:
			(s_vvvf as AudioStreamOggVorbis).loop = true
		_real_vvvf_player = AudioStreamPlayer.new()
		_real_vvvf_player.stream = s_vvvf
		add_child(_real_vvvf_player)
		_has_real_vvvf = true

	var s_bell: AudioStream = _load_audio_any("tram_bell")
	if s_bell != null:
		_real_bell_player = AudioStreamPlayer.new()
		_real_bell_player.stream = s_bell
		_real_bell_player.volume_db = -6.0
		add_child(_real_bell_player)
		_has_real_bell = true

	var s_bgm: AudioStream = _load_audio_any("bgm_main")
	if s_bgm != null:
		if s_bgm is AudioStreamOggVorbis:
			(s_bgm as AudioStreamOggVorbis).loop = true
		_real_bgm_player = AudioStreamPlayer.new()
		_real_bgm_player.stream = s_bgm
		_real_bgm_player.volume_db = -2.5
		add_child(_real_bgm_player)
		_has_real_bgm = true
		if not OS.has_feature("web"):
			_real_bgm_player.play()

	var s_clk: AudioStream = _load_audio_any("notch_click")
	if s_clk != null:
		_real_click_player = AudioStreamPlayer.new()
		_real_click_player.stream = s_clk
		_real_click_player.volume_db = -6.0
		add_child(_real_click_player)
		_has_real_click = true


func _load_audio_any(base_name: String) -> AudioStream:
	for ext in ["ogg", "wav", "mp3"]:
		var res_p: String = "res://audio/%s.%s" % [base_name, ext]
		if ResourceLoader.exists(res_p):
			var strm: Resource = load(res_p)
			if strm is AudioStream:
				return strm as AudioStream
		var abs_p: String = ProjectSettings.globalize_path(res_p)
		if FileAccess.file_exists(abs_p):
			if ext == "ogg":
				return AudioStreamOggVorbis.load_from_file(abs_p)
			elif ext == "mp3":
				var mp3: AudioStreamMP3 = AudioStreamMP3.new()
				mp3.data = FileAccess.get_file_as_bytes(abs_p)
				return mp3
	return null

func _make_player(vol_db: float) -> AudioStreamPlayer:
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = _sample_rate
	gen.buffer_length = 0.14
	p.stream = gen
	p.volume_db = vol_db
	p.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(p)
	p.play()
	return p

func _init_tts() -> void:
	var voices: PackedStringArray = DisplayServer.tts_get_voices_for_language("zh-TW")
	if voices.is_empty():
		voices = DisplayServer.tts_get_voices_for_language("zh")
	if not voices.is_empty():
		_tts_zh_voice = voices[0]

func unlock_web_audio() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("window.__klrtUnlockAudio && window.__klrtUnlockAudio()")
	if not _web_audio_unlocked:
		_web_audio_unlocked = true
		if _has_real_bgm and _real_bgm_player != null and bgm_enabled and not muted:
			_real_bgm_player.stop()
			_real_bgm_player.play()

func set_bgm_mode(mode: String) -> void:
	bgm_mode = mode
	_bgm_step = 0
	_bgm_step_timer = 0.0

func update_train_audio(kmh: float, current_notch: int, s_meters: float, curve: float) -> void:
	_speed_kmh = maxf(kmh, 0.0)
	_notch = current_notch
	_curvature = absf(curve)
	if _speed_kmh > 1.6:
		var bucket: int = floori(s_meters / 15.0)
		if bucket != _last_joint_bucket:
			_last_joint_bucket = bucket
			var spd_mps: float = maxf(_speed_kmh / 3.6, 1.2)
			# 第一轉向架前軸敲擊（丁）-> 短間隔後軸敲擊（丁）-> 車身軸距後第二轉向架雙連敲（丁丁）
			_clack_a = clampf(_speed_kmh / 26.0, 0.48, 1.0)
			_clack_strike = clampf(_speed_kmh / 24.0, 0.56, 1.0)
			_clack_thud_phase = 0.0
			_clack_ring_phase = 0.0
			_clack_delay = clampf(1.8 / spd_mps, 0.06, 0.28)
			_clack_c_delay = clampf(6.8 / spd_mps, 0.22, 0.90)
			_clack_d_delay = clampf(8.6 / spd_mps, 0.28, 1.15)

func play_notch_click() -> void:
	if _has_real_click and _real_click_player != null:
		_real_click_player.stop()
		_real_click_player.play()
		return
	_click_timer = 0.024

func _strike_tram_bell(strength: float = 1.0) -> void:
	_tram_bell_env = strength
	_tram_bell_p1 = 0.0
	_tram_bell_p2 = 0.0
	_tram_bell_p3 = 0.0
	_tram_bell_p4 = 0.0

func play_ding_bell() -> void:
	if _has_real_bell and _real_bell_player != null:
		_real_bell_player.stop()
		_real_bell_player.play()
		return
	# 若尚未放入真實 tram_bell.ogg，則使用合成機械鈴鐺
	_horn_burst_count = 1
	_horn_repeat_timer = 0.13
	_strike_tram_bell(1.0)

func set_air_horn(active: bool) -> void:
	if active and not _horn_active:
		_horn_repeat_timer = 0.115
		_strike_tram_bell(1.0)
	_horn_active = active

func play_arrival_chime() -> void:
	_chime_notes = [523.25, 659.25, 783.99, 1046.5]
	_chime_timer = 0.0

func play_door_beep() -> void:
	_chime_notes = [880.0, 0.0, 880.0]
	_chime_timer = 0.0

func play_depart_ready_bell() -> void:
	_chime_notes = [987.77, 1318.51]
	_chime_timer = 0.0

func speak_mandarin_announcement(name_zh: String) -> void:
	_bgm_duck_timer = 7.5
	play_arrival_chime()
	if muted:
		return
	var key: String = "C11"
	if name_zh.contains("大義"):
		key = "C12"
	elif name_zh.contains("蓬萊"):
		key = "C13"
	elif name_zh.contains("哈瑪星"):
		key = "C14"
	if _ann_player != null and _ann_streams.has(key):
		_ann_player.stop()
		_ann_player.stream = _ann_streams[key] as AudioStream
		_ann_player.play()
		return
	DisplayServer.tts_stop()
	var msg: String = "各位旅客您好，下一站，%s。" % name_zh
	if _tts_zh_voice != "":
		DisplayServer.tts_speak(msg, _tts_zh_voice, 80, 1.0, 1.02, 1, false)

func _process(delta: float) -> void:
	if _clack_delay > 0.0:
		_clack_delay -= delta
		if _clack_delay <= 0.0:
			_clack_b = clampf(_speed_kmh / 26.0, 0.44, 0.96)
			_clack_strike = clampf(_speed_kmh / 26.0, 0.50, 0.96)
	if _clack_c_delay > 0.0:
		_clack_c_delay -= delta
		if _clack_c_delay <= 0.0:
			_clack_a = clampf(_speed_kmh / 28.0, 0.40, 0.92)
			_clack_strike = clampf(_speed_kmh / 28.0, 0.46, 0.90)
	if _clack_d_delay > 0.0:
		_clack_d_delay -= delta
		if _clack_d_delay <= 0.0:
			_clack_b = clampf(_speed_kmh / 28.0, 0.38, 0.88)
			_clack_strike = clampf(_speed_kmh / 30.0, 0.42, 0.86)

	if _horn_active or _horn_burst_count > 0:
		_horn_repeat_timer -= delta
		if _horn_repeat_timer <= 0.0:
			_strike_tram_bell(0.95)
			_horn_repeat_timer = 0.115
			if not _horn_active and _horn_burst_count > 0:
				_horn_burst_count -= 1

	if _bgm_duck_timer > 0.0:
		_bgm_duck_timer = maxf(_bgm_duck_timer - delta, 0.0)

	if _has_real_rail and _real_rail_player != null:
		if _speed_kmh > 2.0 and not muted:
			_real_rail_player.pitch_scale = clampf(_speed_kmh / 28.0, 0.55, 1.55)
			_real_rail_player.volume_db = lerpf(-20.8, -6.3, clampf(_speed_kmh / 35.0, 0.0, 1.0))
			if not _real_rail_player.playing:
				_real_rail_player.play()
		elif _real_rail_player.playing:
			_real_rail_player.stop()

	if _has_real_vvvf and _real_vvvf_player != null:
		var active_drive: bool = (_notch > 0 or (_notch < 0 and _speed_kmh > 2.0)) and not muted
		var spd_norm: float = clampf(_speed_kmh / 38.0, 0.0, 1.0)
		var notch_boost: float = clampf(float(absi(_notch)) / 4.0, 0.25, 1.0)
		# 用音量「由小到大」平滑表現加速感（-24 dB 起步緩緩推升至 +1.5 dB）
		var target_db: float = lerpf(-26.8, -5.8, clampf(spd_norm * 0.75 + notch_boost * 0.25, 0.0, 1.0)) if active_drive else -38.0
		_vvvf_vol_db = lerpf(_vvvf_vol_db, target_db, clampf(delta * (3.2 if active_drive else 4.5), 0.0, 1.0))
		_real_vvvf_player.volume_db = _vvvf_vol_db
		_real_vvvf_player.pitch_scale = clampf(0.92 + spd_norm * 0.24, 0.92, 1.18)
		if active_drive or _vvvf_vol_db > -33.0:
			if not _real_vvvf_player.playing:
				_real_vvvf_player.play()
		elif _real_vvvf_player.playing:
			_real_vvvf_player.stop()

	if _has_real_bgm and _real_bgm_player != null:
		if bgm_enabled and not muted and (not OS.has_feature("web") or _web_audio_unlocked):
			var target_bgm_db: float = -8.5 if _bgm_duck_timer > 0.0 else (-2.0 if bgm_mode == "drive" else -4.5)
			_real_bgm_player.volume_db = lerpf(_real_bgm_player.volume_db, target_bgm_db, clampf(delta * 5.0, 0.0, 1.0))
			if not _real_bgm_player.playing:
				_real_bgm_player.play()
		elif _real_bgm_player.playing:
			_real_bgm_player.stop()
	if not _has_real_bgm:
		_step_bgm_sequencer(delta)
	if not OS.has_feature("web"):
		_fill_motor_and_rail_buffer()
		_fill_bgm_buffer()
		_fill_sfx_buffer()

func _midi_to_hz(m: int) -> float:
	return 440.0 * pow(2.0, float(m - 69) / 12.0)

func _spawn_voice(vtype: String, freq: float, decay_rate: float, vol: float) -> void:
	if _voices.size() >= 24:
		_voices.pop_front()
	_voices.append({
		"type": vtype,
		"freq": freq,
		"env": 1.0,
		"decay": decay_rate,
		"vol": vol,
		"phase": 0.0,
		"phase2": 0.0
	})

func _step_bgm_sequencer(delta: float) -> void:
	if _has_real_bgm or not bgm_enabled or muted:
		return
	var step_dur: float = 0.23 if bgm_mode == "drive" else 0.30
	_bgm_step_timer += delta
	if _bgm_step_timer < step_dur:
		return
	_bgm_step_timer -= step_dur

	var prog: Array = [
		{"bass": 48, "gtr": [60, 64, 67, 71, 67, 64, 72, 67], "pad": [60, 64, 67]},
		{"bass": 45, "gtr": [57, 60, 64, 67, 64, 60, 69, 64], "pad": [57, 60, 64]},
		{"bass": 41, "gtr": [53, 57, 60, 64, 60, 57, 65, 60], "pad": [53, 57, 60]},
		{"bass": 43, "gtr": [55, 59, 62, 65, 62, 59, 67, 62], "pad": [55, 59, 62]}
	]
	var mel_drive: Array = [
		76, 79, -1, 83, 81, -1, 79, 76,
		72, 74, 76, -1, 79, 76, 74, -1,
		77, 81, -1, 84, 83, -1, 81, 77,
		79, 76, 74, -1, 72, -1, 74, 76
	]
	var bar: int = (_bgm_step / 8) % prog.size()
	var beat8: int = _bgm_step % 8
	var ch: Dictionary = prog[bar] as Dictionary
	var gtr_notes: Array = ch["gtr"] as Array
	var pad_notes: Array = ch["pad"] as Array

	_spawn_voice("guitar", _midi_to_hz(int(gtr_notes[beat8])), 4.6, 0.14)
	if beat8 % 2 == 0:
		var m_note: int = int(mel_drive[_bgm_step % mel_drive.size()])
		if m_note > 0:
			_spawn_voice("piano", _midi_to_hz(m_note), 3.1, 0.18)
			if beat8 == 0 or beat8 == 4:
				_spawn_voice("glock", _midi_to_hz(m_note + 12), 5.8, 0.08)

	if beat8 == 0:
		for pm in pad_notes:
			_spawn_voice("strings", _midi_to_hz(int(pm)), 0.8, 0.06)
	if beat8 == 0 or beat8 == 3 or beat8 == 6:
		_spawn_voice("bass", _midi_to_hz(int(ch["bass"])), 3.6, 0.16)
	if bgm_mode == "drive":
		if beat8 == 0 or beat8 == 4:
			_spawn_voice("kick", 66.0, 12.0, 0.15)
		elif beat8 == 2 or beat8 == 6:
			_spawn_voice("snare", 220.0, 18.0, 0.10)
		_spawn_voice("hat", 5400.0, 40.0, 0.04)

	_bgm_step += 1

func _fill_bgm_buffer() -> void:
	if _bgm_playback == null:
		return
	var frames: int = _bgm_playback.get_frames_available()
	var dt: float = 1.0 / _sample_rate
	if _has_real_bgm or not bgm_enabled or muted:
		for i in range(frames):
			_bgm_playback.push_frame(Vector2.ZERO)
		return

	var duck: float = 0.24 if _bgm_duck_timer > 0.0 else 1.0
	for i in range(frames):
		var out: float = 0.0
		var k: int = _voices.size() - 1
		while k >= 0:
			var v: Dictionary = _voices[k] as Dictionary
			var env: float = float(v["env"])
			var freq: float = float(v["freq"])
			var p1: float = float(v["phase"])
			var p2: float = float(v["phase2"])
			var vtype: String = str(v["type"])
			var s: float = 0.0

			if vtype == "guitar":
				s = sin(p1 * TAU) * 0.65 + sin(p2 * TAU) * 0.25 + sin(p1 * TAU * 3.0) * 0.10
			elif vtype == "piano":
				s = sin(p1 * TAU) * 0.72 + sin(p2 * TAU) * 0.22 + sin(p1 * TAU * 4.0) * 0.06
			elif vtype == "strings":
				s = sin(p1 * TAU) * 0.6 + sin((p1 * 1.004) * TAU) * 0.4
			elif vtype == "bass":
				s = sin(p1 * TAU) * 0.8 + sin(p2 * TAU) * 0.2
			elif vtype == "glock":
				s = sin(p1 * TAU) * 0.8 + sin((p1 * 2.75) * TAU) * 0.2
			elif vtype == "kick":
				var kf: float = freq * (0.4 + 0.6 * env)
				s = sin(p1 * TAU)
				v["phase"] = fmod(p1 + kf * dt, 1.0)
			elif vtype == "snare":
				s = (randf() * 2.0 - 1.0) * 0.7 + sin(p1 * TAU) * 0.3
			elif vtype == "hat":
				s = (randf() * 2.0 - 1.0)

			if vtype != "kick":
				v["phase"] = fmod(p1 + freq * dt, 1.0)
				v["phase2"] = fmod(p2 + freq * 2.0 * dt, 1.0)

			out += s * env * float(v["vol"])
			env -= float(v["decay"]) * dt
			if env <= 0.005:
				_voices.remove_at(k)
			else:
				v["env"] = env
			k -= 1

		out = clampf(out * duck, -0.70, 0.70)
		_bgm_playback.push_frame(Vector2(out, out))

func _fill_motor_and_rail_buffer() -> void:
	if _motor_playback == null:
		return
	var frames: int = _motor_playback.get_frames_available()
	var dt: float = 1.0 / _sample_rate
	if muted:
		for i in range(frames):
			_motor_playback.push_frame(Vector2.ZERO)
		return

	var spd_ratio: float = clampf(_speed_kmh / 45.0, 0.0, 1.0)
	var traction: float = 0.0
	var is_braking: bool = false
	if _notch > 0:
		traction = 0.34 + float(_notch) * 0.16
	elif _notch < 0 and _speed_kmh > 2.5:
		traction = 0.24 + float(absi(_notch)) * 0.10
		is_braking = true

	# 參考北捷 C381 型 IGBT-VVVF + 磨軌加速音：
	# 1) 0~8 km/h 起步純淨非同步載波 (1040 Hz) + 低頻磁勵
	# 2) 8~24 km/h 明顯階梯磁通換檔 + 磨軌共振頻段 (480~720 Hz 金屬磨擦諧波)
	# 3) 24~50 km/h 同步高頻鳴音 + 牽引齒輪箱轟鳴
	var vvvf_freq: float = 140.0 + _speed_kmh * 15.0
	var carrier_freq: float = 1040.0 + _speed_kmh * 14.0
	var grind_freq: float = 480.0 + _speed_kmh * 9.5
	var grind_mix: float = 0.0
	var harm_mix: float = 0.30

	if _speed_kmh < 8.0:
		vvvf_freq = 138.0 + _speed_kmh * 9.0
		carrier_freq = 1040.0 + _speed_kmh * 18.0
		grind_mix = clampf(_speed_kmh / 8.0, 0.0, 1.0) * 0.14
	elif _speed_kmh < 24.0:
		var step_band: float = floorf((_speed_kmh - 8.0) / 4.0) * 46.0
		vvvf_freq = 215.0 + step_band + (_speed_kmh - 8.0) * 12.0
		carrier_freq = 1220.0 - (_speed_kmh - 8.0) * 12.0
		grind_mix = 0.24
		harm_mix = 0.42
	else:
		vvvf_freq = 415.0 + (_speed_kmh - 24.0) * 16.5
		carrier_freq = 980.0 + (_speed_kmh - 24.0) * 8.0
		grind_mix = 0.18
		harm_mix = 0.26

	if is_braking:
		vvvf_freq *= 0.90
		carrier_freq *= 1.06

	var gear_freq: float = 105.0 + _speed_kmh * 20.5
	var flange_amp: float = clampf((_curvature - 0.14) * 2.2 * spd_ratio, 0.0, 0.14)

	for i in range(frames):
		var out: float = 0.0
		if not _has_real_vvvf and traction > 0.01 and (_speed_kmh > 0.15 or _notch > 0):
			var v1: float = sin(_vvvf_phase * TAU)
			var v2: float = sin(_vvvf_harm_phase * TAU)
			var v3: float = sin(_vvvf_sub_phase * TAU)
			var vc: float = sin(_vvvf_carrier_phase * TAU) * (0.24 if _speed_kmh < 20.0 else 0.12)
			var vgear: float = sin(_gear_phase * TAU) * (0.16 * spd_ratio)
			var vgrind: float = (sin(_grind_phase * TAU) * 0.6 + sin(_grind_phase * TAU * 1.48) * 0.4) * grind_mix
			out += (v1 * 0.44 + v2 * harm_mix + v3 * 0.14 + vc + vgear + vgrind) * traction * 0.28
			_vvvf_phase = fmod(_vvvf_phase + vvvf_freq * dt, 1.0)
			_vvvf_harm_phase = fmod(_vvvf_harm_phase + vvvf_freq * 2.0 * dt, 1.0)
			_vvvf_sub_phase = fmod(_vvvf_sub_phase + vvvf_freq * 3.0 * dt, 1.0)
			_vvvf_carrier_phase = fmod(_vvvf_carrier_phase + carrier_freq * dt, 1.0)
			_gear_phase = fmod(_gear_phase + gear_freq * dt, 1.0)
			_grind_phase = fmod(_grind_phase + grind_freq * dt, 1.0)

		if _speed_kmh > 0.5:
			var w: float = randf() * 2.0 - 1.0
			_rumble_lp = _rumble_lp * 0.87 + w * 0.13
			out += _rumble_lp * spd_ratio * 0.40

		# 參考傳統火車行駛韻律：溫潤卻清楚的「丁丁—丁丁」枕木重擊＋鋼軌金屬敲擊聲
		if not _has_real_rail and (_clack_a > 0.004 or _clack_b > 0.004 or _clack_strike > 0.004):
			var c_env: float = maxf(_clack_a, _clack_b)
			var thud: float = sin(_clack_thud_phase * TAU) * 0.42 * c_env
			var iron1: float = sin(_clack_ring_phase * TAU) * 0.68
			var iron2: float = sin(_clack_metal2_phase * TAU) * 0.52
			var iron3: float = sin(_clack_metal3_phase * TAU) * 0.34
			var impact_snap: float = (randf() * 2.0 - 1.0) * 0.28 * _clack_strike
			var clang: float = (iron1 + iron2 + iron3) * _clack_strike * 0.90
			out = out * (1.0 - clampf(_clack_strike * 0.40, 0.0, 0.40)) + (thud + clang + impact_snap) * 1.12
			_clack_thud_phase = fmod(_clack_thud_phase + (104.0 + c_env * 40.0) * dt, 1.0)
			_clack_ring_phase = fmod(_clack_ring_phase + 1850.0 * dt, 1.0)
			_clack_metal2_phase = fmod(_clack_metal2_phase + 3120.0 * dt, 1.0)
			_clack_metal3_phase = fmod(_clack_metal3_phase + 4780.0 * dt, 1.0)
			_clack_a *= 0.9946
			_clack_b *= 0.9946
			_clack_strike *= 0.9932

		if flange_amp > 0.01:
			out += sin(_flange_phase * TAU) * flange_amp * 0.32
			_flange_phase = fmod(_flange_phase + 1740.0 * dt, 1.0)

		out = clampf(out, -0.90, 0.90)
		_motor_playback.push_frame(Vector2(out, out))

func _fill_sfx_buffer() -> void:
	if _sfx_playback == null:
		return
	var frames: int = _sfx_playback.get_frames_available()
	var dt: float = 1.0 / _sample_rate
	if muted:
		for i in range(frames):
			_sfx_playback.push_frame(Vector2.ZERO)
		return

	for i in range(frames):
		var out: float = 0.0
		# 高雄輕軌機械鈴鐺喇叭（清脆銅鈴敲擊泛音 1460 / 2920 / 4390 / 5840 Hz）
		if _tram_bell_env > 0.004:
			var b1: float = sin(_tram_bell_p1 * TAU) * 0.48
			var b2: float = sin(_tram_bell_p2 * TAU) * 0.30
			var b3: float = sin(_tram_bell_p3 * TAU) * 0.18
			var b4: float = sin(_tram_bell_p4 * TAU) * 0.10
			out += (b1 + b2 + b3 + b4) * _tram_bell_env * 0.72
			_tram_bell_p1 = fmod(_tram_bell_p1 + 1460.0 * dt, 1.0)
			_tram_bell_p2 = fmod(_tram_bell_p2 + 2920.0 * dt, 1.0)
			_tram_bell_p3 = fmod(_tram_bell_p3 + 4390.0 * dt, 1.0)
			_tram_bell_p4 = fmod(_tram_bell_p4 + 5840.0 * dt, 1.0)
			_tram_bell_env *= 0.9974

		if _click_timer > 0.0:
			_click_timer -= dt
			out += (randf() * 2.0 - 1.0) * 0.25

		if not _chime_notes.is_empty():
			if _chime_timer <= 0.0:
				_chime_freq = float(_chime_notes.pop_front())
				_chime_timer = 0.14
			_chime_timer -= dt
			if _chime_freq > 1.0:
				out += sin(_chime_phase * TAU) * (_chime_timer / 0.14) * 0.28
				_chime_phase = fmod(_chime_phase + _chime_freq * dt, 1.0)

		out = clampf(out, -0.90, 0.90)
		_sfx_playback.push_frame(Vector2(out, out))
