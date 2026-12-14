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
	await wait_until(func(): return session.leave_button.text == "Cancel connection" and session.status_label.text.contains("10 seconds"))
	check(session.leave_button.text == "Cancel connection" and session.leave_button.has_focus(), "Connecting offers a focused cancel button")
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
	var docked := func(): return session.local and session.received_snapshot and not session.combat.inventory.is_empty()
	check(await wait_until(docked), "Offline pilot docks")
	menu.select_page("connection")
	await settle()
	check(session.session_heading.text.contains("OFFLINE") and session.status_label.text.contains("saved on this device"), "Solo identifies the local save")
	check(not session.status_label.text.contains("Players") and not session.status_label.text.contains("UDP"), "Solo omits network diagnostics")
	check(session.online_options.is_visible_in_tree() and not session.address.is_visible_in_tree() and not session.leave_button.is_visible_in_tree(), "Solo offers online options without network fields or Disconnect")
	session.online_options.pressed.emit()
	await settle()
	check(session.address.has_focus() and session.port_field.is_visible_in_tree() and session.join_button.is_visible_in_tree() and session.host_button.is_visible_in_tree(), "Online options focus the address and expose server actions")
	check(menu.content_rect().grow(1).encloses(session.menu.get_global_rect()), "Online options fit the small console")
	session.address.text = " "
	session.join_button.pressed.emit()
	await settle()
	check(docked.call() and session.status_label.text.contains("Enter a server address"), "Blank address keeps the offline pilot docked with a correction")
	session.address.text = "127.0.0.1"
	session.port_field.value = test_port(24689)
	session.join_button.pressed.emit()
	check(session.connecting and not session.local and session.leave_button.has_focus(), "An online attempt from solo focuses Cancel")
	session.leave_button.pressed.emit()
	check(await wait_until(docked), "Cancellation restores the offline pilot")
	menu.select_page("connection")
	await settle()
	check(session.status_label.text.contains("cancelled") and not session.status_label.text.contains("UDP") and not session.address.is_visible_in_tree(), "Solo keeps the attempt result without a stale endpoint")
	session.online_options.pressed.emit()
	var port := reserve_port(24743)
	session.port_field.get_line_edit().text = str(port)
	session.host_button.pressed.emit()
	session.open_menu()
	check(session.active and not session.local and session.host_port == port and session.status_label.text.contains("UDP %d" % port), "Hosting uses the edited port and shows its listener")
