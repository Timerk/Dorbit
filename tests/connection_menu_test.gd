extends "res://tests/network_test.gd"
## Run with an isolated APPDATA directory. Run again with -- --restart to verify disk defaults.


func run() -> void:
	var client := make_sector("Client")
	client.client_only = true
	var session := client.session
	session.credential_id = "pilot0"
	session.credential_token = test_token(0)
	session.open_menu()
	await wait_until(func(): return session.join_button.has_focus())
	check(session.join_button.has_focus(), "Connection menu focuses Connect for keyboard access")
	check(session.connection_footer.is_visible_in_tree(), "Standalone Connection retains navigation")
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var font_color := session.join_button.get_theme_color("font_" + ("color" if state == "normal" else state + "_color")).srgb_to_linear()
		var background := session.join_button.get_theme_stylebox("normal" if state == "focus" else state) as StyleBoxFlat
		var background_luminance := background.bg_color.srgb_to_linear().get_luminance()
		var contrast := (maxf(font_color.get_luminance(), background_luminance) + 0.05) / (minf(font_color.get_luminance(), background_luminance) + 0.05)
		check(contrast >= 4.5, "Connect label remains readable in the %s state" % state)
	if "--restart" in OS.get_cmdline_user_args():
		check(session.address.text == "localhost" and int(session.port_field.value) == test_port(24731), "Successful endpoint survives a new client process and subsequent failed attempts")
		check(not session.active and not session.connecting and not session.join_button.disabled, "Restart opens a usable menu without auto-connecting")
		finish()
		return
	var defaults := ConnectionPreferences.new()
	defaults.load_from("user://missing.cfg")
	check(defaults.address == "127.0.0.1" and defaults.port == FlightSession.PORT, "Missing preferences retain defaults")
	var invalid := ConfigFile.new()
	invalid.set_value("connection", "address", 123)
	invalid.set_value("connection", "port", 99999)
	invalid.save("user://invalid.cfg")
	defaults.load_from("user://invalid.cfg")
	check(defaults.address == "127.0.0.1" and defaults.port == FlightSession.PORT, "Invalid preference types and ranges retain defaults")
	defaults.remember("localhost", test_port(24731), "user://missing-directory/connection.cfg")
	check(defaults.save_failed, "Unwritable preferences report failure without blocking play")
	check(session.join("   ") == ERR_INVALID_PARAMETER, "Blank address is rejected locally")
	# Nothing should change, so no state marks the end of this wait.
	await settle()
	check(session.menu.visible and not session.join_button.disabled and session.address.editable, "Blank address leaves editable menu")
	var server := make_sector("Server", true, 24731)
	check(server.session.active, "Test server opens its own UDP port")
	session.address.text = " localhost "
	session.port_field.get_line_edit().text = str(test_port(24731))
	session.join_button.pressed.emit()
	# Hosted runners can take longer than a fixed half-second to resolve localhost.
	await wait_until(func(): return session.active and not session.menu.visible)
	check(session.active and not session.menu.visible, "Menu submits edited port and connects to a real server")
	check(session.address.text == "localhost" and session.preferences.port == test_port(24731), "Successful endpoint is normalized and remembered")
	session.open_menu()
	await wait_until(func(): return session.menu.visible)
	check(session.leave_button.is_visible_in_tree() and not session.address.is_visible_in_tree() and session.status_label.text.contains("localhost"), "Connected view identifies the server and offers Disconnect")
	session.leave_button.pressed.emit()
	await wait_until(func(): return not session.active and session.join_button.has_focus())
	check(session.menu.visible and session.address.text == "localhost" and int(session.port_field.value) == test_port(24731), "Manual disconnect preserves both fields")
	check(session.join_button.has_focus() and not session.join_button.disabled, "Disconnect focuses manual reconnect")
	session.join_button.pressed.emit()
	await wait_until(func(): return session.active)
	check(session.active, "One button reconnects to the same server")
	client.settings_menu.open()
	await wait_until(func(): return client.settings_menu.panel.visible)
	check(client.paused and client.settings_menu.panel.visible, "Connected pilot can open settings")
	server.session.disconnect_session("Test shutdown")
	await wait_until(func(): return not session.active and session.menu.visible and session.address.editable and not client.settings_menu.panel.visible)
	check(session.menu.visible and not session.active and session.address.editable, "Server loss returns to editable menu")
	check(not client.settings_menu.panel.visible, "Server loss dismisses settings so reconnect remains accessible")
	session.join("127.0.0.1", test_port(24689))
	# The menu refreshes its labels in _process, after join returns.
	await wait_until(func(): return session.leave_button.text == "CANCEL CONNECTION" and session.status_label.text.contains("10 seconds"))
	check(session.leave_button.text == "CANCEL CONNECTION" and session.leave_button.has_focus(), "Connecting offers a focused cancel button")
	check(session.status_label.text.contains("UDP %d" % test_port(24689)) and session.status_label.text.contains("10 seconds"), "Connecting identifies endpoint and actual timeout")
	session.leave_button.pressed.emit()
	await wait_until(func(): return not session.connecting and session.address.editable)
	check(not session.connecting and session.address.editable, "Cancel immediately restores editable fields")
	session.join_button.pressed.emit()
	session.tick(FlightSession.CONNECT_TIMEOUT)
	await wait_until(func(): return not session.connecting and session.status_label.text.contains("No connection"))
	check(session.menu.visible and not session.connecting and not session.join_button.disabled, "Timeout leaves manual retry usable")
	check(session.status_label.text.contains("UDP %d" % test_port(24689)) and session.status_label.text.contains("No connection"), "Timeout reports attempted endpoint without guessing a network cause")
	var saved := ConnectionPreferences.new()
	saved.load_from()
	check(saved.address == "localhost" and saved.port == test_port(24731), "Failed and cancelled attempts do not replace successful preferences")
	await check_solo()
	finish()


func check_solo() -> void:
	var client := make_sector("Solo")
	client.get_viewport().size = Vector2i(960, 600)
	client.offline = true
	var session := client.session
	var menu := client.main_menu
	session.open_offline_main_menu()
	session.start_local()
	var docked := func(): return client.preflight and session.local and session.received_snapshot and not session.combat.inventory.is_empty()
	check(await wait_until(docked), "Offline pilot docks")
	menu.select_page("connection")
	await settle()
	check(menu.navigation["connection"].has_focus(), "Selecting Connection on the rail keeps focus there")
	check(session.session_heading.text.contains("OFFLINE") and session.status_label.text.contains("saved on this device"), "Solo identifies the local save")
	check(not session.status_label.text.contains("Players") and not session.status_label.text.contains("UDP"), "Solo omits network diagnostics")
	check(session.online_options.is_visible_in_tree() and not session.address.is_visible_in_tree() and not session.leave_button.is_visible_in_tree(), "Solo offers online options without network fields or Disconnect")
	for dimensions: Vector2i in [Vector2i(2560, 1440), Vector2i(960, 600)]:
		client.get_viewport().size = dimensions
		await settle()
		var bounds := menu.page_area().grow(1)
		var graphic := session.signal_panel.get_global_rect()
		var action := session.online_options.get_global_rect()
		check(session.signal_panel.is_visible_in_tree() and bounds.encloses(graphic) and bounds.encloses(action), "Station graphic and primary action fit at %s" % dimensions)
		check(graphic.end.x < action.position.x and action.position.y >= session.status_label.get_global_rect().end.y, "Session details stay clear of the graphic and action at %s" % dimensions)
	session.online_options.pressed.emit()
	await settle()
	check(session.address.has_focus() and session.port_field.is_visible_in_tree() and session.join_button.is_visible_in_tree() and session.advanced_button.is_visible_in_tree() and not session.host_button.is_visible_in_tree(), "Online options focus the address and keep hosting collapsed")
	session.advanced_button.pressed.emit()
	await settle()
	check(session.host_button.is_visible_in_tree() and session.host_button.text == "HOST ON THIS COMPUTER", "Advanced reveals local hosting")
	check(menu.content_rect().grow(1).encloses(session.menu.get_global_rect()), "Online options fit the small console")
	check(session.address.get_global_rect().end.x < session.port_field.get_global_rect().position.x, "Address and UDP port have separate editing space")
	check(session.join_button.get_global_rect().end.y < session.host_button.get_global_rect().position.y, "Connect precedes the development host action")
	session.address.text = " "
	session.join_button.pressed.emit()
	await settle()
	check(docked.call() and session.status_label.text.contains("Enter a server address"), "Blank address keeps the offline pilot docked with a correction")
	session.launch()
	check(await wait_until(func(): return not client.preflight), "Solo pilot launches before switching sessions")
	press_key(client, KEY_F7)
	check(session.online_options.has_focus(), "F7 focuses Online options in flight")
	press_key(client, KEY_ENTER)
	check(session.address.has_focus() and session.status_label.text.contains("ends this solo flight"), "Enter opens the server fields with a warning before leaving flight")
	check(session.status_label.text.contains("Enter a server address"), "Opening Online options keeps the last error")
	await check_failed_switch(client)
	session.address.text = "127.0.0.1"
	session.port_field.get_line_edit().text = str(test_port(24689))
	session.use_net_simulator = true
	session.join_button.pressed.emit()
	check(session.connecting and not session.local and session.leave_button.has_focus(), "An online attempt from solo focuses Cancel")
	check(session.credential_id.is_empty() and session.credential_token.is_empty() and session.multiplayer.auth_timeout == FlightSession.AUTH_TIMEOUT, "Online login never uses guest credentials or the offline timeout")
	check(session.net_simulator.is_running(), "Leaving loopback preserves the new connection's debug relay")
	menu.show_home()
	press_key(client, KEY_F7)
	check(session.leave_button.has_focus(), "Reopening with F7 during a connection focuses Cancel")
	session.leave_button.pressed.emit()
	check(await wait_until(docked), "Cancellation restores the offline pilot")
	check(not session.net_simulator.is_running(), "Cancel closes the online relay")
	menu.select_page("connection")
	await settle()
	check(session.status_label.text.contains("cancelled") and not session.status_label.text.contains("UDP") and not session.address.is_visible_in_tree(), "Solo keeps the attempt result without a stale endpoint")
	session.online_options.pressed.emit()
	check(session.status_label.text.contains("cancelled"), "The last attempt result remains visible in Online options")
	var port := reserve_port(24743)
	session.port_field.get_line_edit().text = str(port)
	session.advanced_button.pressed.emit()
	session.host_button.pressed.emit()
	session.open_menu()
	check(session.active and not session.local and session.host_port == port and session.status_label.text.contains("UDP %d" % port), "Hosting uses the edited port and shows its listener")


func press_key(client: Sector, key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		client.get_viewport().push_input(event)


func check_failed_switch(client: Sector) -> void:
	var session := client.session
	var peer := session.multiplayer.multiplayer_peer
	var busy := PacketPeerUDP.new()
	check(busy.bind(0) == OK, "Reserve a busy UDP port")
	session.port_field.get_line_edit().text = str(busy.get_local_port())
	# ENet also logs expected setup failures as engine errors.
	var print_errors := Engine.print_error_messages
	Engine.print_error_messages = false
	session.advanced_button.pressed.emit()
	session.host_button.pressed.emit()
	Engine.print_error_messages = print_errors
	busy.close()
	await wait_until(func(): return session.status_label.text.contains("Cannot host"))
	check(session.local and session.active and not client.preflight and session.multiplayer.multiplayer_peer == peer, "A busy host port keeps the same solo flight")
	check(session.address.is_visible_in_tree() and session.status_label.text.contains("Cannot host") and not session.status_label.text.contains("Enter a server address"), "A failed bind replaces the last error and leaves the fields open")
	session.address.text = "invalid host/"
	Engine.print_error_messages = false
	session.join_button.pressed.emit()
	Engine.print_error_messages = print_errors
	await wait_until(func(): return session.status_label.text.contains("Could not start the connection"))
	check(session.local and session.active and not client.preflight and session.multiplayer.multiplayer_peer == peer, "A synchronous client error keeps the same solo flight")
	check(session.status_label.text.contains("Could not start the connection") and session.address.has_focus(), "An immediate connection error allows correction")
	check(session.ownership.saving() and session.credential_id == OfflineAuthority.PILOT and session.multiplayer.auth_timeout == 0.0, "Failed transitions preserve save ownership and local authentication")
