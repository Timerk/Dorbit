class_name FeedbackAudio
extends Node
## Original synthesized cues. This node is never created by a dedicated server.

const SETTINGS := "user://audio.cfg"
var master: float = 0.7
var effects: float = 0.7
var muted: bool = false
var save_failed: bool = false
var voices: Array[AudioStreamPlayer] = []
var clips: Dictionary[String, AudioStreamWAV] = {}
var last_played: Dictionary[String, int] = {}


func _ready() -> void:
	add_to_group("feedback_audio")
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		master = clampf(float(config.get_value("audio", "master", master)), 0.0, 1.0)
		effects = clampf(float(config.get_value("audio", "effects", effects)), 0.0, 1.0)
		muted = bool(config.get_value("audio", "muted", false))
	for cue in ["laser", "shield", "hull", "destruction", "purchase"]:
		clips[cue] = synthesize(cue)
	for index in range(6):
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		voices.append(voice)


func save_preferences() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master", master)
	config.set_value("audio", "effects", effects)
	config.set_value("audio", "muted", muted)
	save_failed = config.save(SETTINGS) != OK
	if save_failed:
		push_warning("Could not save audio preferences.")
	for voice in voices:
		voice.volume_linear = 0.0 if muted else master * effects
	# Interface cues follow volume and mute at once, even mid-sound.
	for voice in ui_voices:
		if muted or master * effects <= 0.0:
			voice.stop()
		else:
			voice.volume_linear = master * effects * float(voice.get_meta("gain", 0.3))


func play(cue: String, location: Vector3) -> void:
	if muted or master * effects <= 0.0 or not clips.has(cue):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var distance := camera.global_position.distance_to(location)
	if distance > 350.0:
		return
	var now := Time.get_ticks_msec()
	var interval := 180 if cue == "laser" else 100
	if now - last_played.get(cue, -1000) < interval:
		return
	for voice in voices:
		if not voice.playing:
			last_played[cue] = now
			voice.stream = clips[cue]
			voice.volume_linear = master * effects * lerpf(1.0, 0.15, clampf(distance / 350.0, 0, 1))
			voice.play()
			return


static func synthesize(cue: String) -> AudioStreamWAV:
	var duration := 0.12
	if cue == "destruction":
		duration = 0.5
	elif cue == "purchase":
		duration = 0.25
	var samples := PackedByteArray()
	var count := int(22050 * duration)
	samples.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 431
	var phase := 0.0
	for index in range(count):
		var progress := float(index) / count
		var frequency := lerpf(1100, 260, progress)
		if cue == "shield":
			frequency = lerpf(680, 420, progress)
		elif cue == "hull" or cue == "destruction":
			frequency = lerpf(150, 40, progress)
		elif cue == "purchase":
			frequency = 660.0 if progress < 0.5 else 880.0
		phase += TAU * frequency / 22050.0
		var sample := sin(phase)
		if cue == "hull" or cue == "destruction":
			sample = sample * 0.35 + rng.randf_range(-1, 1) * 0.65
		var envelope := minf(progress * 40.0, 1.0) * pow(1.0 - progress, 2.0)
		samples.encode_s16(index * 2, int(sample * envelope * 7000))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	stream.data = samples
	return stream


## Interface cues for the docked console: hover, click, confirm, error and
## launch. They are non-positional, quieter than combat and follow the same
## master, effects and mute settings.
const UI_CUES := {"ui_hover": 0.12, "ui_click": 0.3, "ui_confirm": 0.42, "ui_error": 0.38, "ui_launch": 0.5}
var ui_voices: Array[AudioStreamPlayer] = []


func play_ui(cue: String) -> void:
	if muted or master * effects <= 0.0 or not UI_CUES.has(cue) or not is_inside_tree():
		return
	if not clips.has(cue):
		clips[cue] = synthesize_ui(cue)
	var now := Time.get_ticks_msec()
	if now - last_played.get(cue, -1000) < (45 if cue == "ui_hover" else 70):
		return
	if ui_voices.is_empty():
		for index in range(3):
			var voice := AudioStreamPlayer.new()
			add_child(voice)
			ui_voices.append(voice)
	last_played[cue] = now
	# Reuse the quietest idle voice; a new hover may cut an older hover short.
	var chosen := ui_voices[0]
	for voice in ui_voices:
		if not voice.playing:
			chosen = voice
			break
	chosen.stream = clips[cue]
	chosen.set_meta("gain", UI_CUES[cue])
	chosen.volume_linear = master * effects * float(UI_CUES[cue])
	chosen.play()


static func synthesize_ui(cue: String) -> AudioStreamWAV:
	var duration: float = {"ui_hover": 0.035, "ui_click": 0.06, "ui_confirm": 0.34, "ui_error": 0.22, "ui_launch": 1.1}[cue]
	var rate := 22050
	var count := int(rate * duration)
	var samples := PackedByteArray()
	samples.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 907
	var phase := 0.0
	var second := 0.0
	var noise := 0.0
	for index in range(count):
		var t := float(index) / rate
		var progress := float(index) / count
		var sample := 0.0
		var envelope := minf(progress * 60.0, 1.0) * pow(1.0 - progress, 2.0)
		match cue:
			"ui_hover":
				# A soft, high glass tick.
				phase += TAU * 2600.0 / rate
				sample = sin(phase) * 0.5
			"ui_click":
				phase += TAU * lerpf(1500, 820, progress) / rate
				sample = sin(phase) * 0.8 + rng.randf_range(-1, 1) * 0.12 * (1.0 - progress)
			"ui_confirm":
				# Two rising notes with a fifth above, like a terminal acknowledging.
				var frequency := 740.0 if t < 0.09 else 1108.7
				phase += TAU * frequency / rate
				second += TAU * frequency * 1.5 / rate
				sample = sin(phase) * 0.7 + sin(second) * 0.18
				envelope = minf(progress * 50.0, 1.0) * pow(1.0 - progress, 1.6)
			"ui_error":
				# A low double buzz.
				phase += TAU * (196.0 if t < 0.1 else 165.0) / rate
				sample = clampf(sin(phase) * 2.2, -1, 1) * 0.55
				envelope *= 0.3 if absf(t - 0.1) < 0.012 else 1.0
			"ui_launch":
				# Filtered noise sweeping up over a low engine tone.
				noise = lerpf(noise, rng.randf_range(-1, 1), lerpf(0.04, 0.5, progress))
				phase += TAU * lerpf(55, 110, progress) / rate
				sample = noise * 0.9 + sin(phase) * 0.35
				envelope = smoothstep(0.0, 0.35, progress) * pow(1.0 - progress, 1.4)
		samples.encode_s16(index * 2, int(clampf(sample * envelope, -1, 1) * 9000))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = samples
	return stream
