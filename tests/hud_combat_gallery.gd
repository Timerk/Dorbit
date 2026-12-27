extends "res://tests/encounter_test.gd"
## Rendered flight HUD captures in combat for visual review, saved as WebP in
## build/validation/hud. Requires a rendered window.
## godot --path . --script res://tests/hud_combat_gallery.gd -- [--hud-size=1920x1080] [--hud-stretch]
## --hud-stretch keeps the 1440 x 900 UI base, as players see at other window sizes,
## and checks that glass plates line up with their notices on screen.
## --hud-scale=1.3 applies a HUD scale step (HudScale.STEPS).
## --gallery-preset=low|medium|high|ultra matches the flight gallery and adds a filename suffix.

const OUTPUT := "res://build/validation/hud"

var pixels := Vector2i(1920, 1080)
var stretch := false
## HUD scale step (HudScale.STEPS) and the filename suffix for these options.
var hud_step := HudScale.AUTO
var tag := ""


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	# Lossy WebP keeps documentation captures well under the repository image budget.
	var frame := root.get_texture().get_image()
	check(frame.get_size() == pixels, "Expected %s for %s but captured %s" % [pixels, label, frame.get_size()])
	check(frame.save_webp(OUTPUT.path_join(label + ".webp"), true, 0.86) == OK, "Save " + label)


func wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
		# A large window can lose focus, which opens the flight menu; captures stay in flight.
		if is_instance_valid(sector) and (sector.paused or sector.session.menu.visible):
			var firing := sector.auto_fire or sector.paused
			sector.session.menu.hide()
			sector.set_paused(false)
			sector.auto_fire = firing


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The HUD gallery requires a rendered window")
		quit(1)
		return
	var preset := -1
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--gallery-preset="):
			preset = GameSettings.PRESET_NAMES.find(argument.get_slice("=", 1).capitalize())
			if preset < 0:
				push_error("Unknown gallery preset: " + argument)
				quit(1)
				return
		if argument.begins_with("--hud-size="):
			var parts := argument.get_slice("=", 1).split("x")
			pixels = Vector2i(int(parts[0]), int(parts[1]))
		stretch = stretch or argument == "--hud-stretch"
		if argument.begins_with("--hud-scale="):
			hud_step = float(argument.get_slice("=", 1))
	tag = ("-stretch" if stretch else "") + ("" if hud_step == HudScale.AUTO else "-scale%d" % roundi(hud_step * 100))
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	if preset >= 0:
		sector.settings.apply_preset(preset)
		sector.apply_graphics(false)
		tag += "-" + GameSettings.PRESET_NAMES[preset].to_lower()
	print("HUD renderer: %s, preset %d" % [GameSettings.active_renderer(), sector.settings.preset_index()])
	sector.settings.configure_input()
	sector.settings.hud_scale = hud_step
	sector.show_performance = false
	sector.toast_time = 0
	root.size = pixels
	if not stretch:
		root.content_scale_size = pixels
	DisplayServer.window_set_size(pixels)
	await sync_physics()
	var player := sector.player
	var hud := sector.hud
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
	sector.session.active = true
	for kind: String in ["scout", "sentinel", "heavy"]:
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
	player.energy = 74.0
	player.velocity = -player.global_basis.z * 46.0
	# Capture the entrance before the shield break can leave notices or sparks.
	hud.intro_time = 0.0
	await wait(0.32)
	await capture("hud-entrance-%d%s" % [pixels.x, tag])
	sector.select_target(enemy)
	sector.auto_fire = true
	player.shield = player.max_shield * 0.62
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
	await capture("hud-combat-%d%s" % [pixels.x, tag])
	check(not hud.damage_labels.is_empty(), "Combat shows floating damage")
	var clear := true
	for damage in hud.damage_labels:
		for obstacle in hud.marker_labels:
			if damage.intersects(obstacle):
				clear = false
		for symbol in hud.marker_symbols:
			if damage.intersects(symbol):
				clear = false
	check(clear, "Damage clears captions, symbols and instruments")
	check_plate_edge(hud)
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
	await capture("hud-critical-%d%s" % [pixels.x, tag])
	sector.queue_free()
	await process_frame
	print("HUD gallery: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


## A notice plate must end at its rect's screen edge at any stretch. Walks one
## row outward from the plate's uniform glass fill and reports the first pixel
## that differs from it: the rim, which must sit on the rect edge. The Orbital
## instruments are open, so the combat notice carries the check.
func check_plate_edge(hud: FlightHud) -> void:
	var image := root.get_texture().get_image()
	var to_screen := root.get_final_transform() * (hud.get_parent() as CanvasLayer).transform
	var plates := hud.plates.drawn()
	check(not plates.is_empty(), "The combat notice has a glass plate")
	if plates.is_empty():
		return
	var card := plates[0]
	# Halfway down the notice, right of its text.
	var expected := to_screen * Vector2(card.end.x, card.position.y + card.size.y * 0.5)
	var row := int(expected.y)
	var scale := to_screen.get_scale().x
	var fill := image.get_pixel(int(expected.x - 12.0 * scale), row)
	var edge := -1
	for x in range(int(expected.x - 9.0 * scale), mini(int(expected.x) + 14, image.get_width())):
		var pixel := image.get_pixel(x, row)
		if Vector3(pixel.r - fill.r, pixel.g - fill.g, pixel.b - fill.b).length() > 0.06:
			edge = x
			break
	print("Plate edge at x=%d, card edge at x=%.1f (scale %.2f)" % [edge, expected.x, scale])
	# The detector lands on the rim's inner, antialiased side, about 1.3 UI units in:
	# allow 2 units (at least 2.5 px). A misplaced plate is off by (scale - 1) * 14 px.
	check(edge >= 0 and absf(edge - expected.x) <= maxf(2.5, 2.0 * scale), "The glass plate edge lines up with the notice edge on screen")
