extends "res://tests/encounter_test.gd"
## Accessibility settings: palettes under simulated colour deficiencies, shapes,
## message text, camera shake and persistence. Run rendered to save captures,
## including simulated ones, in build/validation at 960x600 and 2560x1440.

## Machado, Oliveira and Fernandes (2009), full severity, on linear RGB rows.
const DEFICIENCIES := {
	"protan": [Vector3(0.152286, 1.052583, -0.204868), Vector3(0.114503, 0.786281, 0.099216), Vector3(-0.003882, -0.048116, 1.051998)],
	"deutan": [Vector3(0.367322, 0.860646, -0.227968), Vector3(0.280085, 0.672501, 0.047413), Vector3(-0.011820, 0.042940, 0.968881)],
	"tritan": [Vector3(1.255528, -0.076749, -0.178779), Vector3(-0.078411, 0.930809, 0.147602), Vector3(0.004733, 0.691367, 0.303900)],
}
## Oklab distance x100 between any two roles; Standard falls to 7.5 and 1.4.
const APART := 11.0
const SAVED := "user://accessibility-test.cfg"


func wait_for(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true


func run() -> void:
	check_palettes()
	check_persistence()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	var ready := await wait_for(func() -> bool: return sector.session.received_snapshot and not sector.session.combat.inventory.is_empty() and not sector.main_menu.fx.boot.running, 60.0)
	check(ready, "The offline pilot docks")
	if ready:
		await check_menu()
		await check_flight()
		await captures()
	finish()


func finish() -> void:
	HudPalette.apply(AccessibilityOptions.new())
	print("Accessibility checks: %d passed, %d failed" % [checks - failures, failures])
	sector.queue_free()
	await process_frame
	await TestProfile.drain_audio(self)
	quit(0 if failures == 0 else 1)


static func simulate(color: Color, deficiency: String) -> Color:
	var rows: Array = DEFICIENCIES[deficiency]
	var linear := color.srgb_to_linear()
	var rgb := Vector3(linear.r, linear.g, linear.b)
	return Color(clampf(rgb.dot(rows[0]), 0, 1), clampf(rgb.dot(rows[1]), 0, 1), clampf(rgb.dot(rows[2]), 0, 1)).linear_to_srgb()


static func oklab(color: Color) -> Vector3:
	var c := color.srgb_to_linear()
	var l := pow(0.4122214708 * c.r + 0.5363325363 * c.g + 0.0514459929 * c.b, 1.0 / 3.0)
	var m := pow(0.2119034982 * c.r + 0.6806995451 * c.g + 0.1073969566 * c.b, 1.0 / 3.0)
	var s := pow(0.0883024619 * c.r + 0.2817188376 * c.g + 0.6299787005 * c.b, 1.0 / 3.0)
	return 100.0 * Vector3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


## The closest pair of role colours, with the amber of locks and accents.
static func closest(vision: int, deficiency: String) -> float:
	var colors: Array = HudPalette.PALETTES[vision].values() + [FlightHud.AMBER]
	var result := INF
	for first in colors.size():
		for second in range(first + 1, colors.size()):
			var a: Color = colors[first] if deficiency.is_empty() else simulate(colors[first], deficiency)
			var b: Color = colors[second] if deficiency.is_empty() else simulate(colors[second], deficiency)
			result = minf(result, oklab(a).distance_to(oklab(b)))
	return result


func check_palettes() -> void:
	var before := [FlightHud.RED, FlightHud.CYAN, FlightHud.GREEN, FlightHud.GOLD]
	HudPalette.apply(AccessibilityOptions.new())
	check([FlightHud.RED, FlightHud.CYAN, FlightHud.GREEN, FlightHud.GOLD] == before and not HudPalette.symbols, "The defaults keep the approved colours and markers")
	check(HudPalette.PALETTES.size() == AccessibilityOptions.VISION_LABELS.size(), "Every choice has a palette")
	for pair: Array in [[HudPalette.RED_GREEN, "protan"], [HudPalette.RED_GREEN, "deutan"], [HudPalette.BLUE_YELLOW, "tritan"]]:
		var distance := closest(pair[0], pair[1])
		check(distance > APART and distance > closest(HudPalette.STANDARD, pair[1]) * 1.4, "Roles stay apart for %s vision (%.1f, Standard %.1f)" % [pair[1], distance, closest(HudPalette.STANDARD, pair[1])])
		check(closest(pair[0], "") > APART, "and for full colour vision")
		for color: Color in HudPalette.PALETTES[pair[0]].values():
			check(oklab(color).x > 58.0, "%s reads on graphite" % color.to_html(false))


func check_persistence() -> void:
	var settings := GameSettings.new()
	var options := settings.accessibility
	check(options.vision == 0 and not options.symbols and options.text_scale == 1.0 and not options.solid_messages and options.shake == 1.0, "A new device keeps today's look and feel")
	options.vision = 2
	options.symbols = true
	options.text_scale = 1.4
	options.solid_messages = true
	options.shake = 0.35
	settings.save(SAVED)
	var loaded := GameSettings.new()
	loaded.load_from(SAVED)
	options = loaded.accessibility
	check(options.vision == 2 and options.symbols and options.text_scale == 1.4 and options.solid_messages and is_equal_approx(options.shake, 0.35), "Choices persist")
	var config := ConfigFile.new()
	for entry: Array in [["vision", 9], ["symbols", "yes"], ["text_scale", 40.0], ["solid_messages", 3], ["shake", NAN]]:
		config.set_value(AccessibilityOptions.SECTION, entry[0], entry[1])
	config.save(SAVED)
	loaded = GameSettings.new()
	loaded.load_from(SAVED)
	options = loaded.accessibility
	check(options.vision == 0 and not options.symbols and options.text_scale == 1.0 and not options.solid_messages and options.shake == 1.0, "Damaged values fall back to the defaults")
	loaded.reset_controls()
	DirAccess.remove_absolute(SAVED)


func open_page() -> AccessibilitySettings:
	sector.main_menu.select_page("settings")
	sector.settings_menu.tabs.current_tab = sector.settings_menu.tabs.get_tab_count() - 1
	await process_frame
	await process_frame
	return sector.settings_menu.accessibility


func check_menu() -> void:
	var page: AccessibilitySettings = await open_page()
	var options := sector.settings.accessibility
	check(page.vision.is_visible_in_tree() and sector.settings_menu.tabs.get_tab_title(4) == "ACCESSIBILITY" and sector.settings_menu.tabs.get_tab_title(3) == "PILOT", "Settings has an Accessibility page after Pilot")
	check(page.vision.selected == 0 and page.shake.value == 100.0, "It opens on the saved values")
	page.vision.select(1)
	page.vision.item_selected.emit(1)
	check(options.vision == 1 and options.symbols and page.symbols.button_pressed, "Choosing a palette also turns the shapes on")
	check(FlightHud.RED == HudPalette.PALETTES[1]["hostile"] and FlightHud.CYAN == HudPalette.PALETTES[1]["friend"], "and applies at once")
	page.symbols.button_pressed = false
	check(options.vision == 1 and not HudPalette.symbols, "The shapes stay a separate choice")
	page.vision.item_selected.emit(0)
	check(options.vision == 0 and not options.symbols, "Standard leaves them alone")
	page.text_scale.item_selected.emit(3)
	page.solid_messages.button_pressed = true
	page.shake.value = 40
	check(options.text_scale == 1.6 and options.solid_messages and is_equal_approx(options.shake, 0.4) and page.shake_label.text.ends_with("40%"), "Text, background and shake follow their controls")
	var saved := GameSettings.new()
	saved.load_from()
	check(saved.accessibility.text_scale == 1.6 and saved.accessibility.solid_messages and is_equal_approx(saved.accessibility.shake, 0.4), "Every change is saved")
	saved.configure_input()
	set_options(0, false)


func set_options(vision: int, symbols: bool, text_scale := 1.0, solid := false, shake := 1.0) -> void:
	var options := sector.settings.accessibility
	options.vision = vision
	options.symbols = symbols
	options.text_scale = text_scale
	options.solid_messages = solid
	options.shake = shake
	sector.settings_menu.accessibility.apply()


func contact_colors(prefix: String) -> Array:
	return sector.hud.navigation.contacts().filter(func(contact: Dictionary): return str(contact["key"]).begins_with(prefix)).map(func(contact: Dictionary): return contact["color"])


func trauma(shake: float) -> float:
	set_options(0, false, 1.0, false, shake)
	var node := sector.player.camera.get_node_or_null(CameraShake.NODE_NAME) as CameraShake
	if node != null:
		node.settle()
	CameraShake.add(sector.player, 0.5)
	node = sector.player.camera.get_node_or_null(CameraShake.NODE_NAME) as CameraShake
	return 0.0 if node == null else node.trauma


func check_flight() -> void:
	sector.main_menu.start_button.pressed.emit()
	var flying := await wait_for(func() -> bool: return not sector.preflight and not sector.main_menu.visible and not sector.paused, 40.0)
	check(flying, "The pilot launches")
	var hud := sector.hud
	check(not contact_colors("alien").is_empty() and contact_colors("alien").all(func(color: Color): return color == FlightHud.RED), "Hostiles match the red legend by default")
	set_options(1, true)
	check(contact_colors("alien").all(func(color: Color): return color == FlightHud.RED), "A palette gives hostiles one colour on the radar and map")
	check(contact_colors("gate").all(func(color: Color): return color == FlightHud.GREEN), "and gates another")
	check(hud.core_figures() and hud.core_bounds(Vector2.ZERO)[0].size.y > 60, "Shield and hull arcs show their percentages")
	var enemy: Alien = sector.aliens.values()[0]
	check(HudPalette.marker_role(enemy, enemy.position, FlightHud.RED) == "hostile" and HudPalette.marker_role(sector.player, Vector3.ZERO, FlightHud.CYAN) == "friend"
		and HudPalette.marker_role(null, Sector.STATION_POSITION, FlightHud.GREEN) == "base" and HudPalette.marker_role(null, Vector3.ONE, FlightHud.GOLD) == "goal"
		and HudPalette.marker_role(null, Vector3.ONE, FlightHud.RED) == "warning" and HudPalette.marker_role(null, Vector3.ONE, FlightHud.GREEN) == "gate", "Each marker has its role's shape")
	check(HudPalette.contact_kind({"key": "alien1", "ship": enemy}) == ("heavy" if HudPalette.heavy(enemy.kind) else "hostile") and HudPalette.heavy("Heavy") and HudPalette.heavy("Mothership") and not HudPalette.heavy("Scout"), "The toughest class of each sector takes the heavy shape")
	set_options(0, false)
	var width := hud.context_width()
	var warning := hud.boundary_rect(100.0)
	check(hud.message_px(16) == 16 and warning.size == Vector2(410, 42), "Messages keep their size by default")
	set_options(0, false, 1.6)
	check(hud.message_px(15) == 24 and hud.context_width() > width and hud.boundary_rect(100.0).size.y > 60, "Text size grows subtitles, notices and the edge warning")
	check(is_equal_approx(trauma(1.0), 0.5) and is_equal_approx(trauma(0.4), 0.2) and trauma(0.0) == 0.0, "Camera shake follows its own strength")
	set_options(0, false)


## A still fight in open space with a contact of every role, some off screen.
func stage() -> void:
	sector.queue_free()
	await process_frame
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var player := sector.player
	player.position = Vector3(500, 350, 600)
	player.rotation = Vector3(0.1, 0.5, 0)
	player.max_hull = 100000.0
	player.hull = 24000.0
	player.shield = player.max_shield * 0.6
	var spots: Array[Vector3] = [Vector3(-18, 6, -90), Vector3(34, -4, -130), Vector3(-60, 14, -160), Vector3(70, 22, -190), Vector3(20, 40, 160)]
	for id: int in sector.aliens:
		sector.aliens[id].set_physics_process(false)
		if not spots.is_empty():
			sector.aliens[id].global_position = player.to_global(spots.pop_front())
			sector.aliens[id].engaged = true
	sector.session.active = true
	for spot: Vector3 in [Vector3(30, 16, -70), Vector3(-200, 10, 40)]:
		var ally := Pilot.new()
		sector.add_child(ally)
		ally.map_id = sector.map_id
		ally.set_physics_process(false)
		ally.global_transform = player.global_transform.translated_local(spot)
		sector.session.ships[40 + sector.session.ships.size()] = ally
	sector.select_target(sector.aliens.values()[0])
	sector.cargo = {"prometium": sector.cargo_capacity}


func speak(comm: bool) -> void:
	if comm:
		sector.story_sites.show_comm("x".repeat(400), [["sato", "Dorbit One, the relay is dark and something is moving near the debris. Hold your course and scan it before you engage."]], [] as Array[String])
	else:
		sector.story_sites.show_comm("", [], [] as Array[String])
	sector.toast = "Scout destroyed. +3,000 credits, +20 honor."
	sector.toast_time = 30.0


func capture(label: String, deficiencies: Array = []) -> void:
	for frame in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	image.save_png("res://build/validation/accessibility-%s-%d.png" % [label, root.size.x])
	for deficiency: String in deficiencies:
		simulated(image, deficiency).save_png("res://build/validation/accessibility-%s-%d-%s.png" % [label, root.size.x, deficiency])


static func simulated(image: Image, deficiency: String) -> Image:
	var data := image.get_data()
	var cache := {}
	for index in range(0, data.size(), 3):
		# 6 bits a channel: close enough to look at, and most pixels repeat.
		var key := (data[index] >> 2) << 12 | (data[index + 1] >> 2) << 6 | (data[index + 2] >> 2)
		if not cache.has(key):
			cache[key] = simulate(Color8(data[index], data[index + 1], data[index + 2]), deficiency)
		var color: Color = cache[key]
		data[index] = color.r8
		data[index + 1] = color.g8
		data[index + 2] = color.b8
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGB8, data)


func captures() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute("res://build/validation")
	# Let the launch and the instruments' entrance finish.
	await create_timer(8.0).timeout
	for pixels: Vector2i in [Vector2i(960, 600), Vector2i(2560, 1440)]:
		DisplayServer.window_set_size(pixels)
		root.size = pixels
		await create_timer(0.5).timeout
		for entry: Array in [["text-100", 1.0, false, 1.0], ["text-160", 1.6, true, 1.0], ["text-120", 1.2, false, 1.0], ["text-hud-130", 1.0, false, 1.3], ["text-hud-130-160", 1.6, false, 1.3]]:
			set_options(0, false, entry[1], entry[2])
			sector.settings.hud_scale = entry[3]
			# The enlarged HUD shares one column between mission and radio, once
			# past the opening briefing.
			speak(true)
			await create_timer(0.5).timeout
			if entry[3] != 1.0:
				sector.story_sites.set_process(false)
				sector.story_sites.seen_step = 1
				speak(true)
			await capture(entry[0])
		sector.settings.hud_scale = 1.0
		sector.settings.save()
		sector.story_sites.seen_step = 0
		sector.story_sites.set_process(true)
	await stage()
	for pixels: Vector2i in [Vector2i(960, 600), Vector2i(2560, 1440)]:
		DisplayServer.window_set_size(pixels)
		root.size = pixels
		await create_timer(0.5).timeout
		var small := pixels.x == 960
		for entry: Array in [["standard", 0, false, ["deutan", "tritan"]], ["red-green", 1, true, ["deutan", "protan"]], ["blue-yellow", 2, true, ["tritan"]]]:
			set_options(entry[1], entry[2])
			speak(false)
			await create_timer(0.6).timeout
			await capture("flight-" + entry[0], entry[3] if small else [])
			sector.hud.navigation.open_overview()
			await create_timer(0.3).timeout
			await capture("map-" + entry[0], entry[3] if small else [])
			sector.hud.navigation.close_overview()
		set_options(1, true)
		var page: AccessibilitySettings = await open_page()
		await create_timer(0.6).timeout
		check(root.get_visible_rect().encloses(sector.settings_menu.panel.get_global_rect()), "The page fits at %d px" % pixels.x)
		await capture("settings")
		page.shake.grab_focus()
		await create_timer(0.3).timeout
		await capture("settings-end")
		sector.main_menu.hide()
		sector.set_paused(false)
