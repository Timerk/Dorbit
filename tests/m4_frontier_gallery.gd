extends "res://tests/map_art_review.gd"
## Additional Frontier views through the player camera. Use the same arguments as
## map_art_review.gd. Pass --flight for the M2 arrival run at 82 m/s, sampled at
## one-second intervals. The ship follows a controlled path with physics paused.

const MAP := 3


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The Frontier gallery needs a rendered viewport")
		quit(1)
		return
	var preset := "Ultra"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--art-output="):
			output = argument.trim_prefix("--art-output=")
		elif argument.begins_with("--views="):
			wanted = argument.trim_prefix("--views=").split(",")
		elif argument.begins_with("--preset="):
			preset = argument.trim_prefix("--preset=").capitalize()
	DirAccess.make_dir_recursive_absolute(output)
	root.content_scale_size = Vector2i(1600, 900)
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.settings.apply_preset(GameSettings.PRESET_NAMES.find(preset))
	sector.apply_graphics(false)
	root.size = root.content_scale_size
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.player.map_id = MAP
	sector.activate_map(MAP)
	sector.hud.visible = "--hud" in OS.get_cmdline_user_args()
	await frames(30)
	var origin := SectorMaps.origin(MAP)
	var enemies := {}
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
		enemy.position = origin + Vector3.DOWN * 1800
		enemies[enemy.kind] = enemy
	if "--flight" in OS.get_cmdline_user_args():
		await approach(origin)
	else:
		var hub := origin + ExpeditionSites.HUBS[MAP]
		var glass := origin + (Frontier.SET_PIECE[0][1] as Vector3)
		var span := origin + Frontier.SPAN
		var lit := glass + Vector3(202, 89, -180)
		await capture("glass", MAP, lit, glass)
		if "no-sun" in wanted:
			var sun := sector.get_node("Sun") as DirectionalLight3D
			var energy := sun.light_energy
			sun.light_energy = 0.0
			await capture("no-sun", MAP, lit, glass)
			sun.light_energy = energy
		await capture("shadow", MAP, glass + Vector3(-159, 104, 181), glass)
		await capture("break", MAP, span + Vector3(-176, 138, 220), span + Vector3(80, 84, 100))
		await capture("reverse", MAP, span + Vector3(355, -176, -43), span)
		await capture("underside", MAP, span + Vector3(107, -394, 185), span)
		await capture("meridian", MAP, hub + Vector3(225, 125, -825), hub)
		var reeds := hub + Vector3(-805, 80, -191)
		await capture("reeds", MAP, reeds + Vector3(75, 58, -400), reeds)
		for slot in ExpeditionSites.SLOTS:
			var site := origin + (ExpeditionSites.CATALOG[MAP][slot][1] as Vector3)
			await capture("survey-%d" % slot, MAP, site + Vector3(37, 18, 54), site + ExpeditionSites.ART_OFFSET)
		await combat(origin, enemies)
	sector.queue_free()
	await process_frame
	quit()


func combat(origin: Vector3, enemies: Dictionary) -> void:
	var pose := origin + Vector3(0, 0, 20)
	var focus := pose + Vector3(520, 305, -1000)
	sector.set_paused(false)
	sector.player.position = pose
	sector.player.look_at(focus)
	await frames(20)
	var eye := sector.player.camera.global_basis
	for distance: float in [90.0, 200.0]:
		for kind: String in ["Ravager", "Overlord"]:
			var enemy: Alien = enemies[kind]
			var side := -1.0 if kind == "Ravager" else 1.0
			enemy.position = pose + (eye * Vector3(side * 0.33, 0.19, -1)).normalized() * distance
			enemy.look_at(pose)
			print(kind, " range ", enemy.position.distance_to(pose))
		await capture("combat-%d" % int(distance), MAP, pose, focus)


func approach(origin: Vector3) -> void:
	var start := SectorMaps.arrival(MAP, 1, 2)
	sector.set_paused(false)
	sector.player.position = start
	sector.player.look_at(origin)
	await frames(20)
	var elapsed := 0.0
	var next := 0
	while elapsed * 82.0 < start.distance_to(origin):
		sector.player.position = start.move_toward(origin, elapsed * 82.0)
		if elapsed >= next:
			await RenderingServer.frame_post_draw
			var path := output.path_join("m4-flight-%02d.png" % next)
			if root.get_texture().get_image().save_png(path) != OK:
				push_error("Cannot save flight capture")
				quit(1)
				return
			next += 1
		await process_frame
		elapsed += sector.get_process_delta_time()
