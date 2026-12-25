extends "res://tests/encounter_test.gd"
## Rendered flight across the real sphere, radiation feedback, re-entry and map layouts.


func _process(_delta: float) -> bool:
	# Desktop focus changes are outside this automated input fixture. Keep its
	# menu state determined by the overview while retaining real game input paths.
	if is_instance_valid(sector) and is_instance_valid(sector.hud):
		sector.set_paused(sector.hud.navigation.overview.visible)
	return false


func capture(label: String) -> void:
	await create_timer(0.15).timeout
	sector.set_paused(sector.hud.navigation.overview.visible)
	await process_frame
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://build/validation")
	DirAccess.make_dir_recursive_absolute(directory)
	root.get_texture().get_image().save_png(directory.path_join(label + ".png"))


func click_at(point: Vector2) -> void:
	# Route hover before pressing, as native pointer input does. This also clears
	# the preceding button's hover after a window resize.
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion)
	await process_frame
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event)
		await process_frame
	await create_timer(0.05).timeout


func drag_map(navigation: FlightNavigation, button: int) -> void:
	# Starting over a contact must still rotate without selecting on press.
	var start := navigation.plot.global_position + navigation.marker_point("alien1")
	var press := InputEventMouseButton.new()
	press.button_index = button
	press.position = start
	press.pressed = true
	root.push_input(press)
	await process_frame
	var motion := InputEventMouseMotion.new()
	motion.position = start + Vector2(50, 25)
	motion.relative = Vector2(50, 25)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
	root.push_input(motion)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = button
	release.position = motion.position
	release.pressed = false
	root.push_input(release)
	await process_frame


func scroll_map(point: Vector2, up: bool, ctrl: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	event.position = point
	event.ctrl_pressed = ctrl
	event.pressed = true
	root.push_input(event)
	await process_frame
	# Native wheel input includes its release; don't leave the GUI mouse grab held.
	event.pressed = false
	root.push_input(event)
	await process_frame


func check_plot_clearance(navigation: FlightNavigation) -> void:
	var labels := navigation.plot_labels(true)
	var top := 41 + navigation.map_type_step * 2
	var bounds := Rect2(Vector2(0, top), navigation.plot.size - Vector2(0, top))
	var occupied: Array[Rect2] = [Rect2(navigation.plot_point(sector.player.position), Vector2.ZERO).grow(5)]
	for contact in navigation.contacts():
		var position: Vector3 = contact["position"]
		occupied.append(Rect2(navigation.marker_point(contact["key"]), Vector2.ZERO).grow(14 + navigation.map_type_step))
		occupied.append(Rect2(navigation.plot_point(Vector3(position.x, 0, position.z)), Vector2.ZERO).grow(2))
	for key: String in labels:
		var rect := labels[key]
		check(bounds.encloses(rect), "%s stays inside the plot below its header" % key)
		check(not occupied.any(func(other: Rect2): return other.intersects(rect)), "%s clears markers, rings and other names" % key)
		occupied.append(rect)
		for point: Vector2 in [rect.position + Vector2.ONE, rect.get_center(), rect.end - Vector2.ONE]:
			check(navigation.contact_at(point) == ("" if key == "you" else key), "%s picks consistently across its caption" % key)


## The map opens on what is listed, and holds that frame while ships move.
func check_opening_frame(navigation: FlightNavigation) -> void:
	var chart := Rect2(Vector2(0, navigation.plot_header()), navigation.plot.size - Vector2(0, navigation.plot_header()))
	var spots: Array = navigation.contacts().map(func(contact: Dictionary): return navigation.plot_point(contact["position"]))
	spots.append(navigation.plot_point(sector.player.position))
	check(navigation.view_zoom == 1.0 and navigation.view_offset.is_zero_approx(), "The chart opens at 100%")
	check(spots.all(func(at: Vector2): return chart.has_point(at)), "Every listed contact opens inside the chart")
	var closest := maxf(1.0, Sector.flight_radius(sector.map_id) / navigation.FRAME_LEAST)
	check(navigation.frame_zoom >= 1.0 and navigation.frame_zoom <= closest, "The opening frame stays between its closest view and the flight limit")
	var station := navigation.plot_point(Sector.STATION_POSITION)
	var home := sector.aliens[4].position
	sector.aliens[4].position += Vector3(900, 0, 900)
	navigation.update_contacts()
	check(navigation.plot_point(Sector.STATION_POSITION).is_equal_approx(station), "A moving ship does not shift the frame")
	navigation.reset_view()
	check(navigation.plot_point(Sector.STATION_POSITION).is_equal_approx(station), "Reset view returns to the opening frame")
	sector.aliens[4].position = home
	navigation.update_contacts()


## Range rings measure from the ship, stay inside the flight limit and leave the
## limit itself on the sector.
func check_ranges(navigation: FlightNavigation) -> void:
	var plot := navigation.plot
	var ship := sector.player.position
	var limit := Sector.flight_radius(sector.map_id)
	plot.queue_redraw()
	await process_frame
	await process_frame
	var step: float = plot.range_step()
	check(step in plot.RANGE_STEPS and step * 2.0 < limit, "Range rings use a round step that suits the sector")
	for ring in plot.RANGES:
		for index in [0, 18, 41]:
			var bearing := Vector3(plot.circle[index].x, 0, plot.circle[index].y)
			var spot := ship + bearing * step * (ring + 1)
			check(plot.rings[ring][index].distance_to(navigation.plot_point(spot)) < 0.1, "Ring %d is %d m from YOU" % [ring, step * (ring + 1)])
			check(spot.distance_to(SectorMaps.origin(sector.map_id)) < limit or is_zero_approx(plot.ring_colors[ring][index].a), "A range ring ends at the flight limit")
		check(plot.rim[0].distance_to(navigation.plot_point(SectorMaps.origin(sector.map_id) + Vector3.RIGHT * limit)) < 0.1, "The flight limit stays centred on the sector")


## Contacts that share a spot on screen are drawn apart, picked where they are
## drawn, and glide instead of jumping while the view turns and zooms.
func check_separation(navigation: FlightNavigation) -> void:
	var previous := navigation.waypoint_key
	var homes := {}
	for id: int in [0, 2, 3]:
		homes[id] = sector.aliens[id].position
	navigation.waypoint_key = "gate1"
	sector.aliens[0].position = sector.player.position + Vector3(6, 0, 4)
	sector.aliens[2].position = SectorMaps.gate_position(0, 1) + Vector3(0, 8, 0)
	sector.aliens[3].position = sector.aliens[2].position
	navigation.reset_view()
	navigation.ensure_markers()
	var markers := navigation.markers
	check(navigation.marker_point("you").is_equal_approx(navigation.plot_point(sector.player.position)), "YOU keeps its true position")
	check(navigation.marker_point("gate1").distance_to(navigation.plot_point(SectorMaps.gate_position(0, 1))) < 1.0, "Hostiles make room for the waypoint gate")
	check(markers.by_key["alien0"].displaced() and markers.by_key["alien2"].displaced() and markers.by_key["alien3"].displaced(), "Covered hostiles move aside and get a leader")
	check_apart(markers, "at rest")
	for item in markers.items:
		if item.key != "you" and Rect2(Vector2.ZERO, navigation.plot.size).has_point(item.point):
			check(navigation.contact_at(item.point) == item.key, "%s is picked where it is drawn" % item.key)
	var labels := {}
	var moved := 0.0
	var hops := 0
	for frame in 150:
		var before := {}
		var anchors := {}
		for item in markers.items:
			before[item.key] = item.point
			anchors[item.key] = item.anchor
			labels[item.key] = item.slot
		if frame < 90:
			navigation.view_yaw += 0.006
		elif frame < 120:
			navigation.zoom_plot(navigation.plot.size * 0.5, 1.012)
		navigation.glide_markers(1.0 / 60.0)
		for item in markers.items:
			moved = maxf(moved, item.point.distance_to(before[item.key]) - item.anchor.distance_to(anchors[item.key]))
			hops += int(item.slot != labels[item.key])
	check(moved < 9.0, "No marker jumps while the chart turns and zooms (largest step %.1f px)" % moved)
	check(hops <= markers.items.size() * 2, "Captions keep their side while the chart turns (%d changes)" % hops)
	check_apart(markers, "after turning")
	check(not navigation.glide_markers(1.0 / 60.0), "A chart at rest asks for no redraw")
	for id: int in homes:
		sector.aliens[id].position = homes[id]
	navigation.waypoint_key = previous
	navigation.reset_view()


func check_apart(markers: RefCounted, moment: String) -> void:
	for i in markers.items.size():
		for j in i:
			var gap: float = markers.items[i].radius + markers.items[j].radius
			check(markers.items[i].point.distance_to(markers.items[j].point) >= gap, "%s and %s are drawn apart %s" % [markers.items[i].key, markers.items[j].key, moment])


func check_crowded_outpost(navigation: FlightNavigation) -> void:
	var previous := navigation.waypoint_key
	var first := sector.aliens[0].position
	var second := sector.aliens[2].position
	navigation.waypoint_key = "station"
	# Put two markers directly over the original upper-right Outpost caption.
	navigation.view_yaw = 0
	navigation.view_pitch = 0
	var scale := navigation.plot_radius() * navigation.frame_zoom / Sector.MAP_RADIUS
	sector.aliens[0].position = Sector.STATION_POSITION + Vector3(22, 9, 0) / scale
	sector.aliens[2].position = Sector.STATION_POSITION + Vector3(52, 14, 0) / scale
	check(navigation.plot_labels().has("station"), "Crowded Outpost keeps its caption")
	check_plot_clearance(navigation)
	navigation.view_yaw = 0.8
	navigation.view_pitch = -0.5
	for zoom: float in [0.6 / navigation.frame_zoom, 3.0]:
		navigation.view_zoom = zoom
		for corner: Vector2 in [Vector2(4, 44), navigation.plot.size - Vector2(4, 4)]:
			navigation.view_offset += corner - navigation.plot_point(Sector.STATION_POSITION)
			check(navigation.plot_labels().has("station"), "Rotated edge waypoint keeps its caption at zoom %s" % zoom)
			check(navigation.contact_at(navigation.marker_point("station")) == "station", "Edge waypoint marker remains clickable")
			check_plot_clearance(navigation)
	navigation.waypoint_key = previous
	sector.aliens[0].position = first
	sector.aliens[2].position = second
	navigation.reset_view()


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	sector.show_performance = false
	await sync_physics()
	# Keep pointer tests and captures reproducible. Random homes are tested over ENet.
	var fixture_positions := {0: Vector3(-600, 0, -400), 2: Vector3(-500, -400, 400), 3: Vector3(300, -450, -600), 4: Vector3(400, 200, -700)}
	for id: int in fixture_positions:
		sector.aliens[id].position = fixture_positions[id]
	var navigation := sector.hud.navigation
	var transform := Transform3D(Basis.from_euler(Vector3(0.4, 1.2, 0.0)), Vector3(100, 200, 300))
	check(FlightNavigation.relative_position(transform, transform * Vector3(40, 25, -100)).is_equal_approx(Vector3(40, 25, -100)), "Radar follows both ship yaw and pitch with forward at top")
	check(FlightNavigation.compass_point(Vector3(1, 1, -1)).x > 0 and FlightNavigation.compass_point(Vector3(1, 1, -1)).y < 0, "Compass guides right and up")
	check(FlightNavigation.turn_hint(Vector3(0, 0, 100)).contains("BEHIND"), "Behind guidance asks pilot to turn around")
	check(FlightNavigation.turn_hint(Vector3(0, 0, -100)).contains("ALIGNED"), "Forward guidance confirms alignment")
	for step in range(10):
		navigation.change_range(-1)
	check(navigation.range_index == 0, "Radar range stops at minimum")
	for step in range(10):
		navigation.change_range(1)
	check(navigation.range_index == navigation.RANGES.size() - 1, "Radar range stops at maximum")
	navigation.change_range(1 - navigation.range_index)
	for pixels in [Vector2i(960, 600), Vector2i(1440, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]:
		root.size = pixels
		root.content_scale_size = pixels
		DisplayServer.window_set_size(pixels)
		sector.player.position = Vector3(500, 350, 600)
		sector.player.rotation = Vector3(0.1, 0.5, 0)
		sector.aliens[1].position = Vector3(600, 440, 320)
		sector.select_target(sector.aliens[1])
		await capture("map-navigation-%d" % pixels.x)
		check(navigation.waypoint_key == "alien1", "Manual target becomes destination at %d" % pixels.x)
		await click_at(navigation.range_more.get_global_rect().get_center())
		check(navigation.range_index == 2, "Mouse range button increases radar range")
		await click_at(navigation.range_less.get_global_rect().get_center())
		check(navigation.range_index == 1, "Mouse range button decreases radar range")
		sector.auto_fire = true
		sector.player.steering = true
		tap_key(KEY_M)
		await sync_physics()
		check(navigation.overview.visible and sector.paused and not sector.auto_fire and not sector.player.steering, "M opens overview and releases flight/fire controls")
		await capture("map-overview-%d" % pixels.x)
		check_plot_clearance(navigation)
		check_opening_frame(navigation)
		var panel := navigation.overview.get_global_rect()
		check(panel.get_center().distance_to(Vector2(pixels) * 0.5) <= 1, "Map stays centered at %d" % pixels.x)
		if pixels.x >= 1920:
			var chart := navigation.plot.get_global_rect()
			check(chart.size.x >= pixels.x * 0.55 and chart.size.y >= pixels.y * 0.55, "Desktop plot fills most of both axes at %d" % pixels.x)
			check(navigation.plot_radius() >= pixels.y * 0.26, "Sector projection grows with the chart")
			check(not navigation.plot.changed(), "A still chart is not redrawn")
			check(navigation.plot_labels()["alien1"].size.y >= 24 and navigation.contact_buttons["alien1"].button_pressed, "Selected destination has a large caption and active contact row")
		check_crowded_outpost(navigation)
		await check_ranges(navigation)
		check_separation(navigation)
		for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			var previous_yaw := navigation.view_yaw
			var previous_pitch := navigation.view_pitch
			await drag_map(navigation, button)
			check(navigation.view_yaw > previous_yaw and navigation.view_pitch > previous_pitch and sector.player.rotation.is_equal_approx(Vector3(0.1, 0.5, 0)), "Mouse %d rotates overview horizontally and vertically without steering" % button)
			check(navigation.overview.visible and navigation.waypoint_key == "alien1", "Dragging from a contact does not select it or close overview")
			if button == MOUSE_BUTTON_LEFT:
				await capture("map-overview-rotated-%d" % pixels.x)
			await click_at(navigation.reset_button.get_global_rect().get_center())
			check(is_equal_approx(navigation.view_yaw, -0.55) and is_equal_approx(navigation.view_pitch, atan2(0.55, 0.7)), "Reset view restores rotation")
		var zoom_point := navigation.plot_point(sector.aliens[1].position)
		await scroll_map(navigation.plot.global_position + zoom_point, true)
		check(navigation.view_zoom > 1 and navigation.plot_point(sector.aliens[1].position).is_equal_approx(zoom_point), "Plain wheel zooms around the contact under the cursor")
		await scroll_map(navigation.plot.global_position + zoom_point, false)
		check(is_equal_approx(navigation.view_zoom, 1), "Plain wheel down zooms back out")
		await scroll_map(navigation.plot.global_position + zoom_point, true, true)
		check(navigation.view_zoom > 1, "Holding Ctrl does not block wheel zoom")
		navigation.reset_view()
		for step in range(12):
			await scroll_map(navigation.plot.get_global_rect().get_center(), true)
		check(is_equal_approx(navigation.view_zoom, 3), "Zoom stops at readable maximum")
		await capture("map-overview-zoom-%d" % pixels.x)
		await click_at(navigation.reset_button.get_global_rect().get_center())
		check(navigation.view_zoom == 1 and navigation.view_offset.is_zero_approx(), "Reset view restores zoom and cursor offset")
		for step in range(12):
			await scroll_map(navigation.plot.get_global_rect().get_center(), false)
		check(is_equal_approx(navigation.view_zoom * navigation.frame_zoom, 0.6), "Zoom stops at full-sector minimum")
		navigation.reset_view()
		var label_rect := navigation.plot_labels()["alien1"]
		var hover := InputEventMouseMotion.new()
		hover.position = navigation.plot.global_position + label_rect.get_center()
		root.push_input(hover)
		await process_frame
		check(navigation.plot.hovered_key == "alien1" and navigation.plot.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "Map names show a clickable hover highlight")
		await click_at(navigation.plot.global_position + label_rect.get_center())
		check(sector.target == sector.aliens[1] and not navigation.overview.visible and not sector.paused, "Map name selects an alien destination and returns to flight")
		navigation.open_overview()
		await sync_physics()
		var alien_position := sector.aliens[1].position
		# Click the stem beyond the marker's own pick radius. The smallest chart
		# draws this stem shorter than that, so zoom in there as a player would.
		if pixels.x == 960:
			navigation.zoom_plot(navigation.plot_point(alien_position), 2.4)
		var marker := navigation.marker_point("alien1")
		var stem := navigation.plot_floor(alien_position) - marker
		var reach := navigation.PLOT_PICK_RADIUS + navigation.map_type_step + 2
		check(stem.length() > reach, "The height stem is longer than its marker at %d" % pixels.x)
		var stem_point := marker + stem.limit_length(reach)
		await click_at(navigation.plot.global_position + stem_point)
		check(not navigation.overview.visible and navigation.waypoint_key == "alien1", "Height stem selects its destination directly on the map at %d" % pixels.x)
		navigation.reset_view()
		navigation.open_overview()
		check(not sector.settings_menu.pause_panel.visible, "Overview owns its menu without pause panel overlay")
		check(Rect2(Vector2.ZERO, Vector2(pixels)).encloses(navigation.overview.get_global_rect()), "Overview fits %d window" % pixels.x)
		await click_at(navigation.plot.global_position + navigation.marker_point("station"))
		check(navigation.waypoint_key == "station" and sector.target == null and not sector.paused, "Map contact chooses station waypoint and resumes")
		navigation.open_overview()
		await click_at(navigation.contact_buttons["alien1"].get_global_rect().get_center())
		check(sector.target == sector.aliens[1] and navigation.waypoint_key == "alien1" and not sector.paused, "Contact row chooses alien and resumes")
		navigation.open_overview()
		tap_key(KEY_ESCAPE)
		await sync_physics()
		check(not navigation.overview.visible and not sector.paused, "Esc closes overview directly to flight")
	root.size = Vector2i(960, 600)
	root.content_scale_size = root.size
	DisplayServer.window_set_size(root.size)
	var player := sector.player
	player.position = Vector3(0, 300, Sector.MAP_RADIUS - 80)
	player.rotation = Vector3.ZERO
	await capture("map-edge-approach")
	Input.action_press("backward")
	for frame in range(240):
		sector.set_paused(false)
		sector._physics_process(1.0 / 60.0)
		await physics_frame
	Input.action_release("backward")
	check(player.position.length() > Sector.MAP_RADIUS and player.radiation_exposure > 0, "Flight crosses boundary and builds radiation exposure")
	check(player.hull < player.max_hull and player.alive, "Radiation damages the live ship")
	check(navigation.destination()["key"] == "safe", "Radiation overrides guidance with closest safe point")
	await capture("map-radiation")
	player.look_at(Vector3.ZERO, Vector3.UP)
	Input.action_press("forward")
	for frame in range(300):
		sector.set_paused(false)
		sector._physics_process(1.0 / 60.0)
		await physics_frame
		if player.position.length() < Sector.MAP_RADIUS - 50:
			break
	Input.action_release("forward")
	check(player.position.length() < Sector.MAP_RADIUS and player.radiation_exposure == 0, "Turning inward returns freely and stops radiation")
	check(navigation.destination()["key"] == navigation.waypoint_key, "Re-entry restores chosen destination")
	await capture("map-safe-return")
	navigation.open_overview()
	sector.player.alive = false
	await create_timer(0.05).timeout
	check(not navigation.overview.visible and not sector.paused, "Rescue closes overview and releases menu state")
	sector.player.reset_health()
	sector.select_target(null)
	await create_timer(0.05).timeout
	check(navigation.waypoint_key == "station", "Cleared alien target returns guidance to outpost")
	print("Map flight replay: %d passed, %d failed" % [checks - failures, failures])
	sector.free()
	quit(0 if failures == 0 else 1)
