extends "res://tests/encounter_test.gd"
## Uses an isolated APPDATA profile. Also run rendered for screenshots, then -- --restart.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var menu := sector.settings_menu
	if "--restart" in OS.get_cmdline_user_args():
		check(sector.settings.vsync, "VSync preference survives a new process")
		if DisplayServer.get_name() != "headless":
			check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED, "Saved VSync is applied at startup")
		check(is_equal_approx(sector.player.mouse_sensitivity, 0.006), "Sensitivity survives a new process")
		check(sector.settings.bindings.fire == KEY_G and sector.settings.bindings.forward == KEY_S, "Bindings survive a new process")
		check(sector.low_quality and sector.show_performance, "Graphics preferences survive a new process")
		check(is_equal_approx(sector.audio.master, 0.35) and is_equal_approx(sector.audio.effects, 0.45) and sector.audio.muted, "Audio preferences survive a new process")
		check(is_equal_approx(sector.audio.music, 0.51) and is_equal_approx(sector.audio.ambience, 0.29) and is_equal_approx(sector.audio.engines, 0.14) and sector.audio.night_mode, "Music, environment, engines and night mode survive a new process")
		sector.settings = GameSettings.new()
		sector.settings.save()
		sector.audio.master = 0.7
		sector.audio.effects = 0.7
		sector.audio.music = 0.56
		sector.audio.ambience = 0.9
		sector.audio.engines = 0.9
		sector.audio.night_mode = false
		sector.audio.muted = false
		sector.audio.save_preferences()
		finish()
		return

	check(sector.session.menu.visible, "Normal client starts at the connection menu")
	menu.open(true)
	await process_frame
	check(not sector.settings.vsync and not menu.vsync.button_pressed, "VSync is off by default in settings and the menu")
	check(ProjectSettings.get_setting("display/window/vsync/vsync_mode") == DisplayServer.VSYNC_DISABLED, "Project starts with VSync disabled")
	if DisplayServer.get_name() != "headless":
		check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED, "Default VSync is applied to the window")
	menu.vsync.button_pressed = true
	if DisplayServer.get_name() != "headless":
		check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED, "VSync toggle enables synchronization immediately")
	menu.vsync.button_pressed = false
	if DisplayServer.get_name() != "headless":
		check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED, "VSync toggle disables synchronization immediately")
	menu.vsync.button_pressed = true
	menu.sync_controls()
	check(sector.settings.vsync and menu.vsync.button_pressed, "Menu reflects the enabled VSync preference")
	check(menu.panel.visible and not sector.session.menu.visible and sector.paused, "Settings can open before connecting")
	check(menu.tabs.is_tab_hidden(3), "Connection settings hide offline pilot actions")
	check(menu.binding_buttons.size() == GameSettings.ACTIONS.size(), "Controls includes every binding")
	menu.tabs.current_tab = 2
	await process_frame
	await process_frame
	check(menu.preset.global_position.y < menu.hud_scale.global_position.y and menu.reduce_motion.global_position.y < menu.renderer.global_position.y, "Display and interface precede advanced graphics")
	check(menu.graphics_toggles.film_effects.global_position.y < menu.performance.global_position.y and menu.performance.global_position.y < menu.net_simulator.global_position.y, "Diagnostics follow all visual effects")
	menu.net_simulator.grab_focus()
	await process_frame
	await process_frame
	check(menu.tabs.get_current_tab_control().get_global_rect().encloses(menu.net_simulator.get_global_rect()), "Keyboard focus scrolls to network diagnostics")
	menu.frame_rate_limit.grab_focus()
	await process_frame
	for code in [KEY_3, KEY_0]:
		var key := InputEventKey.new()
		key.keycode = code
		key.unicode = code
		key.pressed = true
		Input.parse_input_event(key)
		await process_frame
		key = key.duplicate()
		key.pressed = false
		Input.parse_input_event(key)
		await process_frame
	check(menu.frame_rate_limit.text == "30" and Engine.max_fps == 0, "FPS field accepts keyboard input without applying partial edits")
	await tap_key(KEY_ENTER)
	check(Engine.max_fps == 30 and sector.settings.frame_rate_limit == 30, "Enter applies the typed frame rate limit")
	menu.vsync.grab_focus()
	await process_frame
	if DisplayServer.get_name() != "headless":
		menu.vsync.button_pressed = false
		await create_timer(0.5).timeout
		var start := Time.get_ticks_usec()
		for frame in range(15):
			await process_frame
		var measured_fps := 15000000.0 / float(Time.get_ticks_usec() - start)
		check(measured_fps <= 35.0, "Rendered game respects the 30 FPS cap, measured %.1f FPS" % measured_fps)
		menu.vsync.button_pressed = true
	menu.frame_rate_limit.text = "0"
	menu.frame_rate_limit.text_submitted.emit("0")
	menu.tabs.current_tab = 0
	await tap_key(KEY_ESCAPE)
	check(not menu.panel.visible and sector.session.menu.visible, "Escape returns settings to the connection menu")
	sector.client_only = false
	sector.activate_map(0) # Restore the offline fixture's contacts after client-only startup.
	sector.session.menu.hide()
	sector.set_paused(false)
	await tap_key(KEY_ESCAPE)
	menu.open()
	await process_frame
	menu.sensitivity.value = 1.5
	menu.begin_binding("fire")
	await tap_key(KEY_H)
	menu.reset_button.pressed.emit()
	check(sector.settings.bindings == GameSettings.DEFAULT_BINDINGS and is_equal_approx(sector.player.mouse_sensitivity, GameSettings.DEFAULT_SENSITIVITY), "Restore default controls resets bindings and actual sensitivity")
	menu.sensitivity.value = 2.0
	var player := sector.player
	player.steering = true
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(100, -50)
	player.handle_mouse(motion)
	check(player.pending_look.is_equal_approx(Vector2(-0.6, 0.3)), "Slider changes actual screen-relative steering sensitivity")
	player.release_mouse()

	menu.binding_buttons.fire.pressed.emit()
	await tap_key(KEY_F10)
	check(menu.pending_action == "fire" and sector.settings.bindings.fire == KEY_SPACE, "Reserved shortcuts cannot be rebound or quit during capture")
	for shortcut in [KEY_B, KEY_I, KEY_C]:
		await tap_key(shortcut)
		check(menu.pending_action == "fire" and sector.settings.bindings.fire == KEY_SPACE and not sector.shop.visible and not sector.equipment_menu.visible and not sector.hud.quests.visible, "Station shortcut %s stays reserved during binding capture" % OS.get_keycode_string(shortcut))
	await tap_key(KEY_ESCAPE)
	check(menu.pending_action.is_empty() and menu.panel.visible, "Escape cancels capture without leaving settings")
	menu.begin_binding("fire")
	await tap_key(KEY_G)
	check(sector.settings.bindings.fire == KEY_G and not sector.auto_fire, "Key capture updates binding without firing")
	menu.begin_binding("forward")
	await tap_key(KEY_S)
	check(sector.settings.bindings.forward == KEY_S and sector.settings.bindings.backward == KEY_W, "Conflicting keys swap without leaving either action unbound")
	check(menu.binding_help.visible and menu.binding_help.text.contains("Move backward") and menu.binding_help.text.contains("Move forward"), "The swap confirmation names both actions")
	menu.begin_binding("steer")
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_MIDDLE
	mouse.pressed = true
	Input.parse_input_event(mouse)
	await process_frame
	mouse = mouse.duplicate()
	mouse.pressed = false
	Input.parse_input_event(mouse)
	await process_frame
	check(sector.settings.bindings.steer == -MOUSE_BUTTON_MIDDLE and not player.steering, "Mouse binding capture does not capture flight cursor")
	menu.master.value = 35
	check(menu.slider_values[menu.master].text == "35%", "Master volume has a live value cell")
	menu.effects.value = 45
	menu.music.value = 51
	menu.ambience.value = 29
	menu.engines.value = 14
	menu.night_mode.button_pressed = true
	menu.mute.button_pressed = true
	menu.quality.select(0)
	menu.quality.item_selected.emit(0)
	menu.performance.button_pressed = true
	check(root.msaa_3d == Viewport.MSAA_DISABLED and sector.show_performance, "Graphics controls update the viewport and overlay")
	await tap_key(KEY_ESCAPE)
	check(sector.paused and not menu.panel.visible, "Escape returns settings to the pause menu")
	await tap_key(KEY_ESCAPE)
	check(not sector.paused, "Second Escape resumes flight")
	await tap_key(KEY_TAB)
	await tap_key(KEY_SPACE)
	check(not sector.auto_fire, "Old fire key no longer fires")
	await tap_key(KEY_G, false)
	check(sector.auto_fire, "Rebound fire works with logical-only input")
	await tap_key(KEY_G)
	check(not sector.auto_fire and sector.hud.fire_feedback().contains("G"), "Physical key and HUD use the new binding")
	var forward := InputEventKey.new()
	forward.physical_keycode = KEY_S
	forward.pressed = true
	Input.parse_input_event(forward)
	await process_frame
	check(player.read_movement() == Vector3.FORWARD, "Rebound movement produces forward flight intent")
	forward = forward.duplicate()
	forward.pressed = false
	Input.parse_input_event(forward)
	mouse = mouse.duplicate()
	mouse.pressed = true
	Input.parse_input_event(mouse)
	await process_frame
	check(player.steering, "Rebound mouse button steers in flight")
	sector.auto_fire = true
	menu.open()
	check(not player.steering and not sector.auto_fire and player.pending_look.is_zero_approx(), "Opening settings clears steering and fire")
	check(menu.hud_scale.item_count == HudScale.STEPS.size() and menu.hud_scale.get_item_text(menu.hud_scale.selected) == "Auto", "HUD scale offers Auto and its steps, starting at Auto")
	menu.hud_scale.item_selected.emit(HudScale.STEPS.find(1.15))
	await process_frame
	check(sector.settings.hud_scale == 1.15 and sector.hud.ui_scale > 1.14 and is_equal_approx((sector.hud.get_parent() as CanvasLayer).scale.x, sector.hud.ui_scale), "Choosing a HUD scale step rescales the flight HUD layer")
	menu.hud_scale.item_selected.emit(HudScale.STEPS.find(HudScale.AUTO))
	await process_frame
	mouse = mouse.duplicate()
	mouse.pressed = false
	Input.parse_input_event(mouse)

	var invalid := ConfigFile.new()
	invalid.set_value("controls", "sensitivity", "bad")
	invalid.set_value("bindings", "fire", KEY_ESCAPE)
	invalid.set_value("graphics", "fullscreen", "yes")
	invalid.set_value("graphics", "vsync", "yes")
	invalid.set_value("graphics", "resolution", Vector2i(-1, -1))
	invalid.save("user://invalid-settings.cfg")
	var loaded := GameSettings.new()
	loaded.load_from("user://invalid-settings.cfg")
	check(loaded.sensitivity == GameSettings.DEFAULT_SENSITIVITY and loaded.bindings.fire == KEY_SPACE and not loaded.fullscreen and loaded.resolution == Vector2i(1440, 900), "Malformed preferences retain usable defaults")
	check(not loaded.vsync, "Malformed VSync preference retains the disabled default")
	invalid.erase_section_key("graphics", "vsync")
	invalid.save("user://invalid-settings.cfg")
	loaded.load_from("user://invalid-settings.cfg")
	check(not loaded.vsync, "Older profiles without VSync retain the disabled default")
	loaded.save("user://missing-directory/settings.cfg")
	check(loaded.save_failed, "Failed preference writes are reported")
	sector.settings.configure_input()

	if DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute("res://build/validation")
		for pixels in [Vector2i(960, 600), Vector2i(1440, 900), Vector2i(1920, 1080)]:
			DisplayServer.window_set_size(pixels)
			await create_timer(0.2).timeout
			menu.back_button.grab_focus()
			(menu.tabs.get_tab_control(0) as ScrollContainer).scroll_vertical = 0
			for tab in range(menu.tabs.get_tab_count()):
				if menu.tabs.is_tab_hidden(tab):
					continue
				menu.tabs.current_tab = tab
				await process_frame
				await RenderingServer.frame_post_draw
				check(root.get_visible_rect().encloses(menu.panel.get_global_rect()), "Settings panel fits at %d px, tab %d" % [pixels.x, tab])
				root.get_texture().get_image().save_png("res://build/validation/settings-%d-%d.png" % [pixels.x, tab])
			menu.tabs.current_tab = 0
			menu.reset_button.grab_focus()
			await process_frame
			await process_frame
			var controls_scroll := menu.tabs.get_tab_control(0) as ScrollContainer
			check(controls_scroll.get_global_rect().encloses(menu.reset_button.get_global_rect()), "Keyboard focus scrolls to the last controls at %d px" % pixels.x)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://build/validation/settings-bindings-%d.png" % pixels.x)
			menu.close()
			await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_visible_rect().encloses(menu.pause_panel.get_global_rect()), "Flight menu fits at %d px" % pixels.x)
			root.get_texture().get_image().save_png("res://build/validation/settings-pause-%d.png" % pixels.x)
			menu.open()
		menu.fullscreen.button_pressed = true
		await create_timer(0.2).timeout
		check(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN, "Fullscreen control enters fullscreen")
		menu.sync_controls()
		menu.resolution.item_selected.emit(0)
		await create_timer(0.2).timeout
		check(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_size() == menu.resolutions[0], "Resolution selection returns to a sized window")
		check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED, "VSync stays enabled through fullscreen and resolution changes")
	sector.settings.save()
	finish()


func finish() -> void:
	print("Settings checks: %d passed, %d failed" % [checks - failures, failures])
	if DisplayServer.get_name() != "headless":
		# Short restart runs must finish sky/reflection work before freeing the sector.
		await create_timer(1.0).timeout
	sector.queue_free()
	await process_frame
	await TestProfile.drain_audio(self)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await process_frame
	quit(0 if failures == 0 else 1)
