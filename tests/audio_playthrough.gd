extends "res://tests/flight_playthrough.gd"
## Silent listening reel. Use --headless --audio-driver Dummy with an isolated
## profile and -- --mix-audio --take=hunt (or console, combat, space, score).
## Writes a stereo float WAV to user:// and prints sample-clock timecodes.

var tap := AudioEffectCapture.new()
var rate: int
var audio: FeedbackAudio
var take := "hunt"
var max_combat := 0


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if AudioServer.get_driver_name() != "Dummy" or "--mix-audio" not in args:
		push_error("Capture requires Dummy and --mix-audio")
		quit(1)
		return
	for argument in args:
		if argument.begins_with("--take="):
			take = argument.trim_prefix("--take=")
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	sector.offline = take == "console"
	root.add_child(sector)
	Engine.max_fps = 60 # Settings at startup can clear --max-fps.
	audio = sector.audio
	audio.combat.rng.seed = 1313
	audio.space.rng.seed = 2017
	rate = int(AudioServer.get_mix_rate())
	tap.buffer_length = 56.0
	AudioServer.add_bus_effect(0, tap)
	sector.set_physics_process(take in ["hunt", "console"])
	await create_timer(0.35).timeout
	tap.clear_buffer()
	mark("start " + take)
	match take:
		"hunt": await hunt()
		"console": await console()
		"combat": await combat()
		"space": await space()
		"score": await score()
		_:
			failures += 1
			push_error("Unknown take")
	if failures == 0:
		save_wav()
	AudioServer.remove_bus_effect(0, 0)
	sector.queue_free()
	await create_timer(0.25).timeout
	quit(0 if failures == 0 else 1)


func mark(label: String) -> void:
	print("%7.3fs  %s" % [tap.get_frames_available() / float(rate), label])


func _process(delta: float) -> bool:
	if is_instance_valid(audio):
		var active := 0
		for voice in audio.voices:
			active += int(voice.playing)
		max_combat = maxi(max_combat, active)
	return super(delta)


func save_wav() -> void:
	check(tap.get_discarded_frames() == 0, "No audio dropped")
	var data := tap.get_buffer(tap.get_frames_available()).to_byte_array()
	check(data.size() > rate * 8, "At least one second of output")
	var path := ProjectSettings.globalize_path("user://" + take + ".wav")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("RIFF".to_ascii_buffer())
	file.store_32(36 + data.size())
	file.store_buffer("WAVEfmt ".to_ascii_buffer())
	file.store_32(16)
	file.store_16(3) # IEEE float, retaining over-range peaks for measurement.
	file.store_16(2)
	file.store_32(rate)
	file.store_32(rate * 8)
	file.store_16(8)
	file.store_16(32)
	file.store_buffer("data".to_ascii_buffer())
	file.store_32(data.size())
	file.store_buffer(data)
	file.close()
	print("WAV=%s frames=%d discarded=%d peak_combat_voices=%d" % [path, data.size() / 8, tap.get_discarded_frames(), max_combat])


func hunt() -> void:
	# Use the live integration replay's input, flight physics and combat rules.
	flight_replay_running = true
	var enemy := sector.aliens[1]
	enemy.home_position = Vector3(-85, 8, -240)
	enemy.position = enemy.home_position
	await create_timer(1.0).timeout
	await target_with_tab(enemy)
	mark("engage")
	await press(KEY_SPACE)
	await hunt_selected()
	mark("kill and reward")
	check(sector.kills == 1 and sector.player.alive, "Hunt succeeds")
	await create_timer(5.5).timeout
	flight_replay_running = false


func console() -> void:
	var session := sector.session
	for tick in 360:
		if session.active and session.received_snapshot and not session.combat.inventory.is_empty():
			break
		await process_frame
	check(session.local and sector.preflight and session.active, "Offline pilot docked")
	if failures:
		return
	mark("station")
	await create_timer(1.3).timeout
	sector.main_menu.fx.audio_cue("ui_hover")
	await create_timer(0.35).timeout
	sector.main_menu.fx.audio_cue("ui_click")
	await create_timer(0.45).timeout
	sector.main_menu.fx.audio_cue("ui_error")
	await create_timer(0.9).timeout
	# Buy through the real loopback request and revision-checked receipt.
	var server := session.local_authority.server
	var id: int = server.session.ships.keys()[0]
	server.session.save_balances({id: 10000})
	server.session.combat.records[id]["credits"] = 10000
	server.session.combat.publish_inventory(id)
	await create_timer(0.45).timeout
	mark("purchase")
	sector.shop.purchase("laser")
	await create_timer(1.5).timeout
	check(audio.last_played.has("purchase"), "Received an authoritative transaction")
	for mode in ["full", "interrupted", "short"]:
		session.launch()
		for tick in 180:
			if not sector.preflight:
				break
			await process_frame
		check(not sector.preflight, "Launch acknowledged")
		mark("launch " + mode)
		# The ordinary headless client skips the camera. Exercise it explicitly
		# after the same server acknowledgement as the rendered client.
		if mode != "short":
			BayDeparture.play(sector)
		await process_frame
		check(audio.scene == ("release" if mode == "short" else "departure"), "Menu transition follows the selected launch shot")
		await create_timer(0.73 if mode == "interrupted" else 4.1 if mode == "full" else 1.0).timeout
		if mode == "interrupted" and sector.departure != null:
			mark("skip")
			sector.departure.finish()
			await create_timer(0.78).timeout
			check(not audio.transition.playing, "Flyby ends on skip")
		mark("dock request")
		session.quit_to_menu()
		await create_timer(2.6).timeout
		check(sector.preflight and audio.scene == "dock", "Docking acknowledged")


func combat() -> void:
	audio.music = 0.0
	audio.ambience = 0.0
	audio.master = 1.0
	audio.effects = 1.0
	audio.apply_preferences()
	sector.settings.effects_quality = 0
	var pilot := sector.player
	var origin := pilot.position
	var enemy := sector.alien
	enemy.position = origin + Vector3(68, 0, -89)
	sector.select_target(enemy)
	for ammo: String in ["x1", "x2", "x3", "x4"]:
		mark(ammo)
		SectorVisuals.laser(sector, origin, enemy.position, false, ammo)
		await create_timer(0.68).timeout
	for count in [1, 5]:
		mark("rocket x%d" % count)
		RocketEffect.spawn(sector, {"index": 0, "count": count, "origin": origin})
		await create_timer(0.48).timeout
		RocketEffect.resolve(sector, "", enemy.position, true)
		await create_timer(1.2).timeout
	for cue in ["shield", "break", "hull"]:
		mark(cue)
		pilot.present_impact(cue != "hull", true, cue == "break")
		await create_timer(1.02).timeout
	for kind in ["Scout", "Heavy", "Mothership", "Siegebreaker", "Ascendant"]:
		mark(kind)
		enemy.kind = kind
		SectorVisuals.explosion(sector, enemy.position, SectorVisuals.alien_diameter(kind), enemy)
		await create_timer(3.9).timeout
	mark("full mix stress")
	audio.music = 1.0
	audio.ambience = 1.0
	audio.apply_preferences()
	for i in 28:
		for side in [-1, 1]:
			var point := origin + Vector3(60 * side, 0, -80)
			SectorVisuals.laser(sector, point, origin, true)
			audio.play("rocket_hit", point)
			audio.play("destruction", point, {"diameter": 18.0})
		pilot.present_impact(i % 3 != 0, true)
		SectorVisuals.laser(sector, origin, enemy.position, false)
		await create_timer(0.145).timeout
	await create_timer(3.0).timeout


func space() -> void:
	audio.music = 0.0
	audio.apply_preferences()
	sector.preflight = true
	await create_timer(7.5).timeout
	sector.preflight = false
	sector.player.position = SectorMaps.gate_position(0, 1) + Vector3(25, 0, 0)
	mark("gate approach")
	await create_timer(3.3).timeout
	mark("confirmed transit")
	sector.session.request_jump()
	await create_timer(2.8).timeout
	for map in range(1, 7):
		mark(SectorMaps.code(map))
		sector.player.map_id = map
		sector.activate_map(map)
		sector.player.position = SectorMaps.origin(map)
		sector.alien.position = sector.player.position + Vector3(-90, 0, -100)
		sector.alien.show()
		sector.alien.alive = true
		audio.space.call_delay = 1.4
		await create_timer(5.4).timeout


func score() -> void:
	# Controlled client inputs to the score director, with effects muted.
	audio.effects = 0.0
	audio.apply_preferences()
	await create_timer(7.0).timeout
	mark("combat")
	sector.session.combat.gate_summary = {"gate": "vashar", "map": 4, "phase": "fighting",
		"active": true, "open": true, "wave": 7, "waves": 7, "lives": 2, "entered": true, "builder": "Pilot", "pilots": 1}
	sector.player.map_id = 4
	sector.activate_map(4)
	await create_timer(6.6).timeout
	mark("critical")
	sector.player.hull *= 0.1
	await create_timer(6.7).timeout
	mark("victory")
	sector.session.combat.gate_summary.phase = "victory"
	await create_timer(12.0).timeout
	check(not audio.score.accent.playing, "Victory coda plays once")
