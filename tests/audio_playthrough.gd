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
	sector.offline = take in ["console", "interrupt", "cargo"]
	root.add_child(sector)
	Engine.max_fps = 60 # Settings at startup can clear --max-fps.
	audio = sector.audio
	audio.combat.rng.seed = 1313
	audio.space.rng.seed = 2017
	rate = int(AudioServer.get_mix_rate())
	tap.buffer_length = 56.0
	AudioServer.add_bus_effect(0, tap)
	sector.set_physics_process(sector.offline or take == "hunt")
	await create_timer(0.35).timeout
	tap.clear_buffer()
	mark("start " + take)
	match take:
		"hunt": await hunt()
		"cargo": await cargo()
		"console": await console()
		"interrupt": await interrupt()
		"combat": await combat()
		"space": await space()
		"score": await score()
		"crossfire": await crossfire()
		"sweep": await sweep()
		"cruise": await cruise()
		"exchange": await exchange()
		"regions": await regions()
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


func cargo() -> void:
	await wait_for_station()
	if failures:
		return
	var server := sector.session.local_authority.server
	sector.session.launch()
	for tick in 180:
		if not sector.preflight:
			break
		await process_frame
	check(not sector.preflight, "Launch acknowledged")
	await create_timer(2.0).timeout
	var ship: Pilot = server.session.ships.values()[0]
	# Collect two boxes together through the offline authority, then a later pickup.
	for count: int in [2, 1]:
		mark("collect %d boxes" % count)
		var before: int = audio.last_played.get("cargo", -1)
		for i in count:
			server.loot.next_id += 1
			server.loot.change(server.loot.next_id, {"position": ship.position, "resources": {"prometium": 1}, "ttl": 30.0})
		await create_timer(1.7).timeout
		check(audio.last_played.get("cargo", -1) > before, "Confirmed offline pickup sounds")
	check(sector.cargo.get("prometium") == 3, "All three boxes arrived")


func crossfire() -> void:
	# Repeat a deterministic overlap three times. Keep flying and firing
	# through each capital's tail, including the terminal breakup.
	sector.settings.effects_quality = 0
	var pilot := sector.player
	pilot.velocity = Vector3.FORWARD * 36.0
	var enemy := sector.alien
	enemy.position = pilot.position + Vector3(30, 4, -96)
	sector.select_target(enemy)
	for kind in ["Mothership", "Siegebreaker", "Ascendant"]:
		mark(kind + " approach")
		enemy.kind = kind
		for beat in 32:
			if beat % 2 == 0:
				sector.on_laser(pilot.position - pilot.basis.z * 3.0, enemy.position, false, pilot)
			if beat % 4 == 1:
				var x := 85 if beat % 8 == 1 else -85
				SectorVisuals.laser(sector, pilot.position + Vector3(x, 0, -55), pilot.position, true)
			if beat in [4, 8, 12, 16, 20, 24]:
				enemy.present_impact(beat < 12, true, beat == 8)
			if beat in [6, 12, 18]:
				mark("shield" if beat == 6 else "shield break + rockets" if beat == 12 else "hull")
				pilot.present_impact(beat < 18, true, beat == 12)
			if beat in [12, 16, 20]:
				for side in [-1, 1]:
					audio.play("rocket_hit", pilot.position + Vector3(46 * side, 0, -70))
			if beat == 14:
				mark(kind + " breakup")
				SectorVisuals.explosion(sector, enemy.position, SectorVisuals.alien_diameter(kind), enemy)
			await create_timer(0.18).timeout
		await create_timer(1.0).timeout


func exchange() -> void:
	# Same contact timing for each cartridge. Include both orderings of
	# rocket and damage requests in the same frame.
	sector.settings.effects_quality = 0
	var origin := sector.player.position
	var target := sector.alien
	target.position = origin + Vector3(44, 0, -78)
	sector.select_target(target)
	for ammo in ["x1", "x2", "x3", "x4"]:
		mark(ammo)
		for i in 16:
			SectorVisuals.laser(sector, origin, target.position, false, ammo, true)
			if i == 4:
				mark("rocket before shield")
				audio.play("rocket_hit", target.position)
			target.present_impact(i < 8, true, i == 7)
			if i % 2 == 1:
				sector.player.present_impact(i < 10, true, i == 9)
			if i == 12:
				mark("rocket after plate")
				audio.play("rocket_hit", target.position)
			await create_timer(0.31).timeout
		await create_timer(1.3).timeout


func regions() -> void:
	# No incidental calls. Compare the layers between encounters at cruise.
	for map in 7:
		mark(SectorMaps.code(map))
		sector.player.map_id = map
		sector.activate_map(map)
		sector.player.position = SectorMaps.origin(map) + Vector3.RIGHT * 350.0
		sector.player.velocity = Vector3.FORWARD * 36.0
		await process_frame
		audio.space.call_delay = 60.0
		audio.space.event_delay = 60.0
		await create_timer(6.6).timeout


func sweep() -> void:
	audio.music = 0.0
	audio.ambience = 0.0
	audio.apply_preferences()
	sector.preflight = true
	var heard := 0
	for i in 12:
		var before: int = audio.last_played.get("ui_hover", -1)
		audio.play_ui("ui_hover")
		heard += int(audio.last_played.get("ui_hover", -1) != before)
		await create_timer(0.13).timeout
	mark("%d hover sounds" % heard)
	mark("purchase")
	audio.play_ui("purchase")
	await create_timer(0.09).timeout
	mark("refusal")
	audio.play_ui("ui_error")
	await create_timer(0.17).timeout
	mark("confirmation")
	audio.play_ui("ui_confirm")
	check(audio.ui_voices[2].playing and audio.ui_voices[2].stream == audio.clips["receipt"], "Receipt finishes through overlapping responses")
	await create_timer(1.5).timeout


func cruise() -> void:
	var pilot := sector.player
	pilot.ship_model = "defcom"
	pilot.map_id = 3
	sector.activate_map(3)
	pilot.position = SectorMaps.origin(3)
	pilot.velocity = Vector3.FORWARD * 36.0
	var source := sector.alien
	source.show()
	source.alive = true
	audio.space.call_delay = 1.0
	for tick in 450:
		var phase := tick * 0.050
		source.position = pilot.position + Vector3(105.0 * sin(phase - 1.25), 0.0, -56.0)
		if tick == 105 or tick == 300:
			mark("boost")
			pilot.boosting = true
			pilot.velocity = Vector3.FORWARD * 79.0
		elif tick == 138 or tick == 339:
			mark("release")
			pilot.boosting = false
			pilot.velocity = Vector3.FORWARD * 36.0
		await create_timer(0.095).timeout


func wait_for_station() -> void:
	var session := sector.session
	for tick in 360:
		if session.active and session.received_snapshot and not session.combat.inventory.is_empty():
			break
		await process_frame
	check(session.local and sector.preflight and session.active, "Offline pilot docked")


func interrupt() -> void:
	await wait_for_station()
	if failures:
		return
	var session := sector.session
	for mode in ["before cut", "after cut", "death", "disconnect"]:
		session.launch()
		for i in 180:
			if not sector.preflight:
				break
			await process_frame
		if not rendered:
			BayDeparture.play(sector)
		mark("departure")
		var threshold := BayDeparture.CUT + 0.05 if mode == "after cut" else BayDeparture.CUT - 0.065
		while sector.departure != null and sector.departure.elapsed < threshold:
			await process_frame
		if sector.departure == null:
			check(false, "Sequence ended before requested interruption")
			return
		mark("%s at camera %.3f" % [mode, sector.departure.elapsed])
		match mode:
			"death":
				# Hold one lethal presentation frame without changing the saved pilot.
				sector.player.alive = false
				await process_frame
				sector.player.alive = true
			"disconnect":
				session.disconnect_session("Test disconnect", false)
			_:
				sector.departure.finish()
		await create_timer(0.36).timeout
		check(sector.departure == null and not audio.transition.playing, "Flyby ends on " + mode)
		if session.active:
			session.quit_to_menu()
			await create_timer(2.6).timeout


func console() -> void:
	var session := sector.session
	await wait_for_station()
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
	audio.engines = 0.0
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
		SectorVisuals.laser(sector, origin, enemy.position, false, ammo, true)
		await create_timer(0.68).timeout
	for count: int in [1, 5]:
		mark("rocket x%d" % count)
		var muzzle := origin - pilot.basis.z * 3.0 - pilot.basis.x * (count - 1) * 0.6
		var id := "test-%d" % count
		RocketEffect.spawn(sector, {"id": id, "index": 0, "count": count, "origin": muzzle})
		await create_timer(0.48).timeout
		RocketEffect.resolve(sector, id, enemy.position, true)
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
	audio.engines = 1.0
	audio.apply_preferences()
	for i in 28:
		for side in [-1, 1]:
			var point := origin + Vector3(60 * side, 0, -80)
			SectorVisuals.laser(sector, point, origin, true)
			audio.play("rocket_hit", point)
			audio.play("destruction", point, {"diameter": 18.0})
		pilot.present_impact(i % 3 != 0, true)
		SectorVisuals.laser(sector, origin, enemy.position, false, "x1", true)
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
