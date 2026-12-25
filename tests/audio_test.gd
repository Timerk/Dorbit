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
	var settings := GameSettings.new()
	settings.apply_preset(1)
	check("Low" in FeedbackAudio.web_audio_hint(settings), "Offer Low on higher presets")
	settings.apply_preset(0)
	check("50%" in FeedbackAudio.web_audio_hint(settings), "Offer a lower scale on Low")
	settings.render_scale = 0.5
	check("Windows client" in FeedbackAudio.web_audio_hint(settings) and settings.render_scale == 0.5,
		"At minimum scale offer accelerated playback without changing settings")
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
	await check_audio_keyboard()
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
	audio.play("cargo", sector.player.position)
	check(not audio.last_played.has("cargo"), "Pickup respects the effects fader")
	menu.effects.value = 100
	menu.ambience.value = 0.0
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.space.bed.bus)) and not AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.drive.core.bus)), "Only the environment fader silences the sector")
	menu.engines.value = 0.0
	menu.ambience.value = 100
	check(not AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.space.bed.bus)) and AudioServer.is_bus_mute(AudioServer.get_bus_index(audio.drive.core.bus)), "Engine sensitivity can be adjusted independently")
	menu.ambience.value = 0.0
	sector.loot.change(1, {"position": sector.player.position, "resources": {"prometium": 2}, "ttl": 30.0})
	sector.loot.tick(0.21)
	check(sector.cargo.get("prometium") == 2 and audio.ui_voices[4].stream == audio.clips["cargo"] and await level() > 0.005, "Solo cargo reaches the effects mix with all other faders down")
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
	var jets := {}
	for model: String in ShipCatalog.MODELS:
		pilot.ship_model = model
		audio.drive.stop()
		audio.drive.update(0.1, pilot, true)
		signatures[hash(audio.drive.core.stream.data)] = true
		jets[hash(audio.drive.jets.stream.data)] = true
		check(audio.drive.core.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, model + " loops")
	check(signatures.size() == 12, "All twelve hulls have unique recordings")
	check(jets.size() == 12, "Steering, braking and lateral jets are hull-specific")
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
	check_rocket_impacts(audio)
	check_impacts(audio)
	check_contacts(audio)
	check_score(audio)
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
	await check_saturation(audio)
	AudioServer.remove_bus_effect(0, 0)
	var listener: WeakRef = weakref(audio)
	var player: WeakRef = weakref(audio.voices[0])
	sector.queue_free()
	await process_frame
	await TestProfile.drain_audio(self)
	check(listener.get_ref() == null and player.get_ref() == null, "Busy client releases its listener and pooled players")
	check(AudioServer.bus_count == initial_buses, "Client teardown restores the bus layout")
	print("Audio checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_saturation(audio: FeedbackAudio) -> void:
	Engine.max_fps = 60
	var load_tap := AudioEffectCapture.new()
	load_tap.buffer_length = 1.0
	var index := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, load_tap)
	var peak := 0.0
	var times: Array[int] = []
	var max_active := 0
	var origin := sector.player.position
	for frame in 100:
		var start := Time.get_ticks_usec()
		if frame % 5 == 0:
			for side in [-1, 1]:
				var point := origin + Vector3(68 * side, 0, -85)
				audio.play("laser", point, {"incoming": true, "hostile": true})
				audio.play("rocket_hit", point, {"salvo": frame % 10 == 0})
				audio.play("destruction", point, {"diameter": 18.0})
			audio.play("shield", origin, {"pilot": true})
			audio.play("laser", origin, {"pilot": true, "ammo": "x4"})
			times.append(Time.get_ticks_usec() - start)
		await process_frame
		max_active = maxi(max_active, audio.voices.filter(func(v): return v.playing).size())
		for sample in load_tap.get_buffer(load_tap.get_frames_available()):
			peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	times.sort()
	print("Combat batches (us) p50=", times[9], " p95=", times[18], " max=", times[-1], " voices=", max_active, " peak=", peak)
	check(max_active >= 6 and max_active <= 14, "Sustained overlapping combat remains bounded")
	check(peak > 0.01 and peak < 0.82 and load_tap.get_discarded_frames() == 0, "Busy mix reaches Master with headroom and no capture loss")
	AudioServer.remove_bus_effect(0, index)


func check_audio_keyboard() -> void:
	var menu := sector.settings_menu
	await create_timer(0.1).timeout
	check(root.get_visible_rect().encloses(menu.panel.get_global_rect()), "Settings fit the minimum viewport")
	# Start at Back, as when a pilot opens settings from the connection menu.
	await tap_key(KEY_TAB)
	await tap_key(KEY_RIGHT)
	check(menu.tabs.current_tab == 1, "Keyboard selects the Audio page")
	var page := menu.tabs.get_current_tab_control()
	for control: Control in [menu.master, menu.music, menu.effects, menu.engines, menu.ambience, menu.dialogue, menu.night_mode, menu.mute]:
		await tap_key(KEY_TAB)
		check(control.has_focus() and page.get_global_rect().encloses(control.get_global_rect()), "Tab reaches an unclipped audio control")
		if control is HSlider:
			var original: float = control.value
			await tap_key(KEY_LEFT)
			check(control.value == original - 1.0, "Left adjusts " + control.accessibility_name)
			await tap_key(KEY_RIGHT)
		else:
			var original: bool = control.button_pressed
			await tap_key(KEY_SPACE)
			check(control.button_pressed != original, "Space toggles " + control.text)
			if control == menu.night_mode:
				await tap_key(KEY_SPACE)
	# The saved profile started muted. Leave it unmuted just for the preview.
	await tap_key(KEY_TAB)
	var preview := root.gui_get_focus_owner()
	check(preview is Button and preview.text == "Test sound" and page.get_global_rect().encloses(preview.get_global_rect()), "Test sound is visible and keyboard accessible")
	await tap_key(KEY_ENTER)
	check(sector.audio.last_played.has("ui_confirm"), "Enter plays the preview")
	menu.mute.button_pressed = true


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


func check_rocket_impacts(audio: FeedbackAudio) -> void:
	var combat := audio.combat
	combat.stop()
	var pilot := sector.player
	var point := pilot.position + Vector3(30, 0, -89)
	# Effects are off. Resolve in a different order than the launches.
	for i in 5:
		RocketEffect.spawn(sector, {"id": str(i), "index": i, "count": 5, "origin": pilot.position})
	RocketEffect.resolve(sector, "other", point, true)
	RocketEffect.resolve(sector, "3", point, true)
	RocketEffect.resolve(sector, "2", point, false)
	RocketEffect.resolve(sector, "1", point, true)
	check(combat.last_played.has("worldRdetonate") and combat.last_played.has("worldRcascade"), "Concurrent single and salvo resolutions keep their timbres")
	check(combat.salvo_expiry.size() == 2 and not combat.take_salvo("2"), "A miss also consumes its launch record")
	check(audio.voices.filter(func(v): return v.playing and "cascade" in v.stream.resource_path).size() == 1, "Overlapping rounds use one salvo voice")
	combat.salvo_expiry["4"] = 0
	check(not combat.take_salvo("4"), "Expired launch cannot color a later impact")
	for i in 160:
		combat.track_salvo(str(i))
	check(combat.salvo_expiry.size() == 128, "Unresolved launches stay bounded")
	combat.stop()
	check(combat.salvo_expiry.is_empty(), "Changing scene clears launches")
	combat.play("destruction", point, {"kind": "Siegebreaker", "diameter": 80.0})
	combat.play("laser", point, {"hostile": true, "incoming": true})
	combat.play("rocket_hit", point, {"salvo": true})
	check(audio.voices[1].volume_db > -3.0 and audio.voices[2].volume_db > -6.0, "A nearby capital does not suppress incoming fire and close detonations")


func check_impacts(audio: FeedbackAudio) -> void:
	var combat := audio.combat
	var point := sector.player.position + Vector3.FORWARD * 48.0
	combat.stop()
	var selected := {"focused": true, "source": 1}
	combat.play("hull", point, selected)
	var first := audio.voices[0]
	var gain := first.volume_db
	combat.last_played["targethull"] -= 420
	combat.play("hull", point, selected)
	var repeat := audio.voices[1]
	var level_before := repeat.volume_db
	check("tap" not in first.stream.resource_path and "hull_tap" in repeat.stream.resource_path and repeat.stream.get_length() < first.stream.get_length() * 0.5, "A volley damps the repeat, keeping the initial plate strike")
	combat.play("rocket_hit", point)
	combat.play("rocket", point)
	check(is_equal_approx(repeat.volume_db, level_before - 5.0) and is_equal_approx(first.volume_db, gain), "Simultaneous rockets open one pocket in repeated strikes only")
	combat.last_played["targethull"] -= 420
	combat.play("hull", point, selected)
	check("hull_tap" in audio.voices[4].stream.resource_path and audio.voices[4].volume_db < level_before - 4.0, "Impacts after a rocket share the pocket")
	selected.source = 2
	combat.play("hull", point, selected)
	check("tap" not in audio.voices[5].stream.resource_path, "A different selected ship has a full first strike")
	sector.player.hull = sector.player.max_hull * 0.1
	sector.player.present_impact(false, true)
	check(combat.last_played.has("nearhull_critical") and "hull_inner_tap" not in audio.voices[6].stream.resource_path, "Critical cockpit damage keeps the full strike")
	combat.stop()
	check(combat.rocket_until == 0 and combat.impact_source.is_empty(), "A stopped encounter leaves no impact history")


func check_score(audio: FeedbackAudio) -> void:
	var score := audio.score
	var cycle := score.battle.stream.get_length()
	check(is_equal_approx(cycle, 560.0) and is_equal_approx(score.pressure.stream.get_length(), cycle) and is_equal_approx(score.exploration.stream.get_length(), 2.0 * cycle), "Two exploration orchestrations cover exactly two battle and danger cycles")
	check(score.rest_depth(20.0) == 1.0 and score.rest_depth(224.0) == 0.0 and score.rest_depth(448.0) == 0.0, "Exploration rests leave the score joins intact")
	var endings := {}
	for map in [4, 5, 6, 6, 5, 4]:
		score.update(0.01, 0.0, 0.0, true, map, false)
		endings[score.accent.stream.resource_path] = true
		score.reward()
		check(score.accent.stream == score.victory_cue and score.cooldown > 5.0, "A reward cannot replace the gate coda")
	check(endings.size() == 6, "Each gate has a different return cadence")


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
	var bearing := sector.player.position.direction_to(source.position)
	source.velocity = bearing * -50.0
	space.update(0.01, sector, false, false)
	var approach := space.contact.pitch_scale
	source.velocity = bearing * 50.0
	space.update(0.01, sector, false, false)
	check(space.contact.pitch_scale < approach, "The same call falls in pitch as the source recedes")
	source.velocity = Vector3.ZERO
	source.hide()
	space.update(0.01, sector, false, false)
	check(not space.contact.playing, "A removed contact no longer discloses its position")
	source.show()
	var layers := {}
	for map: int in SectorMaps.MAPS:
		space._change_map(map)
		space.station_level = 0.0
		space._region(1.0, 0.0)
		var pitch := space.layer.pitch_scale
		space._region(1.0, 80.0)
		layers[space.layer.stream.resource_path] = true
		check(space.layer.playing and space.layer.stream.loop and space.layer.stream.get_length() > 35.0 and space.layer.pitch_scale > pitch, "Independent regional motion survives between calls")
	check(layers.size() == SectorMaps.MAPS.size(), "Each sector has a different second layer")
	space._change_map(sector.map_id)
