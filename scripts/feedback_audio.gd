class_name FeedbackAudio
extends Node
## A client-only listener. Responds to presented shots, replicated health,
## confirmed kills and local transitions without writing to the simulation.

const Mix := preload("res://scripts/audio/mix.gd")
const Drive := preload("res://scripts/audio/drive.gd")
const Combat := preload("res://scripts/audio/combat.gd")
const Soundscape := preload("res://scripts/audio/soundscape.gd")
const Score := preload("res://scripts/audio/score.gd")
const SETTINGS := "user://audio.cfg"
const BANK := "res://assets/audio/space/"
# Clip, reserved player, gain, minimum interval in milliseconds.
const UI := {
	"ui_hover": ["hover", 0, 0.48, 240],
	"ui_click": ["click", 1, 0.74, 56],
	"ui_confirm": ["confirm", 3, 0.68, 160],
	"ui_error": ["error", 3, 0.75, 220],
	"purchase": ["receipt", 2, 0.73, 110],
	"cargo": ["cargo", 4, 0.76, 160],
}

var master := 0.7
var effects := 0.7
var music := 0.56
var engines := 0.9
var ambience := 0.9
var muted := false
var night_mode := false
var save_failed := false
var mix: Mix
var drive: Drive
var combat: Combat
var space: Soundscape
var score: Score
var voices: Array[AudioStreamPlayer3D]:
	get:
		if combat != null:
			return combat.voices
		return []
var ui_voices: Array[AudioStreamPlayer] = []
var last_played: Dictionary[String, int] = {}
var last_hover := -1000
var clips: Dictionary[String, AudioStream] = {}
var transition: AudioStreamPlayer
var scene := ""
var sector: Sector
var engagement := 0.0
var previous_kills := -1
var cleared := false
var danger := 0.0
var waiting_for_play := false
var web_health_check := 0.0


func _ready() -> void:
	sector = get_parent() as Sector
	mix = Mix.new()
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		for key: String in ["master", "effects", "music", "ambience", "engines"]:
			if key == "engines" and not config.has_section_key("audio", key):
				engines = ambience # Preserve the old combined fader on upgrade.
				continue
			var value := float(config.get_value("audio", key, get(key)))
			if is_finite(value):
				set(key, clampf(value, 0.0, 1.0))
		muted = bool(config.get_value("audio", "muted", false))
		night_mode = bool(config.get_value("audio", "night_mode", false))
	apply_preferences()
	# Don't decode a score for every silent bot or test viewport. A capture
	# harness can opt into the complete hardware path on the Dummy driver.
	if AudioServer.get_driver_name() == "Dummy" and "--mix-audio" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	transition = AudioStreamPlayer.new()
	drive = Drive.new()
	combat = Combat.new()
	space = Soundscape.new()
	score = Score.new()
	for layer: Node in [drive, space, combat, score]:
		add_child(layer)
	drive.setup(mix.engines)
	space.setup(mix.background)
	combat.setup(mix.effects)
	score.setup(mix.music)
	if OS.has_feature("web"):
		# Local eval runs in Godot's module scope. Bind the actual 4.7 Web
		# driver context, leaving native canvas activation as a fallback if
		# the driver or shell changes. No substitute context or simulated key.
		waiting_for_play = bool(JavaScriptBridge.eval("""
			(() => {
				const page = window.dorbitGraphics;
				if (!page || !page.bindAudio) return false;
				page.bindAudio(typeof GodotAudio !== "undefined" ? GodotAudio.ctx : null,
					typeof GodotAudioWorklet !== "undefined" ? GodotAudioWorklet : null);
				return true;
			})()
		"""))
	if not waiting_for_play:
		score.start()
	for item: Array in UI.values():
		clips[item[0]] = load(BANK + item[0] + ".wav")
	for id: String in ["departure", "release", "dock", "transit"]:
		clips[id] = load(BANK + id + ".wav")
	for index in 5:
		ui_voices.append(AudioStreamPlayer.new())
	for voice: AudioStreamPlayer in ui_voices + [transition]:
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.bus = mix.effects
		add_child(voice)


func _exit_tree() -> void:
	if mix != null:
		mix.close()


func apply_preferences() -> void:
	mix.apply(master, effects, music, engines, ambience, muted, night_mode)
	if combat != null and (muted or master * effects <= 0.0):
		for voice in ui_voices:
			voice.stop()
		transition.stop()
		combat.stop()


func save_preferences() -> void:
	apply_preferences()
	var config := ConfigFile.new()
	for key: String in ["master", "effects", "music", "engines", "ambience", "muted", "night_mode"]:
		config.set_value("audio", key, get(key))
	save_failed = config.save(SETTINGS) != OK
	if save_failed:
		push_warning("Could not save audio preferences.")


## A network launch has a server-space origin but no shooter ID. Match it
## before interpolation, and leave ambiguous shots spatial in tight groups.
func matches_launch(origin: Vector3, count: int = 1) -> bool:
	var session := sector.session
	var pilot := sector.player
	if not pilot.alive or sector.preflight:
		return false
	var position := pilot.position
	var basis := pilot.basis
	var tolerance := 0.05
	if session.active and not session.multiplayer.is_server():
		if not session.net_stats.has_server_state:
			return false
		position = session.net_stats.server_position
		basis = Basis.from_euler(session.net_stats.server_rotation)
		# Allow one snapshot interval of travel, up to half the visual anchor radius.
		tolerance += minf(4.0, pilot.velocity.length() * 0.05)
	var muzzle := position - basis.z * 3.0 - basis.x * (count - 1) * 0.6
	if origin.distance_to(muzzle) > tolerance:
		return false
	for id: int in session.remote_buffers:
		var buffer := session.remote_buffers[id]
		if not buffer.is_empty() and origin.distance_to(buffer.newest_position()) < FlightSession.ANCHOR_RADIUS:
			return false
	var wing := sector.wingman
	if wing != null and wing.shown() and not wing.buffer.is_empty() and origin.distance_to(wing.buffer.newest_position()) < FlightSession.ANCHOR_RADIUS:
		return false
	return true


func play(cue: String, location: Vector3, context: Dictionary = {}) -> void:
	if waiting_for_play:
		return
	if cue in ["purchase", "cargo"]:
		play_ui(cue)
		return
	# Muting effects should not disable the adaptive score.
	if context.get("incoming", false) or context.get("pilot", false) or context.get("focused", false):
		engagement = 5.5
	if combat != null and not muted and master * effects > 0.0:
		combat.play(cue, location, context)


func play_ui(cue: String) -> void:
	if waiting_for_play or muted or master * effects <= 0.0 or not UI.has(cue) or not is_inside_tree():
		return
	var item: Array = UI[cue]
	var now := Time.get_ticks_msec()
	if cue == "ui_hover":
		# One sound per continuous sweep, even across a dense grid of controls.
		var gap := now - last_hover
		last_hover = now
		if gap < int(item[3]) or now - last_played.get("ui_click", -1000) < 130:
			return
	if now - last_played.get(cue, -1000) < int(item[3]):
		return
	last_played[cue] = now
	if ui_voices.is_empty():
		return
	var voice := ui_voices[item[1]]
	voice.stream = clips[item[0]]
	voice.volume_linear = item[2]
	if voice == ui_voices[3] and ui_voices[2].playing:
		voice.volume_linear *= 0.52
	voice.play()


func travel(id: String) -> void:
	if waiting_for_play or transition == null:
		return
	combat.stop()
	engagement = 0.0
	previous_kills = -1
	scene = id
	transition.stop()
	if not muted and master * effects > 0.0:
		transition.stream = clips[id]
		transition.volume_linear = 0.73
		transition.play()
	if OS.has_feature("web") and id in ["release", "departure"]:
		JavaScriptBridge.eval("window.dorbitGraphics?.releaseAudio?.()", true)


static func web_audio_hint(settings: GameSettings) -> String:
	if settings.render_scale <= 0.5:
		return "Audio skipping? Enable hardware acceleration\nor try the Windows client."
	if settings.preset_index() == 0 or settings.render_scale <= 0.75:
		return "Audio skipping? Try Settings > Graphics\n> 3D render scale > 50%."
	return "Audio skipping? Try Settings > Graphics\n> Quality preset > Low."


## One nonblocking hint for sustained Web mixer starvation. The canvas
## remains visible in fullscreen, where a page overlay would be hidden.
func check_web_audio(delta: float) -> void:
	if muted or master <= 0.0 or web_health_check < 0.0:
		return
	web_health_check += delta
	if web_health_check < 1.0:
		return
	web_health_check = 0.0
	if not JavaScriptBridge.eval("window.dorbitGraphics && window.dorbitGraphics.audioOverload", true):
		return
	var settings := sector.settings_menu.panel
	if settings.is_visible_in_tree():
		return
	web_health_check = -1.0
	var overlay := CanvasLayer.new()
	overlay.layer = 100
	add_child(overlay)
	var hint := Label.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.text = web_audio_hint(sector.settings)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.02, 0.04, 0.07, 0.96)
	hint.add_theme_stylebox_override("normal", panel)
	overlay.add_child(hint)
	var view := get_viewport()
	var fit := func() -> void:
		var scale := maxf(view.get_screen_transform().get_scale().x, 0.01)
		var pixels := clampf(view.get_visible_rect().size.x * scale / 38.0, 10.0, 17.0)
		hint.add_theme_font_size_override("font_size", ceili(pixels / scale))
		hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		# The console has navigation down the left in a narrow window.
		hint.position.x += view.get_visible_rect().size.x * 0.075
		hint.position.y = view.get_visible_rect().size.y * 0.12
	view.size_changed.connect(fit)
	overlay.tree_exiting.connect(func() -> void: view.size_changed.disconnect(fit))
	fit.call()
	# Dismiss before it can cover a settings tab, including on narrow screens.
	settings.visibility_changed.connect(overlay.queue_free, CONNECT_ONE_SHOT)
	get_tree().create_timer(12.0).timeout.connect(overlay.queue_free)


func _process(delta: float) -> void:
	if not sector.setup_done:
		return
	if waiting_for_play:
		if not JavaScriptBridge.eval("window.dorbitGraphics.audible", true):
			return
		waiting_for_play = false
		score.start()
	if OS.has_feature("web"):
		check_web_audio(delta)
	var pilot := sector.player
	var disconnected := sector.client_only and not sector.session.active
	var docked := sector.preflight or disconnected
	var flying := not docked and pilot.alive
	if transition.playing:
		var cancelled := sector.departure == null and scene == "departure"
		if disconnected or cancelled or (scene != "dock" and not flying):
			transition.volume_linear *= exp(-delta * 53.0)
			if transition.volume_linear < 0.003:
				transition.stop()
	drive.update(delta, pilot, flying and sector.departure == null)
	if docked:
		if previous_kills >= 0:
			combat.stop()
		engagement = 0.0
		previous_kills = -1
	else:
		engagement = maxf(0.0, engagement - delta)
		if pilot.time_since_hit < 1.0 and pilot.alive:
			engagement = maxf(engagement, 4.5)
	var intensity := _update_score(delta, pilot, flying, docked, disconnected)
	space.update(delta, sector, docked, intensity > 0.3 or transition.playing)
	score.listening = ambience * effects > 0.0 and (space.contact.playing or space.event.playing)


func _update_score(delta: float, pilot: Pilot, flying: bool, docked: bool, disconnected: bool) -> float:
	var run := sector.session.combat.gate_summary
	var inside: bool = flying and run.get("active", false) and run.get("map", -1) == sector.map_id
	var victory: bool = inside and run.get("phase") == "victory"
	var fighting: bool = inside and run.get("phase") == "fighting"
	var assault := sector.session.combat.assault_summary
	if flying and sector.map_id == 0 and StationAssault.involved(assault):
		victory = assault["phase"] == "victory"
		fighting = assault["phase"] == "fighting"
		inside = fighting or victory
	var intensity := 1.0 if fighting else smoothstep(0.0, 2.5, engagement)
	var integrity := pilot.hull / maxf(1.0, pilot.max_hull)
	danger = (1.0 - smoothstep(0.12, 0.43, integrity)) * intensity if flying else 0.0
	if flying and pilot.radiation_exposure > 0.0:
		danger = maxf(danger, smoothstep(0.0, 3.0, pilot.radiation_exposure))
	if not docked:
		if flying and not inside and previous_kills >= 0 and sector.kills > previous_kills:
			score.reward()
		previous_kills = sector.kills
	score.update(delta, intensity, danger, victory and not cleared, -1 if disconnected else sector.map_id, docked)
	cleared = victory
	return intensity
