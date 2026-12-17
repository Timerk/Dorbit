extends "res://tests/flight_playthrough.gd"
## Rendered close-range feedback gallery using real shot validation and damage.


func snapshot(label: String) -> void:
	if not rendered:
		return
	# Capture a consistent 50 ms phase, even if shader compilation stalls a frame.
	var tweens := get_processed_tweens()
	for tween: Tween in tweens:
		tween.pause()
		tween.custom_step(0.05)
	await process_frame
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://build/validation")
	DirAccess.make_dir_recursive_absolute(directory)
	root.get_texture().get_image().save_png(directory.path_join(label + ".png"))
	for tween: Tween in tweens:
		if tween.is_valid():
			tween.play()


func run() -> void:
	var continuous := "--encounter" in OS.get_cmdline_user_args()
	setup_encounter(1 if continuous else 0)
	if continuous:
		await encounter()
		return
	await gallery()


func setup_encounter(slot: int) -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	flight_replay_running = true
	sector.set_physics_process(false)
	sector.set_paused(false)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	sector.show_performance = false
	for enemy: Alien in sector.aliens.values():
		if enemy != sector.aliens[slot]:
			enemy.alive = false
			enemy.respawn = 60.0
			enemy.hide()
	sector.player.position = Vector3(200, 100, 50)


## Background launcher with --fixed-fps 60 --script res://tests/combat_effects_playthrough.gd
## ++ --encounter [--near|--reverse|--bright] [--low|--off] [--load]. Step the MJPEG at 60 fps.
## Add --frame=N for one lossless PNG instead of recording the entire clip.
## Load is a separate uncaptured run without --fixed-fps, adding synthetic crossfire.
func encounter() -> void:
	var args := OS.get_cmdline_user_args()
	var load_test := "--load" in args
	var frame := -1
	for option in args:
		if option.begins_with("--frame="):
			frame = int(option.get_slice("=", 1))
	var player := sector.player
	var scout := sector.aliens[1]
	var size := Vector2i(1280, 800)
	sector.settings.effects_quality = 0 if "--off" in args else (1 if "--low" in args else 2)
	sector.settings.reduce_motion = "--low" in args
	sector.apply_graphics(false)
	root.size = size
	DisplayServer.window_set_size(size)
	player.position = Vector3(500, 350, 600)
	player.rotation.y = PI if "--reverse" in args else 0.0
	if "--bright" in args:
		player.rotation = Vector3(0.22, 1.04, 0)
	var offset := Vector3(-48, -22, -134) if "--reverse" in args else Vector3(47, 12, -156)
	scout.position = player.position + player.basis * (Vector3(-19, 3, -45) if "--near" in args else offset)
	scout.home_position = scout.position
	scout.look_at(player.position)
	player.ammo_type = "x3"
	player.ammo["x3"] = 100
	sector.select_target(scout)
	await create_timer(1.0).timeout
	var output: FileAccess
	if rendered and not load_test:
		DirAccess.make_dir_recursive_absolute("res://build/validation")
		if frame < 0:
			output = FileAccess.open("res://build/validation/encounter.mjpg", FileAccess.WRITE)
			check(output != null, "Open encounter video")
	if load_test:
		Engine.max_fps = 0
	print("Encounter ", RenderingServer.get_current_rendering_method(), " ", RenderingServer.get_video_adapter_name(), " ", root.size, " quality ", sector.settings.effects_quality)
	seed(1234)
	scout.shot_cooldown = 0.32 if "--reverse" in args else 0.56
	var start := Engine.get_physics_frames()
	for ship: SpaceShip in [player, scout]:
		ship.damaged.connect(func(victim: SpaceShip, attacker: SpaceShip):
			print(Engine.get_physics_frames() - start, " ", "pilot" if attacker == player else "scout", " fired, target S/H ", victim.shield, "/", victim.hull))
	sector.set_physics_process(true)
	var previous := Time.get_ticks_usec()
	var next := 30
	while Engine.get_physics_frames() - start < 330:
		var tick := Engine.get_physics_frames() - start
		if tick >= 20 and scout.alive:
			sector.auto_fire = true
		if load_test and tick >= next:
			next += 6
			for index in range(10):
				SectorVisuals.laser(sector, player.position + Vector3(index - 5, 2, -4), scout.position, index % 2 == 0)
				SectorVisuals.impact(scout, scout.position, true, true)
		if output != null:
			await RenderingServer.frame_post_draw
			output.store_buffer(root.get_texture().get_image().save_jpg_to_buffer(0.94))
		elif tick == frame and rendered and not load_test:
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png("res://build/validation/frame-%d.png" % tick) == OK, "Save encounter frame")
		await process_frame
		var now := Time.get_ticks_usec()
		if load_test and tick >= 60:
			frame_times.append((now - previous) / 1000.0)
		previous = now
	if output != null:
		output.close()
	if not frame_times.is_empty():
		frame_times.sort()
		print("Load ms n/median/p95/p99 ", frame_times.size(), " ", frame_times[frame_times.size() >> 1], " ", frame_times[int(frame_times.size() * 0.95)], " ", frame_times[int(frame_times.size() * 0.99)])
	check(sector.kills == 1 and player.alive, "Encounter ends with a Scout kill")
	check(sector.loot.is_presented(sector.loot.next_id), "Loot revealed")
	flight_replay_running = false
	sector.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


func gallery() -> void:
	sector.alien.position = sector.player.position + Vector3(14, 2, -32)
	sector.alien.home_position = sector.alien.position
	sector.alien.rotation = Vector3.ZERO
	sector.select_target(sector.alien)
	sector.auto_fire = true
	sector.weapon_status = ""
	# Warm the effect shaders before timing the brief impacts for screenshots.
	SectorVisuals.laser(sector, sector.player.position, sector.alien.position, false)
	SectorVisuals.impact(sector.alien, sector.alien.position, true, true)
	SectorVisuals.explosion(sector, sector.alien.position)
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
	# Exercise the real Pilot signal path and capture each cartridge's firing color.
	root.size = Vector2i(1440, 900)
	root.content_scale_size = root.size
	await create_timer(0.2).timeout
	for kind: String in Ammunition.TYPES:
		sector.player.ammo_type = kind
		sector.player.ammo[kind] = 10
		sector.player.shot_cooldown = 0.0
		sector.alien.reset_health()
		check(sector.player.try_fire(sector.alien), "Gallery fires " + kind + " through the pilot signal")
		await snapshot("ammo-laser-" + kind)
		await create_timer(0.45).timeout
	sector.player.ammo_type = "x1"
	for size in [Vector2i(1440, 900), Vector2i(960, 600)]:
		root.size = size
		root.content_scale_size = size
		await create_timer(0.4).timeout
		if rendered:
			check(root.get_texture().get_size() == Vector2(size), "Gallery uses the requested render resolution")
		sector.alien.reset_health()
		sector.alien.shield_absorption = 1.0
		sector.player.shot_cooldown = 0.0
		check(sector.player.try_fire(sector.alien), "Gallery shield shot uses actual firing validation")
		await snapshot("combat-laser-shield-%d" % size.x)
		await create_timer(0.45).timeout
		sector.alien.shield = 0.0
		sector.player.shot_cooldown = 0.0
		check(sector.player.try_fire(sector.alien), "Gallery hull shot uses actual firing validation")
		await snapshot("combat-laser-hull-%d" % size.x)
		await create_timer(0.45).timeout
		SectorVisuals.laser(sector, sector.alien.position, sector.player.position, true)
		SectorVisuals.impact(sector.player, sector.player.position, true, true)
		await snapshot("combat-hostile-%d" % size.x)
		await create_timer(0.45).timeout
		sector.alien.take_damage(sector.alien.hull + 1.0, sector.player)
		check(not sector.alien.alive and sector.kills > 0, "Gallery destruction uses the actual death and reward path")
		check(not sector.loot.is_presented(sector.loot.next_id), "Gallery loot stays hidden throughout destruction")
		await snapshot("combat-destruction-%d" % size.x)
		await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
		check(sector.loot.is_presented(sector.loot.next_id), "Gallery loot appears after destruction ends")
		await snapshot("combat-loot-%d" % size.x)
		sector.loot.clear()
	root.size = Vector2i(1440, 900)
	root.content_scale_size = Vector2i(1440, 900)
	await create_timer(0.2).timeout
	# Use the same camera and wreck position so the size comparison is unambiguous.
	for slot in [1, 4]:
		var enemy: Alien = sector.aliens[slot]
		enemy.reset_health()
		enemy.position = sector.alien.position
		enemy.home_position = enemy.position
		enemy.shield = 0.0
		enemy.take_damage(enemy.hull + 1.0, sector.player)
		check(not sector.loot.is_presented(sector.loot.next_id), enemy.kind + " loot stays hidden during its scaled explosion")
		await snapshot("combat-destruction-%s-1440" % enemy.kind.to_lower())
		await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
		sector.loot.clear()
	flight_replay_running = false
	sector.queue_free()
	await process_frame
	print("Combat gallery: %d failures" % failures)
	quit(0 if failures == 0 else 1)
