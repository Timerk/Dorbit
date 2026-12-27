extends Node
## Bounded spatial one-shots. The client owns these sounds and their random
## sequence independently of simulation, hit resolution and particle settings.

const LIMIT := 14
const VOLLEY_TRIM := [0.0, 4.5, 7.5, 9.0, 10.0]
const PULSES := {"x1": "pulse", "x2": "ion", "x3": "ember", "x4": "crown"}
const RESONANCES := {"vashar": "prism", "korrath": "forge", "sylith": "choir"}
const VARIANTS := {
	"pulse": 3, "ion": 3, "ember": 3, "crown": 3, "barb": 3,
	"shield": 3, "shatter": 3, "hull": 3,
	"shield_inner": 3, "hull_inner": 3,
	"shield_tap": 3, "hull_tap": 3, "shield_inner_tap": 3, "hull_inner_tap": 3,
	"rocket": 2, "salvo": 2, "detonate": 2, "cascade": 2, "miss": 2,
	"skiff": 3, "break": 3, "keel": 3, "capital": 3,
	"prism": 2, "forge": 2, "choir": 2, "canopy": 1,
	"prism_core": 3, "forge_core": 3, "choir_core": 3,
	"windup": 1, "lockon": 1, "lance": 2, "evade": 2,
}
## Telegraphed attacks. The warnings outrank ordinary incoming fire.
const ATTACKS := {"attack_wind": "windup", "attack_lock": "lockon", "attack_launch": "lance"}

var voices: Array[AudioStreamPlayer3D] = []
var clips: Dictionary[String, AudioStream] = {}
var last_variant: Dictionary[String, int] = {}
var last_played: Dictionary[String, int] = {}
var priorities := PackedFloat32Array()
var started := PackedInt64Array()
var yielding := PackedByteArray()
var impact_source: Dictionary[String, int] = {}
var rocket_until := 0
var salvo_expiry: Dictionary[String, int] = {}
var rng := RandomNumberGenerator.new()
var volley_count := 0
var capital_started := -5000
var capital_gain := 0.0


func setup(bus: StringName) -> void:
	# Load only on clients. Do not retain decoded copies or touch disk on impact.
	for family: String in VARIANTS:
		for i in range(1, int(VARIANTS[family]) + 1):
			var key := "%s_%d" % [family, i]
			clips[key] = load("res://assets/audio/combat/%s.wav" % key)
	priorities.resize(LIMIT)
	started.resize(LIMIT)
	yielding.resize(LIMIT)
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
	impact_source.clear()
	salvo_expiry.clear()
	rocket_until = 0
	volley_count = 0
	capital_gain = 0.0


## Resolution carries only the id. Keep the payload timbre even with visual
## effects off, and never infer it from another pilot's recent ignition.
func track_salvo(id: String) -> void:
	if salvo_expiry.size() >= 128:
		salvo_expiry.erase(salvo_expiry.keys()[0])
	salvo_expiry[id] = Time.get_ticks_msec() + int(RocketWeapons.MAX_FLIGHT_TIME * 1000) + 1000


func take_salvo(id: String) -> bool:
	var expires: int = salvo_expiry.get(id, -1)
	salvo_expiry.erase(id)
	return expires >= Time.get_ticks_msec()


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
	var boss := false
	var close_blast := cue == "rocket_hit" and distance < 190.0
	var impact := cue in ["shield", "hull"]
	var protected_hit: bool = impact and (context.get("broke", false) or context.get("critical", false))
	match cue:
		"laser":
			var hostile: bool = context.get("hostile", false)
			family = "barb" if hostile else PULSES.get(context.get("ammo", "x1"), "pulse")
			# Only center a launch attributed to the pilot by the presenter.
			# A wingman can fly right across the chase camera.
			priority = 6.0 if threat else 1.0
		"shield", "hull":
			if context.get("broke", false):
				family = "shatter"
			priority = 6.0 if focused else 2.0
			var normal: Vector3 = context.get("direction", Vector3.ZERO)
			if local and not normal.is_zero_approx():
				# Keep body weight central but show the bearing of a flank hit.
				location = camera.global_position + normal * 16.0
				pan = 0.4
		"rocket":
			family = "salvo" if context.get("salvo", false) else "rocket"
			priority = 2.0
		"rocket_hit":
			family = "cascade" if context.get("salvo", false) else "detonate"
			priority = 6.0 if close_blast else 4.0
		"rocket_miss":
			family = "miss"
		"attack_wind", "attack_lock", "attack_launch":
			family = ATTACKS[cue]
			priority = 6.5 if threat else 1.5
		"evade":
			priority = 3.0
		"destruction":
			var diameter := maxf(context.get("diameter", 10.0), 1.0)
			family = wreck_body(diameter)
			pitch = clampf(pow(14.0 / diameter, 0.11), 0.86, 1.16)
			detail = "canopy" if local else wreck_detail(context.get("kind", ""), diameter)
			priority = 4.5
			if detail.ends_with("_core"):
				# The full timed rupture and its terminal signature share one
				# player, so arbitration cannot separate them under pressure.
				boss = true
				family = detail
				detail = ""
				priority = 12.0
				pitch = 1.0
		_:
			return
	if local:
		priority = 7.0 if cue in ["shield", "hull", "destruction"] else 4.0
		if pan == 1.0:
			pan = 0.0

	# Suppress stacked salvos without letting bystanders suppress the pilot,
	# the selected target, shield breaks or incoming fire on the other side.
	var lane := "near" if local else "target" if focused else "world"
	if not local and not focused:
		if threat:
			lane = "threat"
		lane += "L" if camera.to_local(location).x < 0.0 else "R"
	var key := lane + ("breakup" if destruction and not boss and family != "capital" else family)
	if protected_hit and family != "shatter":
		key += "_critical"
	var now := Time.get_ticks_msec()
	var gap: int = now - last_played.get(key, -5000)
	if impact and (local or focused):
		# A target switch starts a new phrase even if the last ship was hit
		# in the same frame. Keep the table bounded by lane and material.
		var source: int = context.get("source", 0)
		if impact_source.get(key, 0) != source:
			gap = 5000
		impact_source[key] = source
	var interval := 75 if local or focused else 110
	if boss:
		interval = 1800
	elif destruction and not (local or focused):
		interval = 360
	elif threat and cue == "laser":
		interval = 205
	elif not local and cue == "rocket_hit":
		interval = 215
	if gap < interval:
		return
	# Keep the initial attack, then leave room for return fire and the
	# shield ring during automatic fire. Changing cartridge resets the arc.
	if local and cue == "laser":
		volley_count = mini(VOLLEY_TRIM.size() - 1, volley_count + 1) if gap < 800 else 0
	last_played[key] = now

	# Preserve enough of the selected hit to read it against our own shot
	# at the far end of laser range. Outlying fights get a darker, faster rolloff.
	var depth := clampf((distance - 20.0) / (reach - 20.0), 0.0, 1.0)
	var loss := 0.0 if local else (7.5 if destruction or threat or focused or close_blast else 20.0)
	var gain := -loss * depth - 34.0 * smoothstep(0.78, 1.0, depth)
	var repeated := impact and not protected_hit and gap < 1200
	if local and cue == "laser":
		gain -= VOLLEY_TRIM[volley_count]
	elif family == "barb" and gap < 1200:
		# The first report establishes the bearing. Don't mask our own
		# damage with a second full-strength attack from the same side.
		gain -= 4.5 * (1.0 - smoothstep(850, 1200, gap))
	elif close_blast and gap < 600:
		# Multiple pilots can resolve volleys on the same flank. Only the
		# first gets the full crack, leaving the incoming lane intelligible.
		gain -= 6.0 * (1.0 - smoothstep(290, 600, gap))
	elif impact and family != "shatter":
		if local:
			family += "_inner"
		if repeated:
			# Short, damped recordings keep the leading edge and clear the
			# cartridge's decay. Reopen gradually as the firing rate falls.
			family += "_tap"
			gain += lerpf(-1.5, 5.0, smoothstep(250, 1200, gap))
			if now < rocket_until:
				gain -= 5.0
	if (cue == "rocket_hit" or cue == "rocket") and depth < 0.48:
		# Same-frame ordering varies. Make room once per overlapping tap
		# whether damage arrived before the rocket or just after it.
		rocket_until = now + 145
		for i in voices.size():
			if yielding[i] and voices[i].playing:
				voices[i].volume_db -= 5.0
				yielding[i] = 0
	if not (local or threat or focused or destruction or close_blast):
		gain -= 3.0
	# Leave the delayed keel strike and core collapse audible through nearby
	# fights. The player's own damage always keeps its full level.
	if boss:
		capital_started = now
		capital_gain = 1.0 - smoothstep(0.42, 0.78, depth)
	elif capital_gain > 0.0 and now - capital_started < 3900:
		var focus := capital_gain * (1.0 - smoothstep(2600, 3900, now - capital_started))
		if not (local or focused or threat or close_blast):
			gain -= 13.0 * focus
		elif priority < 6.0:
			gain -= 5.0 * focus
	emit_voice(family, location, priority, pitch, pan, gain, now, repeated and now >= rocket_until)
	if not detail.is_empty() and now - last_played.get(detail, -1000) > 250:
		last_played[detail] = now
		emit_voice(detail, location, priority + 0.5, pitch, pan, gain - 1.0, now)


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
		kind = DestructionVfx.wreck_kind(diameter)
	for gate: String in RESONANCES:
		var info := GalaxyGates.info(gate)
		if kind == info["boss"]:
			return RESONANCES[gate] + "_core"
		if kind in info["pool"]:
			return RESONANCES[gate]
	return ""


func emit_voice(family: String, location: Vector3, priority: float, pitch: float, pan: float, gain: float, now: int, tap: bool = false) -> void:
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
	# Reserve the foreground for damage and capital signatures. Incoming
	# launches stay behind them, then our own repeated fire and distant fights.
	var trim_limit := 3.0 if priority >= 6.0 else 6.0 if priority >= 5.0 else 14.0
	if family in ["rocket", "salvo"] and gain >= -8.0:
		trim_limit = 5.0
	gain -= clampf((pressure - 1.5) * 1.9, 0.0, trim_limit)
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
	yielding[index] = int(tap)
	voice.play()
