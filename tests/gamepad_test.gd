extends "res://tests/encounter_test.gd"
## A whole session driven by simulated controller events: docked menus, launch,
## analog flight, combat buttons, the map, quickslot and HUD editing, rebinding,
## prompt switching and persistence. Run rendered to save captures in
## build/validation at 960x600 and 2560x1440.

const G := preload("res://scripts/gamepad_bindings.gd")


func pad(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	event.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(event)
	await process_frame
	await process_frame


func tap(button: JoyButton) -> void:
	await pad(button, true)
	await pad(button, false)


func axis(which: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = which
	event.axis_value = value
	Input.parse_input_event(event)
	await process_frame
	await process_frame


func trigger(which: JoyAxis) -> void:
	await axis(which, 1.0)
	await axis(which, 0.0)


func chord(button: JoyButton) -> void:
	await pad(JOY_BUTTON_LEFT_SHOULDER, true)
	await tap(button)
	await pad(JOY_BUTTON_LEFT_SHOULDER, false)


## The headless display server has no cursor to hide.
func cursor(mode: Input.MouseMode) -> bool:
	return DisplayServer.get_name() == "headless" or Input.mouse_mode == mode


func focused() -> Control:
	return root.gui_get_focus_owner()


func wait_for(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true


func run() -> void:
	check_bindings()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	var ready := await wait_for(func() -> bool: return sector.session.received_snapshot and not sector.session.combat.inventory.is_empty() and not sector.main_menu.fx.boot.running, 60.0)
	check(ready, "The offline pilot docks")
	if not ready:
		finish()
		return
	await check_console()
	await check_rebinding()
	await check_flight()
	await check_flight_menus()
	await captures()
	await check_restore()
	finish()


func check_bindings() -> void:
	var pads := G.new()
	var used := {}
	for action: String in G.DEFAULTS:
		check(G.valid(action, G.DEFAULTS[action]) and not used.has(G.DEFAULTS[action]), "%s has its own default button" % action)
		used[G.DEFAULTS[action]] = true
		check(action in G.actions(), "%s is offered in Settings" % action)
	check(pads.code_for("evade") == JOY_BUTTON_RIGHT_STICK and pads.label("evade") == "R3", "R3 fires the evasive burst")
	check(pads.label("repair") == "LB+X" and pads.label("forward") == "LS ↑" and pads.label("pause_game") == "Start", "Labels name chords, sticks and the menu button")
	check(pads.action_for(JOY_BUTTON_X, false) == "rocket" and pads.action_for(JOY_BUTTON_X, true) == "repair", "The second-function button selects the chord")
	check(pads.action_for(JOY_BUTTON_LEFT_STICK, true) == "cruise", "A button without a chord keeps its function")
	check(pads.rebind("rocket", JOY_BUTTON_Y) and pads.code_for("launcher") == JOY_BUTTON_X, "An occupied button swaps")
	check(not pads.rebind("rocket", JOY_BUTTON_START) and not pads.rebind("rocket", JOY_BUTTON_LEFT_SHOULDER), "Start and the second-function button are reserved")
	check(pads.rebind(G.SHIFT, JOY_BUTTON_RIGHT_SHOULDER) and pads.code_for("cycle_target") == JOY_BUTTON_LEFT_SHOULDER and pads.code_for("select_target") == G.CHORD + JOY_BUTTON_LEFT_SHOULDER, "Moving the second-function button keeps every chord reachable")
	check(pads.rebind("repair", JOY_BUTTON_MISC1), "A free button takes an action")
	pads.sensitivity = 1.65
	pads.dead_zone = 0.22
	pads.invert_y = true
	var file := ConfigFile.new()
	pads.save_to(file)
	var loaded := G.new()
	loaded.load_from(file)
	check(loaded.buttons == pads.buttons and is_equal_approx(loaded.sensitivity, 1.65) and is_equal_approx(loaded.dead_zone, 0.22) and loaded.invert_y, "Controller settings survive saving")
	var broken := ConfigFile.new()
	broken.set_value("gamepad", "sensitivity", "fast")
	broken.set_value("gamepad", "dead_zone", 9.0)
	broken.set_value("gamepad", "invert_y", 1)
	broken.set_value("gamepad_bindings", "fire", JOY_BUTTON_START)
	broken.set_value("gamepad_bindings", "boost", JOY_BUTTON_A)
	loaded = G.new()
	loaded.load_from(broken)
	check(loaded.sensitivity == 1.0 and loaded.dead_zone == G.DEAD_ZONE_RANGE.y and not loaded.invert_y, "Malformed response values keep usable ones")
	check(loaded.code_for("fire") == G.RIGHT_TRIGGER and loaded.code_for("boost") == JOY_BUTTON_A and loaded.code_for("move_up") == G.NONE, "Saved buttons win over a default that wants the same one")
	check(G.shape(Vector2(0.1, 0.1), 0.15, 1.7) == Vector2.ZERO and is_equal_approx(G.shape(Vector2(1, 0), 0.15, 1.7).x, 1.0), "The dead zone rests at zero and full deflection reaches one")
	var half := G.shape(Vector2(0.55, 0), 0.15, 1.7).x
	check(half > 0.2 and half < 0.4, "The response curve softens the middle of the stick")


func check_console() -> void:
	var menu := sector.main_menu
	check(not GamepadInput.active and GameSettings.binding_text("fire") == "Space", "Prompts start on the keyboard")
	await axis(JOY_AXIS_RIGHT_X, 0.2)
	check(not GamepadInput.active, "Stick drift does not take over from the mouse")
	await axis(JOY_AXIS_RIGHT_X, 0.0)
	await tap(JOY_BUTTON_DPAD_LEFT)
	check(GamepadInput.active and cursor(Input.MOUSE_MODE_HIDDEN), "A button switches to the controller and hides the cursor")
	check(focused() == menu.navigation["overview"], "Left from Start reaches the open page in the rail")
	await tap(JOY_BUTTON_DPAD_DOWN)
	check(focused() == menu.navigation["hangar"], "The D-pad walks the rail")
	await tap(JOY_BUTTON_A)
	check(sector.equipment_menu.visible, "A opens the focused page")
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(focused() != null and sector.equipment_menu.is_ancestor_of(focused()), "Right moves from the rail into the page")
	await check_equipment()
	await tap(JOY_BUTTON_B)
	check(menu.home.visible, "B returns to Overview")
	for page: String in ["hangar", "shop", "cargo", "refining", "skylab", "research", "quests", "gates", "settings"]:
		await tap(JOY_BUTTON_RIGHT_SHOULDER)
		check(menu.selected_page == page and menu.page_node(page).is_visible_in_tree(), "RB opens %s" % page)
		await tap(JOY_BUTTON_DPAD_RIGHT)
		check(focused() != null and menu.page_node(page).is_ancestor_of(focused()), "%s takes focus from the rail" % page)
		await check_reachable(page)
		check(menu.hint_gamepad.text.contains("LB / RB"), "The hint bar names controller buttons on %s" % page)


## Every control on a page can be reached with the D-pad from its first one.
func check_reachable(page: String) -> void:
	var navigation := sector.gamepad.navigation
	var panel := sector.main_menu.page_node(page)
	var wanted: Array[Control] = []
	navigation.collect(panel, wanted)
	var seen := {focused(): true}
	var queue: Array[Control] = [focused()]
	while not queue.is_empty():
		var control: Control = queue.pop_front()
		navigation.focus(control)
		await process_frame
		for step: Vector2i in GamepadNavigation.DIRECTIONS.values():
			var next: Control = null
			# A scrolled list may need several steps before focus leaves it.
			for attempt in 12:
				next = navigation.neighbour(control, step)
				if next != null or step.x != 0:
					break
				await process_frame
			if next != null and panel.is_ancestor_of(next) and not seen.has(next):
				seen[next] = true
				queue.append(next)
	var missing: Array[String] = []
	for control in wanted:
		if not seen.has(control):
			missing.append("%s %s" % [control.get_class(), control.get("text")])
	check(missing.is_empty(), "%s: every control is reachable, missing %s" % [page, missing])


func check_equipment() -> void:
	var screen := sector.equipment_menu
	var fitted: EquipmentTile = screen.slots["laser1"]
	var item := fitted.item_id
	check(not item.is_empty(), "The starter laser is fitted")
	sector.gamepad.navigation.focus(fitted)
	await tap(JOY_BUTTON_X)
	var moved := await wait_for(func() -> bool: return sector.session.combat.inventory["items"][item]["ship"].is_empty() and not sector.session.combat.station_pending)
	check(moved, "X stores a fitted item without dragging")
	var stored: EquipmentTile
	await process_frame
	await process_frame
	for node: Node in screen.find_children("*", "Button", true, false):
		if node is EquipmentTile and node.slot.is_empty() and node.item_id == item:
			stored = node
	check(stored != null, "The stored item has an inventory tile")
	if stored == null:
		return
	sector.gamepad.navigation.focus(stored)
	await tap(JOY_BUTTON_X)
	moved = await wait_for(func() -> bool: return not sector.session.combat.inventory["items"][item]["ship"].is_empty() and not sector.session.combat.station_pending)
	check(moved, "X equips a stored item without dragging")


func check_rebinding() -> void:
	var menu := sector.settings_menu
	var card := menu.controller
	var navigation := sector.gamepad.navigation
	check(menu.panel.visible, "Settings is open for rebinding")
	menu.tabs.current_tab = 0
	navigation.focus(menu.tabs.get_tab_bar())
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(menu.tabs.current_tab == 1, "Left and right change a focused tab")
	await trigger(JOY_AXIS_TRIGGER_LEFT)
	check(menu.tabs.current_tab == 0 and focused() != menu.tabs.get_tab_bar(), "LT returns to Controls and enters the page")
	check(card.card.get_index() == 0, "The controller card leads the page while a controller is used")
	navigation.focus(card.sensitivity)
	var before := card.sensitivity.value
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(card.sensitivity.value > before and is_equal_approx(sector.settings.gamepad.sensitivity, card.sensitivity.value), "Right raises the focused sensitivity")
	navigation.focus(card.invert_y)
	await tap(JOY_BUTTON_A)
	check(sector.settings.gamepad.invert_y, "A toggles inverted steering")
	navigation.focus(card.buttons["rocket"])
	await tap(JOY_BUTTON_A)
	check(card.pending == "rocket" and menu.pending_action.is_empty(), "A starts listening for a button")
	await tap(JOY_BUTTON_Y)
	check(card.pending.is_empty() and sector.settings.gamepad.code_for("rocket") == JOY_BUTTON_Y and sector.settings.gamepad.code_for("launcher") == JOY_BUTTON_X, "The pressed button is bound and the occupied one swaps")
	check(card.buttons["launcher"].text == "X" and GameSettings.binding_text("rocket") == "Y", "Settings and prompts show the new buttons")
	navigation.focus(card.buttons["autopilot"])
	await tap(JOY_BUTTON_A)
	await chord(JOY_BUTTON_LEFT_STICK)
	check(sector.settings.gamepad.code_for("autopilot") == G.CHORD + JOY_BUTTON_LEFT_STICK, "Holding LB binds a second function")
	navigation.focus(card.buttons["repair"])
	await tap(JOY_BUTTON_A)
	await tap(JOY_BUTTON_START)
	check(card.pending.is_empty() and sector.settings.gamepad.code_for("repair") == G.DEFAULTS["repair"], "Start cancels a rebind")
	check(menu.binding_buttons["fire"].text == "SPACE", "The keyboard list keeps showing keys")
	navigation.focus(menu.binding_buttons["fire"])
	await tap(JOY_BUTTON_A)
	check(menu.pending_action == "fire", "A can start a keyboard rebind")
	await tap(JOY_BUTTON_A)
	check(menu.pending_action.is_empty() and sector.settings.bindings["fire"] == KEY_SPACE and menu.panel.visible, "A controller button cancels it without binding a key")
	var saved := GameSettings.new()
	saved.load_from()
	check(saved.gamepad.code_for("rocket") == JOY_BUTTON_Y and saved.gamepad.invert_y and saved.bindings == sector.settings.bindings, "Controller changes are saved without touching the keyboard bindings")
	# A dropdown is a window of its own.
	menu.tabs.current_tab = 2
	await process_frame
	navigation.focus(menu.hud_scale)
	await tap(JOY_BUTTON_A)
	check(menu.hud_scale.get_popup().visible, "A opens a dropdown")
	await tap(JOY_BUTTON_DPAD_DOWN)
	await tap(JOY_BUTTON_A)
	check(not menu.hud_scale.get_popup().visible and sector.settings.hud_scale != HudScale.AUTO, "The dropdown is chosen with the controller")
	await tap(JOY_BUTTON_A)
	await tap(JOY_BUTTON_B)
	check(not menu.hud_scale.get_popup().visible and menu.panel.visible, "B closes the dropdown and not the page")
	sector.settings.hud_scale = HudScale.AUTO
	navigation.focus(menu.frame_rate_limit)
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(menu.frame_rate_limit.text == "10", "Left and right change a number field")
	await tap(JOY_BUTTON_DPAD_LEFT)
	menu.reset_button.pressed.emit()
	check(sector.settings.gamepad.buttons == G.DEFAULTS and not sector.settings.gamepad.invert_y, "Restore defaults covers the controller")


func check_flight() -> void:
	await tap(JOY_BUTTON_B)
	await process_frame
	check(focused() == sector.main_menu.start_button, "Overview focuses Start")
	await tap(JOY_BUTTON_A)
	check(await wait_for(func() -> bool: return not sector.preflight and not sector.paused), "A launches the ship")
	var ship := sector.player
	await axis(JOY_AXIS_LEFT_Y, -1.0)
	check(ship.read_movement().z < -0.95, "The left stick thrusts forward")
	await create_timer(0.4).timeout
	check(sector.departure == null and ship.velocity.length() > 3.0, "The stick ends the launch shot and moves the ship through the server path")
	await axis(JOY_AXIS_LEFT_Y, -0.5)
	var partial := ship.read_movement()
	check(partial.z < -0.15 and partial.z > -0.6, "Half deflection gives partial thrust")
	var wire := FlightInput.quantize_movement(partial)
	check(wire.distance_to(partial) < 0.01, "Partial thrust survives the input packet")
	await axis(JOY_AXIS_LEFT_Y, 0.0)
	await axis(JOY_AXIS_LEFT_X, 0.8)
	check(ship.read_movement().x > 0.4, "The left stick strafes")
	await axis(JOY_AXIS_LEFT_X, 0.0)
	check(ship.read_movement() == Vector3.ZERO, "A released stick stops thrusting")
	await pad(JOY_BUTTON_A, true)
	check(ship.read_movement().y > 0.9, "A climbs while held")
	await pad(JOY_BUTTON_A, false)
	check(ship.read_movement().y == 0.0, "Releasing A stops the climb")
	await pad(JOY_BUTTON_B, true)
	check(ship.read_movement().y < -0.9, "B descends while held")
	await pad(JOY_BUTTON_B, false)
	var yaw := ship.rotation.y
	await axis(JOY_AXIS_RIGHT_X, 1.0)
	await create_timer(0.3).timeout
	await axis(JOY_AXIS_RIGHT_X, 0.0)
	check(wrapf(ship.rotation.y - yaw, -PI, PI) < -0.2 and not ship.steering, "The right stick steers right without a held button")
	await create_timer(0.3).timeout
	var pitch := ship.rotation.x
	await axis(JOY_AXIS_RIGHT_Y, -1.0)
	await create_timer(0.25).timeout
	await axis(JOY_AXIS_RIGHT_Y, 0.0)
	check(ship.rotation.x > pitch + 0.1, "Stick up raises the nose")
	await create_timer(0.3).timeout
	pitch = ship.rotation.x
	sector.settings.gamepad.invert_y = true
	await axis(JOY_AXIS_RIGHT_Y, -1.0)
	await create_timer(0.25).timeout
	await axis(JOY_AXIS_RIGHT_Y, 0.0)
	check(ship.rotation.x < pitch - 0.1, "Invert Y lowers it")
	sector.settings.gamepad.invert_y = false
	await axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	check(Input.is_action_pressed("boost"), "LT holds boost")
	await axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	check(not Input.is_action_pressed("boost"), "Releasing LT ends boost")
	await axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	sector.gamepad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not Input.is_action_pressed("boost"), "Losing window focus releases held buttons")
	await axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await axis(JOY_AXIS_LEFT_Y, -1.0)
	await tap(JOY_BUTTON_LEFT_STICK)
	check(sector.read_cruise(), "L3 engages cruise and keeps it while thrusting")
	await tap(JOY_BUTTON_LEFT_STICK)
	check(not sector.read_cruise(), "A second press disengages it")
	await tap(JOY_BUTTON_LEFT_STICK)
	await axis(JOY_AXIS_LEFT_Y, 0.0)
	check(await wait_for(func() -> bool: return not sector.read_cruise(), 3.0), "Letting go of the stick ends cruise")
	await check_evade()
	await check_combat()
	# Prompts follow the device used last.
	check(GameSettings.binding_text("fire") == "RT" and sector.hud.navigation.map_button.text == "Map", "Prompts show controller buttons")
	check(Story.hint({"hint": Story.STEPS[0]["hint"]}).contains("Steer with RS") or not Story.STEPS[0]["hint"].contains("{steer}"), "Hints describe the stick rather than the mouse")
	await tap_key(KEY_ALT)
	check(not GamepadInput.active and GameSettings.binding_text("fire") == "Space" and cursor(Input.MOUSE_MODE_VISIBLE), "A key switches prompts back and shows the cursor")
	check(sector.hud.navigation.map_button.text == "Map [M]", "Fixed captions switch back too")
	check(ship.read_movement() == Vector3.ZERO, "An idle controller adds no thrust")


func check_evade() -> void:
	var ship := sector.player
	check(await wait_for(ship.evade_available, 6.0), "The burst is ready")
	await axis(JOY_AXIS_LEFT_X, -0.7)
	await create_timer(0.2).timeout
	var side := ship.global_basis.x
	await tap(JOY_BUTTON_RIGHT_STICK)
	check(await wait_for(func() -> bool: return ship.evade_cooldown > 0, 2.0), "R3 fires the evasive burst")
	check(ship.velocity.dot(side) < -20.0, "The burst follows the left stick: %.0f m/s" % ship.velocity.dot(side))
	await axis(JOY_AXIS_LEFT_X, 0.0)


func check_combat() -> void:
	var near: Array[Alien] = []
	var camera := sector.player.camera
	sector.set_physics_process(false)
	for enemy: Alien in sector.aliens.values():
		if near.size() < 2 and enemy.alive:
			near.append(enemy)
	check(near.size() == 2, "Two contacts exist for targeting")
	var place := func() -> void:
		for index in near.size():
			near[index].visible = true
			near[index].global_position = camera.global_position - camera.global_basis.z * 160 + camera.global_basis.x * (4 + 30 * index)
	place.call()
	sector.select_target(null)
	var first := sector.nearest_target(sector.aim_point())
	check(first != null, "A contact is in view")
	await pad(JOY_BUTTON_RIGHT_SHOULDER, true)
	place.call()
	await pad(JOY_BUTTON_RIGHT_SHOULDER, false)
	var locked := sector.target
	check(locked is Alien, "RB locks a contact")
	place.call()
	await tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(sector.target is Alien and sector.target != locked, "Pressing RB again steps to the next contact")
	await axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	check(sector.auto_fire, "RT turns automatic fire on")
	await axis(JOY_AXIS_TRIGGER_RIGHT, 0.6)
	await axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	check(sector.auto_fire, "A wavering trigger does not toggle twice")
	await axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await trigger(JOY_AXIS_TRIGGER_RIGHT)
	check(not sector.auto_fire, "A second pull turns it off")
	var seen: Array[String] = []
	var listener := ActionListener.new()
	listener.seen = seen
	sector.add_child(listener)
	await tap(JOY_BUTTON_X)
	await tap(JOY_BUTTON_Y)
	await tap(JOY_BUTTON_DPAD_UP)
	for button: JoyButton in [JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_LEFT]:
		await chord(button)
	await pad(JOY_BUTTON_LEFT_SHOULDER, true)
	await trigger(JOY_AXIS_TRIGGER_LEFT)
	await trigger(JOY_AXIS_TRIGGER_RIGHT)
	await pad(JOY_BUTTON_LEFT_SHOULDER, false)
	check(seen == ["rocket", "launcher", "quickslot_1", "repair", "autopilot", "jump_gate", "relay_jump", "select_target", "quickslot_8", "quickslot_9", "quickslot_10"], "Buttons and chords raise their actions once: %s" % [seen])
	listener.queue_free()
	sector.autopilot.cancel()
	sector.select_target(null)
	sector.set_physics_process(true)


class ActionListener extends Node:
	var seen: Array[String]

	func _input(event: InputEvent) -> void:
		if event is InputEventAction and event.pressed:
			seen.append(event.action)


func check_flight_menus() -> void:
	var hud := sector.hud
	await tap(JOY_BUTTON_BACK)
	check(hud.navigation.overview.visible, "Select opens the map")
	await process_frame
	check(focused() != null and hud.navigation.overview.is_ancestor_of(focused()), "The map takes focus")
	var yaw := hud.navigation.view_yaw
	await axis(JOY_AXIS_RIGHT_X, 1.0)
	await create_timer(0.1).timeout
	await axis(JOY_AXIS_RIGHT_X, 0.0)
	check(hud.navigation.view_yaw > yaw, "The right stick rotates the map")
	var zoom := hud.navigation.view_zoom
	await trigger(JOY_AXIS_TRIGGER_RIGHT)
	check(hud.navigation.view_zoom > zoom, "RT zooms the map")
	await tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(hud.navigation.tabs.current_tab == 1 and focused() == hud.navigation.network_plot, "RB shows the connected maps")
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(hud.navigation.network_plot.keyboard_map >= 0, "The D-pad chooses a sector")
	await tap(JOY_BUTTON_B)
	check(not hud.navigation.overview.visible and not sector.paused, "B returns to flight")
	await chord(JOY_BUTTON_BACK)
	check(hud.navigation.overview.visible and hud.navigation.tabs.current_tab == 2, "LB+Select opens the journal")
	await tap(JOY_BUTTON_START)
	check(not hud.navigation.overview.visible, "Start leaves it")
	await tap(JOY_BUTTON_START)
	await process_frame
	var menu := sector.settings_menu
	check(menu.pause_panel.visible and focused() == menu.resume_button, "Start opens the flight menu on Resume")
	check(menu.quickslots_button.visible and menu.hud_editor_button.visible, "The flight menu offers the controller's editors")
	await tap(JOY_BUTTON_START)
	check(not sector.paused, "Start resumes")
	await tap(JOY_BUTTON_START)
	await process_frame
	sector.gamepad.navigation.focus(menu.quickslots_button)
	await tap(JOY_BUTTON_A)
	await process_frame
	await check_quickslots()
	await tap(JOY_BUTTON_START)
	await process_frame
	sector.gamepad.navigation.focus(menu.hud_editor_button)
	await tap(JOY_BUTTON_A)
	await process_frame
	await check_layout()


func check_quickslots() -> void:
	var bar := sector.hud.ammo_bar
	var navigation := sector.gamepad.navigation
	check(bar.slot_editing and not sector.paused, "Quickslots opens the item picker")
	check(focused() is QuickslotTile or bar.picker.is_ancestor_of(focused()), "The picker takes focus")
	navigation.focus(bar.tiles[9])
	await tap(JOY_BUTTON_X)
	check(bar.selected_slot == 9, "X selects a slot")
	for tile in bar.picker_tiles:
		if tile.action_id == "ammo:x2":
			navigation.focus(tile)
	await tap(JOY_BUTTON_A)
	check(bar.config.slots[9] == "ammo:x2", "A assigns the focused item without dragging")
	await tap(JOY_BUTTON_B)
	check(not bar.slot_editing and bar.tiles[0].focus_mode == Control.FOCUS_NONE and focused() == null, "B closes the picker and releases focus")
	bar.config.reset_slots()


func check_layout() -> void:
	var layout := sector.hud.layout
	var navigation := sector.gamepad.navigation
	check(layout.editing, "HUD layout opens the editor")
	navigation.focus(layout.buttons["radar"])
	check(layout.selected_id == "radar", "Focusing a panel selects it")
	if not layout.shown("radar"):
		await tap(JOY_BUTTON_A)
	var before := layout.rect_for("radar")
	await axis(JOY_AXIS_LEFT_X, -1.0)
	await create_timer(0.2).timeout
	await axis(JOY_AXIS_LEFT_X, 0.0)
	var moved := layout.rect_for("radar")
	check(moved.position.x < before.position.x - 20, "The left stick moves the panel")
	await axis(JOY_AXIS_RIGHT_Y, -1.0)
	await create_timer(0.2).timeout
	await axis(JOY_AXIS_RIGHT_Y, 0.0)
	check(layout.rect_for("radar").size.x > moved.size.x, "The right stick resizes it")
	await tap(JOY_BUTTON_X)
	check(not layout.shown("radar"), "X hides it")
	await tap(JOY_BUTTON_A)
	check(layout.shown("radar") and layout.sidebar.visible, "A shows it again and keeps the list")
	await tap(JOY_BUTTON_B)
	check(not layout.editing and not sector.paused, "B saves and returns to flight")
	layout.reset_layout()


func check_restore() -> void:
	await tap(JOY_BUTTON_START)
	Input.joy_connection_changed.emit(GamepadInput.device, false)
	check(not GamepadInput.active and sector.paused, "Losing the controller pauses and returns to the keyboard")


func shot(label: String) -> void:
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/validation/gamepad-%s-%d.png" % [label, root.size.x])


func captures() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute("res://build/validation")
	var navigation := sector.gamepad.navigation
	for pixels in [Vector2i(960, 600), Vector2i(2560, 1440)]:
		DisplayServer.window_set_size(pixels)
		root.size = pixels
		await create_timer(0.4).timeout
		sector.set_paused(false)
		await tap(JOY_BUTTON_DPAD_DOWN)
		await create_timer(1.5).timeout
		await shot("flight")
		await tap(JOY_BUTTON_START)
		await create_timer(0.3).timeout
		await shot("pause")
		navigation.focus(sector.settings_menu.quickslots_button)
		await tap(JOY_BUTTON_A)
		await shot("quickslots")
		await tap(JOY_BUTTON_B)
		await tap(JOY_BUTTON_START)
		await process_frame
		navigation.focus(sector.settings_menu.hud_editor_button)
		await tap(JOY_BUTTON_A)
		await tap(JOY_BUTTON_DPAD_DOWN)
		await shot("hud-editor")
		await tap(JOY_BUTTON_B)
		await tap(JOY_BUTTON_BACK)
		await shot("map")
		await tap(JOY_BUTTON_B)
		await tap(JOY_BUTTON_START)
		sector.main_menu.select_page("settings")
		sector.settings_menu.tabs.current_tab = 0
		await create_timer(0.6).timeout
		navigation.focus(sector.settings_menu.controller.sensitivity)
		await create_timer(0.4).timeout
		await shot("settings")
		navigation.focus(sector.settings_menu.controller.buttons["quickslot_10"])
		await shot("settings-buttons")
		sector.main_menu.select_page("hangar")
		await create_timer(0.6).timeout
		await tap(JOY_BUTTON_DPAD_RIGHT)
		await create_timer(0.4).timeout
		await shot("hangar")
		sector.set_paused(false)


func finish() -> void:
	print("Gamepad checks: %d passed, %d failed" % [checks - failures, failures])
	sector.queue_free()
	await process_frame
	await TestProfile.drain_audio(self)
	quit(0 if failures == 0 else 1)
