extends "res://tests/encounter_test.gd"
## Exercise the same streams and mixer as a hardware client, in silence.

var tap := AudioEffectCapture.new()


func level() -> float:
	tap.clear_buffer()
	await create_timer(0.18).timeout
	var peak := 0.0
	for frame in tap.get_buffer(tap.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	return peak


func run() -> void:
	if AudioServer.get_driver_name() != "Dummy" or "--mix-audio" not in OS.get_cmdline_user_args():
		push_error("Run headless with -- --mix-audio and an isolated profile.")
		quit(1)
		return
	var initial_buses := AudioServer.bus_count
	var old := ConfigFile.new()
	old.set_value("audio", "master", 0.83)
	old.set_value("audio", "effects", 0.44)
	old.set_value("audio", "muted", true)
	old.set_value("audio", "ambience", 0.39)
	old.save(FeedbackAudio.SETTINGS)
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	Engine.max_fps = 60
	sector.set_physics_process(false)
	var audio := sector.audio
	var menu := sector.settings_menu
	check(audio.muted and is_equal_approx(audio.master, 0.83) and is_equal_approx(audio.effects, 0.44) and audio.music > 0.0, "Old settings preserve mute and both levels")
	check(is_equal_approx(audio.engines, 0.39) and is_equal_approx(audio.ambience, 0.39), "Combined background preference migrates to both faders")
	root.size = Vector2i(960, 600)
	root.content_scale_size = root.size
	menu.open(true)
	menu.tabs.current_tab = 1
	await create_timer(0.1).timeout
	for control: Control in [menu.master, menu.music, menu.effects, menu.engines, menu.ambience, menu.night_mode, menu.mute]:
		check(menu.panel.get_global_rect().encloses(control.get_global_rect()), "Audio controls fit the minimum viewport")
	menu.close()
	sector.set_paused(false)
	tap.buffer_length = 2.0
	AudioServer.add_bus_effect(0, tap)
	await sync_physics()
	check(await level() == 0.0, "A previously muted client starts silently")
	menu.sync_controls()
	menu.mute.button_pressed = false
	menu.effects.value = 0.0
	menu.music.value = 67.0
	menu.ambience.value = 32.0
	menu.night_mode.button_pressed = true
	check(await level() > 0.01, "Music remains audible with effects disabled")
	var saved := ConfigFile.new()
	check(saved.load(FeedbackAudio.SETTINGS) == OK and is_equal_approx(saved.get_value("audio", "music"), 0.67) and is_equal_approx(saved.get_value("audio", "ambience"), 0.32) and saved.get_value("audio", "night_mode"), "Independent levels and night mode persist")
	menu.music.value = 0
	await create_timer(0.12).timeout
	check(await level() == 0.0, "Music zero and effects zero silence all layers")
	menu.effects.value = 100
	menu.ambience.value = 0.0
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.space.bed.bus)) and not AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.drive.core.bus)), "Only the environment fader silences the sector")
	menu.engines.value = 0.0
	menu.ambience.value = 100
	check(not AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.space.bed.bus)) and AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.drive.core.bus)), "Engine sensitivity can be adjusted independently")
	menu.ambience.value = 0.0
	audio.play_ui("purchase")
	audio.play_ui("ui_hover")
	var hover: int = audio.last_played.get("ui_hover", -1)
	await create_timer(0.09).timeout
	audio.play_ui("ui_error")
	check(audio.ui_voices[2].stream == audio.clips["receipt"] and audio.ui_voices[2].playing and audio.ui_voices[3].playing, "Rapid refusal plays without stealing a receipt")
	audio.play_ui("ui_confirm")
	check(audio.ui_voices[2].playing and await level() > 0.005, "Confirmation cannot steal a receipt and effects work with music at zero")
	for i in 4:
		audio.last_hover = Time.get_ticks_msec() - 130
		audio.play_ui("ui_hover")
	check(hover >= 0 and audio.last_played.get("ui_hover", -1) == hover, "Continuous hover sweeps sound only once")
	menu.mute.button_pressed = true
	await create_timer(0.1).timeout
	check(not audio.ui_voices[2].playing and await level() == 0.0, "Mute silences an active cue")
	menu.mute.button_pressed = false
	menu.music.value = 100
	menu.ambience.value = 100
	menu.engines.value = 100
	menu.master.value = 100
	menu.night_mode.button_pressed = false
	var pilot := sector.player
	var signatures := {}
	for model: String in ShipCatalog.MODELS:
		pilot.ship_model = model
		audio.drive.stop()
		audio.drive.update(0.1, pilot, true)
		signatures[hash(audio.drive.core.stream.data)] = true
		check(audio.drive.core.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, model + " loops")
	check(signatures.size() == 12, "All twelve hulls have unique recordings")
	for clip: AudioStreamWAV in audio.drive.loops.values():
		var stride := 4 if clip.stereo else 2
		var pcm := clip.data
		check(pcm.slice(clip.loop_begin * stride, (clip.loop_begin + 8) * stride) == pcm.slice(clip.loop_end * stride), "Drive interpolation guard matches the start of the loop")
	for player: AudioStreamPlayer in [audio.score.exploration, audio.score.battle, audio.score.pressure]:
		check(player.playing and player.stream.loop, "All adaptive stems loop continuously")
	check(absf(audio.score.battle.get_playback_position() - audio.score.exploration.get_playback_position()) < 0.05, "Combat and exploration share a clock")
	sector.settings.effects_quality = 0
	sector.player.hull = sector.player.max_hull * 0.09
	sector.player.present_impact(true, true, true)
	await create_timer(0.1).timeout
	check(audio.combat.last_played.has("nearshatter") and audio.danger > 0.95, "Pilot shield break and danger survive graphics Off")
	for i in 200:
		audio.play("destruction", pilot.position + Vector3(15, 5, -12), {"kind": "Mothership", "diameter": 80.0})
	check(audio.voices.size() == 14 and audio.combat.last_played.size() <= 3, "Duplicate destruction is coalesced inside a bounded pool")
	check(await level() < 0.82, "Client limiter leaves headroom at maximum settings")
	check_crossfire(audio)
	check_contacts(audio)
	audio.travel("departure")
	await create_timer(0.32).timeout
	check(not audio.transition.playing, "An interrupted departure leaves no flyby")
	pilot.position = SectorMaps.gate_position(0, 1)
	await create_timer(0.28).timeout
	check(audio.space.portal.playing and audio.space.gate_level > 0.45, "Approach raises the gate emitter")
	sector.session.jump_until[1] = Time.get_ticks_msec() + 2000
	sector.session.request_jump()
	check(not audio.transition.playing, "Rejected travel never sounds an arrival")
	sector.session.jump_until.clear()
	sector.session.request_jump()
	await create_timer(0.1).timeout
	check(sector.map_id == 1 and audio.scene == "transit" and audio.transition.playing and audio.space.current_map == 1, "Confirmed jump changes beds and triggers arrival")
	AudioServer.remove_bus_effect(0, 0)
	sector.queue_free()
	await create_timer(0.2).timeout
	check(AudioServer.bus_count == initial_buses, "Client teardown restores the bus layout")
	print("Audio checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_crossfire(audio: FeedbackAudio) -> void:
	var pilot := sector.player
	var origin := pilot.position - pilot.basis.z * 3.0
	var target := sector.alien
	target.position = pilot.position + Vector3(30, 0, -89)
	sector.select_target(target)
	audio.combat.stop()
	check(audio.matches_launch(origin) and not audio.matches_launch(origin + Vector3.RIGHT * 10.0), "Muzzle matching excludes nearby friendly shots")
	var other := SnapshotBuffer.new()
	other.push(1, origin + Vector3.LEFT, Vector3.ZERO)
	sector.session.remote_buffers[77] = other
	check(not audio.matches_launch(origin), "An ambiguous network launch remains spatial")
	sector.session.remote_buffers.erase(77)
	sector.on_laser(origin, target.position, false, pilot)
	sector.on_laser(origin + Vector3.LEFT * 2.0, target.position, false)
	check(audio.combat.last_played.has("nearpulse") and audio.combat.last_played.size() == 2, "Only the known shooter receives local treatment")
	for side in [-1, 1]:
		var hostile := pilot.position + Vector3(side * 60, 0, -80)
		SectorVisuals.laser(sector, hostile, pilot.position, true)
		audio.play("rocket_hit", hostile)
	pilot.present_impact(true, true, true)
	target.present_impact(false, true)
	var cues := audio.combat.last_played
	check(cues.has("nearshatter") and cues.has("targethull") and cues.has("threatLbarb") and cues.has("threatRbarb"), "Bilateral return fire, shield break and selected hull hit are separate")
	for gate: String in ["vashar", "korrath", "sylith"]:
		var kind: String = GalaxyGates.info(gate)["boss"]
		audio.play("destruction", target.position, {"kind": kind, "diameter": SectorVisuals.alien_diameter(kind)})
	for i in 25:
		audio.combat.emit_voice("detonate", target.position, 3.0, 1.0, 1.0, 0.0, Time.get_ticks_msec())
	for family: String in ["prism_core", "forge_core", "choir_core"]:
		check(audio.voices.any(func(v): return v.playing and family in v.stream.resource_path), "Capital signature survives saturation: " + family)


func check_contacts(audio: FeedbackAudio) -> void:
	var space := audio.space
	var source := sector.alien
	space.contact.stop()
	space.event.stop()
	space.call_delay = 0.0
	space.update(0.01, sector, false, false)
	source.position += Vector3.RIGHT * 30.0
	space.update(0.01, sector, false, false)
	check(space.contact.playing and space.contact.position == source.position, "Moving contacts carry the tail of their call")
	source.hide()
	space.update(0.01, sector, false, false)
	check(not space.contact.playing, "A removed contact no longer discloses its position")
	source.show()
