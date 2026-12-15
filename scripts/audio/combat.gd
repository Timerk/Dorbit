extends Node
## Bounded spatial one-shots. The client owns these sounds and their random
## sequence independently of simulation, hit resolution and particle settings.

const LIMIT := 14
const PULSES := {"x1": "pulse", "x2": "ion", "x3": "ember", "x4": "crown"}
const RESONANCES := {"vashar": "prism", "korrath": "forge", "sylith": "choir"}
const VARIANTS := {
	"pulse": 3, "ion": 3, "ember": 3, "crown": 3, "barb": 3,
	"shield": 3, "shatter": 3, "hull": 3,
	"rocket": 2, "salvo": 2, "detonate": 2, "miss": 2,
	"skiff": 2, "break": 2, "keel": 2, "capital": 2,
	"prism": 1, "forge": 1, "choir": 1, "canopy": 1,
}

var voices: Array[AudioStreamPlayer3D] = []
var clips: Dictionary[String, AudioStream] = {}
var last_variant: Dictionary[String, int] = {}
var last_played: Dictionary[String, int] = {}
var priorities := PackedFloat32Array()
var started := PackedInt64Array()
var rng := RandomNumberGenerator.new()
var volley_count := 0


func setup(bus: StringName) -> void:
	# Load only on clients. Do not retain decoded copies or touch disk on impact.
	for family: String in VARIANTS:
		for i in range(1, int(VARIANTS[family]) + 1):
			var key := "%s_%d" % [family, i]
			clips[key] = load("res://assets/audio/combat/%s.wav" % key)
	priorities.resize(LIMIT)
	started.resize(LIMIT)
	for i in LIMIT:
		var voice := AudioStreamPlayer3D.new()
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.bus = bus
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		voice.attenuation_filter_db = -14.0
		add_child(voice)
		voices.append(voice)


func stop() -> void:
	for voice in voices:
		voice.stop()
	last_played.clear()
	volley_count = 0


func play(cue: String, location: Vector3, context: Dictionary = {}) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var distance := camera.global_position.distance_to(location)
	var destruction := cue == "destruction"
	var reach := 650.0 if destruction else 430.0
	if distance > reach:
		return
	var local: bool = context.get("pilot", false)
	var threat: bool = context.get("incoming", false)
	var focused: bool = context.get("focused", false)
	var family := cue
	var pitch := 1.0
	var priority := 1.0
	var pan := 1.0
	var detail := ""
	match cue:
		"laser":
			var hostile: bool = context.get("hostile", false)
			family = "barb" if hostile else PULSES.get(context.get("ammo", "x1"), "pulse")
			# Shot packets carry endpoints, not pilot IDs. The chase camera
			# normally trails our hardpoint by about 17 m.
			local = not hostile and distance < 28.0
			priority = 5.0 if threat else 1.0
		"shield", "hull":
			if context.get("broke", false):
				family = "shatter"
			priority = 4.0 if focused else 2.0
			var normal: Vector3 = context.get("direction", Vector3.ZERO)
			if local and not normal.is_zero_approx():
				# Keep body weight central but show the bearing of a flank hit.
				location = camera.global_position + normal * 16.0
				pan = 0.4
		"rocket":
			family = "salvo" if context.get("salvo", false) else "rocket"
			local = distance < 28.0
			priority = 2.0
		"rocket_hit":
			family = "detonate"
			priority = 3.0
		"rocket_miss":
			family = "miss"
		"destruction":
			var diameter := maxf(context.get("diameter", 10.0), 1.0)
			family = wreck_body(diameter)
			pitch = clampf(pow(14.0 / diameter, 0.11), 0.86, 1.16)
			detail = "canopy" if local else wreck_detail(context.get("kind", ""), diameter)
			priority = 4.5
		_:
			return
	if local:
		priority = 7.0 if cue in ["shield", "hull", "destruction"] else 6.0
		if pan == 1.0:
			pan = 0.0

	# Suppress stacked salvos without letting bystanders suppress the pilot,
	# the selected target, shield breaks or incoming fire on the other side.
	var lane := "near" if local else "target" if focused else "world"
	if not local and not focused:
		if threat:
			lane = "threat"
		lane += "L" if camera.to_local(location).x < 0.0 else "R"
	var key := lane + ("breakup" if destruction and family != "capital" else family)
	var now := Time.get_ticks_msec()
	if now - last_played.get(key, -1000) < (75 if local or threat else 110):
		return
	# Keep the initial attack, then leave room for return fire and the
	# shield ring during automatic fire. Changing cartridge resets the arc.
	if local and cue == "laser":
		volley_count = mini(4, volley_count + 1) if now - last_played.get(key, -1000) < 800 else 0
	last_played[key] = now

	# Preserve enough of the selected hit to read it against our own shot
	# at the far end of laser range. Outlying fights get a darker, faster rolloff.
	var depth := clampf((distance - 20.0) / (reach - 20.0), 0.0, 1.0)
	var loss := 0.0 if local else (7.5 if destruction or threat or focused else 20.0)
	var gain := -loss * depth - 34.0 * smoothstep(0.78, 1.0, depth)
	if local and cue == "laser":
		gain -= 1.1 * volley_count
	elif focused and family == "hull":
		gain -= 2.5
	if not (local or threat or focused or destruction):
		gain -= 3.0
	emit_voice(family, location, priority, pitch, pan, gain, now)
	if not detail.is_empty() and now - last_played.get(detail, -1000) > 250:
		last_played[detail] = now
		emit_voice(detail, location, priority - 0.5, pitch, pan, gain - 1.0, now)


func wreck_body(diameter: float) -> String:
	if diameter < 9.0:
		return "skiff"
	if diameter < 18.0:
		return "break"
	if diameter < 45.0:
		return "keel"
	return "capital"


func wreck_detail(kind: String, diameter: float) -> String:
	# An explosion can precede the death snapshot. A unique catalog size
	# still lets the sound carry the faction timbre without inferring a kill.
	if kind.is_empty():
		kind = CombatVfx.wreck_kind(diameter)
	for gate: String in RESONANCES:
		if kind in GalaxyGates.info(gate)["pool"]:
			return RESONANCES[gate]
	return ""


func emit_voice(family: String, location: Vector3, priority: float, pitch: float, pan: float, gain: float, now: int) -> void:
	var idle := -1
	var index := -1
	var weakest := priority + gain * 0.08
	var pressure := 0.0
	for i in voices.size():
		if not voices[i].playing:
			if idle < 0:
				idle = i
			continue
		# Prefer reclaiming a quiet tail to cutting a new transient.
		var elapsed := (now - started[i]) * 0.002
		pressure += maxf(0.0, 1.0 - elapsed)
		var weight := priorities[i] - minf(elapsed, 3.0)
		if weight < weakest:
			weakest = weight
			index = i
	if idle >= 0:
		index = idle
	if index < 0:
		return
	# Leave individual shot/impact pairs intact. Additional transients share
	# headroom; pilot hits and incoming fire retain the most presence.
	gain -= clampf((pressure - 1.5) * 1.6, 0.0, 5.0 if priority >= 5.0 else 13.0)
	var count: int = VARIANTS[family]
	var variant := rng.randi_range(1, count)
	if count > 1 and variant == last_variant.get(family, 0):
		variant = variant % count + 1
	last_variant[family] = variant
	var voice := voices[index]
	voice.stream = clips["%s_%d" % [family, variant]]
	voice.global_position = location
	voice.pitch_scale = pitch * rng.randf_range(0.965, 1.035)
	voice.panning_strength = pan
	voice.volume_db = gain
	voice.attenuation_filter_cutoff_hz = lerpf(7700.0, 1900.0, clampf(-gain / 18.0, 0.0, 1.0))
	priorities[index] = priority + gain * 0.08
	started[index] = now
	voice.play()
