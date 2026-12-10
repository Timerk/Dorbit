extends "res://tests/encounter_test.gd"
## Rendered flight HUD captures in combat for visual review; writes PNGs to
## build/validation/hud as WebP. Requires a rendered window:
## godot --path . --script res://tests/hud_combat_gallery.gd -- [--hud-size=1920x1080]

const OUTPUT := "res://build/validation/hud"

var pixels := Vector2i(1920, 1080)


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	# Lossy WebP keeps documentation captures well under the repository image budget.
	root.get_texture().get_image().save_webp(OUTPUT.path_join(label + ".webp"), true, 0.86)


func wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The HUD gallery requires a rendered window")
		quit(1)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hud-size="):
			var parts := argument.get_slice("=", 1).split("x")
			pixels = Vector2i(int(parts[0]), int(parts[1]))
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	sector.settings.configure_input()
	sector.show_performance = false
	sector.toast_time = 0
	root.size = pixels
	root.content_scale_size = pixels
	DisplayServer.window_set_size(pixels)
	await sync_physics()
	var player := sector.player
	var hud := sector.hud
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
	sector.session.active = true
	for kind: String in HuntingContracts.OFFERS:
		sector.active_contracts[kind] = HuntingContracts.accept(kind)
	sector.active_contracts["scout"]["progress"] = 2
	# Combat: a locked alien ahead, taking automatic fire.
	player.position = Vector3(500, 350, 600)
	var enemy: Alien = sector.aliens[1]
	enemy.position = player.position + Vector3(14, 5, -78)
	player.look_at(enemy.position + Vector3(-30, -14, 0))
	enemy.look_at(player.position)
	enemy.home_position = enemy.position
	var second: Alien = sector.aliens[2] if sector.aliens.has(2) else null
	if second != null:
		second.position = player.position + Vector3(-70, -12, -210)
		second.home_position = second.position
	sector.select_target(enemy)
	sector.auto_fire = true
	player.shield = player.max_shield * 0.62
	player.energy = 74.0
	player.velocity = -player.global_basis.z * 46.0
	sector.notify("Scout destroyed / +140 CR")
	await wait(1.4)
	hud.intro_time = FlightHud.INTRO_TIME
	for shot in range(5):
		sector.weapon_status = ""
		SectorVisuals.laser(sector, player.global_position - player.global_basis.z * 3.0 + Vector3(0, -0.4, 0), enemy.global_position, false)
		enemy.take_damage(player.laser_damage * (1.0 + 0.3 * (shot % 2)), player)
		if second != null and shot == 2:
			second.take_damage(90.0, null)
		await wait(0.13)
	await capture("hud-combat-%d" % pixels.x)
	# Under fire: shields broken, hull critical and a new notice sliding in.
	await wait(1.2)
	player.shield = 120.0
	player.hull = player.max_hull * 0.34
	await wait(0.3)
	player.take_damage(player.shield / maxf(player.shield_absorption, 0.01) + player.max_hull * 0.08, enemy)
	SectorVisuals.laser(sector, enemy.global_position, player.global_position, true)
	sector.notify("Shields down / return to Outpost 01 to repair")
	sector.select_target(null)
	sector.select_target(enemy)
	sector.auto_fire = true
	sector.weapon_status = ""
	await wait(0.16)
	await capture("hud-critical-%d" % pixels.x)
	# Launch entrance, part-way through.
	player.hull = player.max_hull
	player.shield = player.max_shield
	hud.intro_time = 0.0
	await wait(0.32)
	await capture("hud-entrance-%d" % pixels.x)
	sector.queue_free()
	await process_frame
	quit(0)
