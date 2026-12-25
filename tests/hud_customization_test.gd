extends "res://tests/encounter_test.gd"
## Input-driven editor regression. Run rendered for visual captures in build/validation.


func _process(_delta: float) -> bool:
	# Ignore OS focus changes during this deterministic replay.
	if is_instance_valid(sector) and is_instance_valid(sector.hud):
		sector.set_paused(sector.hud.layout.editing or sector.hud.navigation.overview.visible)
	return false


func chord(pressed: bool = true, echo: bool = false, control_last: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL if control_last else KEY_ALT
	# Match Windows: the event excludes the modifier flag for its own key.
	event.ctrl_pressed = pressed and not control_last
	event.alt_pressed = pressed and control_last
	event.pressed = pressed
	event.echo = echo
	root.push_input(event)
	await process_frame


## HUD units to viewport coordinates, through the HUD layer's resolution scale.
func view(point: Vector2) -> Vector2:
	return point * sector.hud.ui_scale


func pointer(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = view(point)
	event.pressed = pressed
	root.push_input(event)
	await process_frame


func click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = view(point)
	root.push_input(motion)
	await process_frame
	await pointer(point, true)
	await pointer(point, false)


func drag(start: Vector2, finish: Vector2) -> void:
	await pointer(start, true)
	var event := InputEventMouseMotion.new()
	event.position = view(finish)
	event.relative = view(finish) - view(start)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event)
	await process_frame
	await pointer(finish, false)


func capture(label: String) -> void:
	await create_timer(0.15).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var directory := ProjectSettings.globalize_path("res://build/validation")
		DirAccess.make_dir_recursive_absolute(directory)
		root.get_texture().get_image().save_png(directory.path_join(label + ".png"))


## With default positions the editor frames the panels where flight draws them,
## and no frame or title bar covers another panel.
func check_editor_preview(pixels: Vector2i) -> void:
	var hud := sector.hud
	var layout := hud.layout
	var saved := layout.entries
	layout.entries = {}
	layout.selected_id = ""
	root.size = pixels
	root.content_scale_size = pixels
	await process_frame
	await process_frame
	# The slots an editor always shows, as a bar with every slot assigned has in flight.
	var slots := hud.ammo_bar.config.slots.duplicate()
	for index in slots.size():
		if hud.ammo_bar.config.slots[index].is_empty():
			hud.ammo_bar.config.slots[index] = "extra:repair"
	await process_frame
	var ids: Array[String] = []
	var flight := {}
	for id in layout.panels:
		if not id in HudLayout.CONDITIONAL and layout.shown(id):
			ids.append(id)
			flight[id] = hud.ammo_bar.get_rect() if id == "ammo" else layout.rect_for(id)
	layout.set_editing(true)
	await process_frame
	await process_frame
	for id in ids:
		var rect := layout.rect_for(id)
		check(rect.is_equal_approx(flight[id]), "The editor previews %s where flight draws it at %d: %s %s" % [id, pixels.x, rect, flight[id]])
		check(Rect2(Vector2.ZERO, layout.size).encloses(rect), "Default %s is on screen at %d" % [id, pixels.x])
		for other in ids:
			if other == id or other == "reticle":
				continue
			var frame := layout.frame(other)
			check(not layout.frame(id).grow(-0.5).intersects(frame), "%s and %s have separate frames at %d" % [id, other, pixels.x])
			check(not layout.header_rect(rect, id).grow(-1).intersects(frame), "The title of %s stays off %s at %d" % [id, other, pixels.x])
	layout.set_editing(false)
	hud.ammo_bar.config.slots = slots
	layout.entries = saved


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	root.size = Vector2i(1440, 900)
	root.content_scale_size = root.size
	DisplayServer.window_set_size(root.size)
	await sync_physics()
	var hud := sector.hud
	var layout := hud.layout
	var initial_performance := sector.settings.show_performance
	layout.save_path = "user://hud-customization-test.cfg"
	layout.entries.clear()
	var shortcut := InputEventKey.new()
	shortcut.keycode = KEY_H
	shortcut.ctrl_pressed = true
	shortcut.alt_pressed = true
	shortcut.pressed = true
	root.push_input(shortcut)
	await process_frame
	check(not layout.editing, "Ctrl+Alt+letter events cannot accidentally start editing")
	shortcut.keycode = KEY_ALT
	shortcut.location = KEY_LOCATION_RIGHT
	root.push_input(shortcut)
	await process_frame
	check(not layout.editing, "Right Alt / AltGr cannot accidentally start editing")
	shortcut.pressed = false
	root.push_input(shortcut)
	sector.auto_fire = true
	sector.autopilot.enabled = true
	sector.player.steering = true
	await chord()
	check(layout.editing and layout.sidebar.visible and sector.paused, "Ctrl+Alt enters editor with a sidebar and suspended local controls")
	check(not sector.auto_fire and not sector.autopilot.enabled and not sector.player.steering, "Editing releases steering, fire and autopilot")
	await chord(true, true)
	check(layout.editing, "Key repeat cannot toggle the editor")
	await chord(false)
	await chord(true, false, true)
	check(not layout.editing, "Alt-then-Ctrl finishes editing with Windows modifier flags")
	await chord(false, false, true)
	await chord(true, false, true)
	check(layout.editing, "Alt-then-Ctrl enters editing with Windows modifier flags")
	await chord(false, false, true)
	await capture("hud-editor-1440")
	check(not sector.settings_menu.pause_panel.visible, "HUD editing never displays the pause menu")
	check(hud.get_global_rect().position.x >= layout.sidebar.get_global_rect().end.x, "The sidebar leaves every instrument in view")
	check(is_equal_approx(layout.sidebar.get_global_rect().end.y, hud.size.y), "The editor keeps its action row in view")
	var course := layout.rect_for("guidance")
	var handle := layout.header_rect(course).get_center()
	var offset := Vector2(32, 68)
	await drag(layout.get_global_transform() * handle, layout.get_global_transform() * (handle + offset))
	var snapped := (course.position + offset).snapped(Vector2.ONE * HudLayout.GRID)
	check(layout.rect_for("guidance").position.is_equal_approx(snapped), "A drag in the fitted preview snaps in flight coordinates")
	layout.entries.erase("guidance")
	# A sidebar icon selects even a covered panel without altering its saved layout.
	await click(layout.buttons["ship"].get_global_rect().get_center())
	check(not layout.sidebar.visible and layout.rail_toggle.visible, "Selecting a covered panel exposes its handles by hiding the sidebar")
	check(hud.scale == Vector2.ONE and hud.position == Vector2.ZERO, "Hiding the sidebar restores the exact flight canvas")
	layout.selected_id = "reticle"
	layout.entries["reticle"] = {"position": Vector2(0.1, 0.9), "scale": 1.2, "visible": true}
	var reticle := layout.rect_for("reticle")
	check(reticle.get_center().is_equal_approx(layout.size * 0.5), "Previously saved reticle positions are ignored")
	await drag(reticle.position + Vector2(20, -12), reticle.position + Vector2(200, 60))
	check(layout.rect_for("reticle") == reticle, "Dragging the reticle title cannot move or resize it")
	await drag(reticle.get_center(), reticle.get_center() + Vector2(100, 80))
	check(layout.rect_for("reticle") == reticle, "Dragging the reticle body cannot move it")
	await drag(reticle.end - Vector2(8, 8), reticle.end + Vector2(25, 10))
	reticle = layout.rect_for("reticle")
	check(reticle.size.x > layout.default_rect("reticle").size.x * 1.2 and reticle.get_center().is_equal_approx(layout.size * 0.5), "Reticle resizing grows around the screen center")
	check(not layout.entries["reticle"].has("position"), "Reticle customization saves only scale and visibility")
	layout.selected_id = "ship"
	var original := layout.rect_for("ship")
	await drag(original.position + Vector2(80, -12), original.position + Vector2(413, -225))
	var moved := layout.rect_for("ship")
	check(moved.position.distance_to(original.position) > 100 and moved.size.is_equal_approx(original.size), "Dragging a panel moves it without resizing")
	check(is_equal_approx(fmod(moved.position.x, HudLayout.GRID), 0), "Panel movement snaps to the visible grid")
	layout.snap = false
	await drag(moved.position + Vector2(80, -12), moved.position + Vector2(93, -5))
	check(layout.rect_for("ship").position.is_equal_approx(moved.position + Vector2(13, 7)), "Disabling grid snapping allows precise free placement")
	layout.snap = true
	moved = layout.rect_for("ship")
	var target_before := sector.target
	await click(moved.get_center())
	await tap_key(KEY_SPACE)
	await tap_key(KEY_M)
	check(sector.target == target_before and not sector.auto_fire and not hud.navigation.overview.visible, "Editor clicks and shortcuts cannot target, fire or open flight menus")
	await drag(moved.end - Vector2(8, 8), moved.end + Vector2(140, 90))
	var enlarged := layout.rect_for("ship")
	check(enlarged.size.x > moved.size.x and is_equal_approx(enlarged.size.x / enlarged.size.y, original.size.x / original.size.y), "Corner resizing grows the panel without distorting its content")
	await drag(enlarged.end - Vector2(8, 8), enlarged.end - Vector2(2000, 2000))
	var minimum := layout.rect_for("ship")
	check(minimum.size.is_equal_approx(original.size * HudLayout.MIN_SCALE), "Panels stop shrinking at the readable minimum")
	await drag(minimum.position + Vector2(50, -12), Vector2(5000, 5000))
	check(Rect2(Vector2.ZERO, layout.size).encloses(layout.rect_for("ship")), "Dragging cannot lose a panel outside the screen")
	var ship := layout.rect_for("ship")
	await click(Vector2(ship.end.x - 12, ship.position.y - 12))
	check(not layout.shown("ship"), "Window close control hides the panel")
	await click(layout.rail_toggle.get_global_rect().get_center())
	check(layout.buttons["ship"].icon == layout.hollow and layout.buttons["ship"].tooltip_text.begins_with("Hidden"),
		"The hollow pip tells the pilot the ship panel can be restored")
	await click(layout.buttons["ship"].get_global_rect().get_center())
	check(layout.shown("ship") and layout.buttons["ship"].icon == layout.filled and layout.buttons["ship"].tooltip_text.begins_with("Shown"),
		"The sidebar restores the closed panel and fills its pip")
	var ammo := hud.ammo_bar
	layout.selected_id = "ammo"
	check(ammo.get_rect().is_equal_approx(layout.rect_for("ammo")), "The editor frames the quickslots where flight docks them")
	# A placed bar keeps the full-size measure of older saved layouts.
	var ammo_original := ammo.default_rect()
	var ammo_docked := layout.rect_for("ammo")
	var ammo_type := sector.player.ammo_type
	check(ammo.visible and ammo.buttons["x1"].disabled, "Editor shows the ammo bar without enabling ammo selection")
	check(ammo.buttons["r-310"].disabled and ammo.single_fire.disabled and ammo.launcher_fire.disabled and ammo.unload_button.disabled, "HUD editing disables rocket selectors and firing controls")
	await drag(ammo.buttons["x2"].get_global_rect().get_center(), ammo.buttons["x2"].get_global_rect().get_center() + Vector2(0, -300))
	var ammo_moved := layout.rect_for("ammo")
	check(ammo_moved.position.y < ammo_docked.position.y - 200 and sector.player.ammo_type == ammo_type, "Dragging an ammo tile moves the whole bar without changing ammunition")
	# The restored ship is on the right, so the sidebar can stay open.
	# Its fitted canvas transforms both the resize handles and the tiles.
	var preview := layout.get_global_transform()
	await drag(preview * (ammo_moved.end - Vector2(8, 8)), preview * (ammo_moved.end - Vector2(2000, 2000)))
	check(layout.rect_for("ammo").size.is_equal_approx(ammo_original.size * HudLayout.MIN_SCALE), "The entire ammo bar stops shrinking at the HUD minimum")
	var ammo_minimum := layout.rect_for("ammo")
	await drag(preview * (ammo_minimum.end - Vector2(8, 8)), preview * (ammo_minimum.end + ammo_original.size * 0.4))
	var ammo_enlarged := layout.rect_for("ammo")
	check(ammo_enlarged.size.x > ammo_original.size.x and is_equal_approx(ammo_enlarged.size.x / ammo_enlarged.size.y, ammo_original.size.x / ammo_original.size.y), "Resizing the ammo corner grows the whole horizontal bar proportionally")
	layout.store_rect("ammo", Rect2(Vector2(560, 510), ammo_original.size * 1.4))
	await process_frame
	check(ammo.get_global_rect().is_equal_approx(preview * layout.rect_for("ammo")), "Ammo container follows the customized position and proportional scale")
	var previous_tile := Rect2()
	for kind: String in Ammunition.TYPES:
		var tile := ammo.buttons[kind].get_global_rect()
		# Allow float rounding of the scaled bar's edges.
		check(ammo.get_global_rect().grow(0.01).encloses(tile) and (previous_tile == Rect2() or tile.position.x > previous_tile.position.x and absf(tile.position.y - previous_tile.position.y) <= AmmoBar.ARC_SAG * 1.4 + 0.01), "The %s tile stays in the ordered horizontal bar" % kind)
		previous_tile = tile
	var ammo_rect := layout.rect_for("ammo")
	await click(preview * Vector2(ammo_rect.end.x - 12, ammo_rect.position.y - 12))
	check(not ammo.visible and not layout.shown("ammo"), "Closing ammunition hides all tiles together")
	layout.sidebar.show()
	var ammo_scroll := layout.buttons["ammo"].get_parent().get_parent() as ScrollContainer
	ammo_scroll.ensure_control_visible(layout.buttons["ammo"])
	await process_frame
	await click(layout.buttons["ammo"].get_global_rect().get_center())
	check(ammo.visible and layout.shown("ammo"), "The sidebar ammunition icon restores the entire bar")
	var saved_ammo: Dictionary = layout.entries["ammo"].duplicate(true)
	var was_vertical := ammo.config.vertical
	ammo.config.vertical = true
	layout.store_rect("ammo", Rect2(Vector2.ZERO, ammo.default_rect().size * 3))
	check(is_equal_approx(layout.rect_for("ammo").size.y, layout.size.y), "A vertical bar can use the entire screen height without reserving title space")
	ammo.config.vertical = was_vertical
	layout.entries["ammo"] = saved_ammo
	# Keep the restored ship away from the radar under test.
	layout.store_rect("ship", Rect2(240, 600, 290, 174))
	var radar := layout.default_rect("radar")
	layout.sidebar.hide()
	layout.rail_toggle.hide()
	layout.selected_id = "radar"
	layout.store_rect("radar", Rect2(Vector2(800, 100), radar.size))
	for corner in [Vector2(5000, -5000), Vector2(-5000, -5000), Vector2(-5000, 5000), Vector2(5000, 5000)]:
		var before := layout.rect_for("radar")
		await drag(layout.header_rect(before).position + Vector2(80, 12), corner)
		var edge := layout.rect_for("radar")
		var expected := Vector2(layout.size.x - edge.size.x if corner.x > 0 else 0, layout.size.y - edge.size.y if corner.y > 0 else 0)
		check(edge.position.is_equal_approx(expected), "Dragging reaches screen corner %s with snapping enabled" % corner)
		check(Rect2(Vector2.ZERO, layout.size).encloses(layout.header_rect(edge)), "Editor title and close control remain on screen at %s" % corner)
	layout.snap = false
	var edge := layout.rect_for("radar")
	await drag(layout.header_rect(edge).position + Vector2(80, 12), Vector2(880, -5000))
	check(is_zero_approx(layout.rect_for("radar").position.y), "Free placement reaches the top edge")
	await capture("hud-editor-top-edge-1440")
	var top_edge := layout.rect_for("radar")
	layout.set_editing(false)
	check(layout.rect_for("radar").is_equal_approx(top_edge), "Finishing editing leaves the radar flush with the top edge")
	layout.entries.clear()
	layout.load_layout()
	check(layout.rect_for("radar").is_equal_approx(top_edge), "Top-edge placement survives saving and reloading")
	await capture("hud-flight-top-edge-1440")
	layout.set_editing(true)
	layout.sidebar.hide()
	layout.rail_toggle.hide()
	check(layout.rect_for("radar").is_equal_approx(top_edge), "Reopening the editor preserves top-edge placement")
	await click(layout.header_rect(top_edge).end - Vector2(12, 12))
	check(not layout.shown("radar"), "The close control works at the top edge")
	layout.reopen("radar")
	await drag(layout.header_rect(top_edge).position + Vector2(80, 12), layout.header_rect(top_edge).position + Vector2(80, 19))
	check(is_equal_approx(layout.rect_for("radar").position.y, 7), "The top-edge title can drag to a precise position inside the former gap")
	layout.set_editing(false)
	layout.set_editing(true)
	check(is_equal_approx(layout.rect_for("radar").position.y, 7), "Switching editor modes preserves placement inside the former gap")
	layout.snap = true
	layout.store_rect("radar", Rect2(Vector2(800, 100), radar.size * 1.4))
	layout.close_item("target")
	await tap_key(KEY_ESCAPE)
	check(not layout.editing and not sector.paused and not layout.sidebar.visible, "Escape finishes editing without opening a pause menu")
	await process_frame
	var button := hud.navigation.range_more
	check(layout.rect_for("radar").encloses(button.get_global_rect()), "Resized radar controls stay inside the moved radar")
	check(button.get_global_rect().size.is_equal_approx(Vector2(26, 26) * 1.4), "Compact radar controls scale with the customized panel")
	check(button.get_global_rect().end.y <= layout.rect_for("radar").position.y + 34 * 1.4, "Customized radar controls retain the gap above the header divider")
	var previous_range := hud.navigation.range_index
	await click(button.get_global_rect().get_center())
	check(hud.navigation.range_index == previous_range + 1, "Radar button remains clickable after moving and resizing")
	await click(ammo.buttons["x3"].get_global_rect().get_center())
	check(sector.player.ammo_type == "x3" and ammo.buttons["x3"].button_pressed, "A moved and resized ammunition tile still selects ammo after editing")
	await capture("hud-customized-1440")
	var saved := layout.entries.duplicate(true)
	layout.entries.clear()
	layout.load_layout()
	check(layout.entries == saved, "Positions, scales and hidden state survive a fresh configuration load")
	await process_frame
	# In flight the bar closes up around its assigned slots, on the saved centre.
	check(layout.rect_for("ammo").grow(0.5).encloses(ammo.get_global_rect())
		and absf(ammo.get_global_rect().get_center().x - layout.rect_for("ammo").get_center().x) < 1.0, "Saved ammunition geometry is restored on the whole bar")
	check(layout.rect_for("reticle").get_center().is_equal_approx(layout.size * 0.5), "Reloading retains the centered, resized reticle")
	var fresh := HudLayout.new()
	fresh.save_path = layout.save_path
	fresh.load_layout()
	check(fresh.entries == saved, "A fresh layout instance restores the same saved preferences")
	fresh.free()
	var radar_size := layout.rect_for("radar").size
	layout.store_rect("radar", Rect2(Vector2(layout.size.x - radar_size.x, 0), radar_size))
	for pixels in [Vector2i(960, 600), Vector2i(1920, 1080)]:
		root.size = pixels
		root.content_scale_size = pixels
		DisplayServer.window_set_size(pixels)
		await sync_physics()
		check(is_zero_approx(layout.rect_for("radar").position.y) and is_equal_approx(layout.rect_for("radar").end.x, layout.size.x), "Radar stays flush with the top-right corner at %d" % pixels.x)
		check(layout.rect_for("reticle").get_center().is_equal_approx(layout.size * 0.5), "Reticle stays centered when resizing the viewport")
		for id: String in HudLayout.ITEMS:
			check(Rect2(Vector2.ZERO, layout.size).encloses(layout.rect_for(id)), "Saved %s remains reachable at %d" % [id, pixels.x])
		await chord()
		await chord(false)
		check(is_zero_approx(layout.rect_for("radar").position.y), "Opening the editor at %d preserves the top edge" % pixels.x)
		await capture("hud-editor-%d" % pixels.x)
		await chord()
		await chord(false)
		check(not layout.editing, "Ctrl+Alt also finishes editing")
	for pixels in [Vector2i(960, 600), Vector2i(1440, 900), Vector2i(1920, 1080)]:
		await check_editor_preview(pixels)
	var invalid := ConfigFile.new()
	invalid.set_value("ship", "position", Vector2(NAN, INF))
	invalid.set_value("ship", "scale", "invalid")
	invalid.set_value("target", "position", Vector2(-50, 500))
	invalid.set_value("target", "scale", -5.0)
	invalid.save(layout.save_path)
	layout.load_layout()
	check(layout.rect_for("ship") == layout.default_rect("ship"), "Invalid saved geometry falls back to the default panel")
	check(Rect2(Vector2.ZERO, layout.size).encloses(layout.rect_for("target")), "Out-of-range saved geometry is clamped safely")
	layout.set_editing(true)
	layout.reset_layout()
	check(layout.entries.is_empty() and layout.shown("target"), "Reset restores every default panel and visibility")
	# Every instrument uses the same editor lifecycle, including conditional ones.
	layout.sidebar.hide()
	layout.rail_toggle.hide()
	for id: String in HudLayout.ITEMS:
		layout.selected_id = id
		var header := layout.header_rect(layout.rect_for(id), id)
		await click(Vector2(header.end.x - 12, header.get_center().y))
		check(not layout.shown(id), "The %s instrument has a working close control" % id)
		layout.reopen(id)
		check(layout.shown(id), "The %s instrument can be restored" % id)
	layout.set_editing(false)
	layout.set_editing(true)
	sector.player.alive = false
	await process_frame
	check(not layout.editing, "Rescue automatically closes the editor")
	sector.player.reset_health()
	sector.preflight = true
	layout.set_editing(true)
	check(not layout.editing, "The customization shortcut is unavailable in the docked menu")
	# The browser build cannot edit the netcode overlay its sidebar omits:
	# drawing and hit tests use the sidebar's panel list.
	for web: bool in [false, true]:
		Sector.browser = web
		var probe := HudLayout.new()
		probe.hud = hud
		probe.save_path = "user://hud-customization-probe.cfg"
		hud.add_child(probe)
		check(probe.panels.size() == probe.buttons.size() and probe.panels.all(func(id: String) -> bool: return probe.buttons.has(id)), "Editor panels match the sidebar (browser %s)" % web)
		check(probe.panels.has("netcode") != web, "Only the desktop editor lists the netcode overlay (browser %s)" % web)
		probe.editing = true
		probe.sidebar.hide()
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = probe.rect_for("netcode").end - Vector2(40, 40)
		probe._input(press)
		check((probe.selected_id == "netcode") != web, "Clicking the netcode area selects it only where the sidebar lists it (browser %s)" % web)
		probe.editing = false
		probe.free()
	Sector.browser = false
	sector.settings.show_performance = initial_performance
	sector.settings.save()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout.save_path))
	print("HUD customization: %d passed, %d failed" % [checks - failures, failures])
	sector.free()
	quit(0 if failures == 0 else 1)
