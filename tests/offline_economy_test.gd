extends "res://tests/network_test.gd"
## Offline mode runs the dedicated server's rules in-process: buy, fit, take a
## contract and earn credits through the real handlers, keep progress across a
## reload, recover from a corrupted save and reset. Online hosting is unchanged.

var laser_price: int = Equipment.MODELS["laser"]["price"]


## An offline client, as `--offline` or the browser starts it.
func make_offline(label: String) -> Sector:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	root.add_child(viewport)
	worlds.append(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var sector := instantiate_sector()
	sector.offline = true
	viewport.add_child(sector)
	return sector


func close_offline(sector: Sector) -> void:
	var viewport := sector.get_parent()
	worlds.erase(viewport)
	viewport.queue_free()
	await settle(0.1)


func wait_until(condition: Callable, seconds: float = 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await physics_frame
	return condition.call()


func docked(sector: Sector) -> bool:
	var session := sector.session
	return session.active and session.local and session.received_snapshot and not session.combat.inventory.is_empty() and not session.combat.station_pending


func station(sector: Sector, action: String, subject: String, ship: String = "", slot: String = "") -> void:
	sector.session.combat.request_station(action, subject, ship, slot)
	await wait_until(func(): return not sector.session.combat.station_pending)


func ledger(sector: Sector) -> Dictionary:
	return sector.session.local_authority.server.session.store.pilots[OfflineAuthority.PILOT]


func run() -> void:
	OfflineAuthority.erase_save()
	OS.set_environment("DORBIT_PREVIEW_TOOLS", "1")
	OS.set_environment("DORBIT_PREVIEW_PILOTS", OfflineAuthority.PILOT)
	var client := make_offline("OfflinePilot")
	# The client installed its bindings; its server starts on the next frame.
	var bindings := InputMap.action_get_events("forward")
	check(await wait_until(docked.bind(client)), "Offline mode connects to its own server and docks the guest pilot")
	if failures:
		finish()
		return
	var session := client.session
	var server := session.local_authority.server
	var menu := client.main_menu
	await settle()
	check(server.dedicated_server and server.session.store != null and session.local_authority.notice.is_empty(), "The offline server is a dedicated Sector with a new ledger")
	check(not server.session.preview_tools_enabled, "Server preview tools stay off offline, whatever the environment says")
	check(InputMap.action_get_events("forward") == bindings, "The offline server leaves the player's key bindings alone")
	check(client.preflight and menu.home.visible and not StationUi.offline_preview(client), "The offline pilot opens docked, with real station pages instead of the preview")
	check(menu.start_caption.text == "LAUNCH FROM OUTPOST 01" and menu.ship_status.text == "ACTIVE SHIP" and not menu.start_button.disabled, "Overview launches the saved ship")
	check(not menu.exit_buttons[0].visible and session.leave_button.disabled, "The offline session cannot be disconnected by hand")
	check(client.credits == 0 and session.combat.inventory["items"].has("starter-laser"), "A new offline pilot starts with the starter fitting and no credits")

	# Earn credits as a pilot would: launch, take a hunt and destroy aliens.
	session.combat.request_contract("accept", "heavy")
	check(await wait_until(func(): return client.active_contracts.has("heavy")), "Offline contracts are accepted by the server")
	check(ledger(client)["contracts"].has("heavy"), "The accepted contract is saved in the offline ledger")
	session.launch()
	check(await wait_until(func(): return not client.preflight), "START launches through the server")
	var ship: Pilot = server.session.ships[server.session.ships.keys()[0]]
	var heavy: Alien = null
	for alien: Alien in server.aliens.values():
		if alien.kind == "Heavy" and alien.alive:
			heavy = alien
	# Contributions need a ship in range, as in the hunting-contract tests.
	heavy.reset_encounter()
	ship.position = heavy.home_position + Vector3(0, 0, 80)
	heavy.take_damage(1, ship)
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, ship)
	check(await wait_until(func(): return client.credits > HuntingContracts.OFFERS["heavy"]["reward"] and client.active_contracts.is_empty()), "Destroying the Heavy pays its kill reward and completes the hunt")
	var earned := client.credits
	check(earned == int(ledger(client)["credits"]) and earned > laser_price, "Kill and contract rewards are saved: %d CR" % earned)
	session.quit_to_menu()
	check(await wait_until(func(): return client.preflight and docked(client)), "Quit to main menu docks the ship at the station")

	# Buy and fit through the shop and hangar handlers.
	client.shop.purchase("laser")
	check(await wait_until(func(): return session.combat.inventory["items"].has("purchase-1")), "Offline shop purchases reach storage")
	check(client.credits == earned - laser_price, "The purchase charges its price")
	await wait_until(func(): return not session.combat.station_pending)
	client.equipment_menu.move_item("purchase-1", "laser2")
	check(await wait_until(func(): return session.combat.inventory["items"]["purchase-1"]["slot"] == "laser2"), "Offline hangar fitting installs the laser")
	check(ledger(client)["equipment"]["items"]["purchase-1"]["slot"] == "laser2", "The fitting is saved in the offline ledger")
	var credits := client.credits

	# Reload: a new game process finds the same pilot.
	await close_offline(client)
	check(not DirAccess.dir_exists_absolute(OfflineAuthority.directory().path_join("pilots.json.lock")), "Closing the game releases the offline ledger")
	client = make_offline("ReloadedPilot")
	check(await wait_until(docked.bind(client)), "The reloaded game reconnects to the offline pilot")
	check(client.credits == credits and client.session.combat.inventory["items"]["purchase-1"]["slot"] == "laser2", "Credits and fitting persist across a reload")

	# A stale lock and an interrupted temporary file from a closed tab do not block loading.
	await close_offline(client)
	DirAccess.make_dir_absolute(OfflineAuthority.directory().path_join("pilots.json.lock"))
	var leftover := FileAccess.open(OfflineAuthority.directory().path_join("pilots.json.tmp"), FileAccess.WRITE)
	leftover.store_string("{")
	leftover.close()
	client = make_offline("StalePilot")
	check(await wait_until(docked.bind(client)) and client.credits == credits and client.session.local_authority.notice.is_empty(), "A stale lock and unfinished save keep the saved pilot")

	# A corrupted save starts a new pilot with a notice and keeps a copy.
	await close_offline(client)
	var broken := FileAccess.open(OfflineAuthority.directory().path_join("pilots.json"), FileAccess.WRITE)
	broken.store_string("{\"version\": 8, \"pilots\": ")
	broken.close()
	client = make_offline("RecoveredPilot")
	check(await wait_until(docked.bind(client)), "A corrupted save still starts offline play")
	check(client.credits == 0 and not client.session.combat.inventory["items"].has("purchase-1"), "The corrupted save is replaced by a new pilot")
	check(client.session.local_authority.notice.contains("could not be read") and client.toast.contains("could not be read"), "The player is told the save was replaced")
	check(FileAccess.file_exists(OfflineAuthority.directory().path_join("pilots.json.corrupt")), "The unreadable save is kept beside the new one")

	# Reset from Settings: confirm, then a new pilot docks.
	check(client.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 5000}), "Fund the pilot before resetting")
	client.session.local_authority.server.session.combat.records.values()[0]["credits"] = 5000
	check(await wait_until(func(): return client.credits == 5000), "Funding reaches the client")
	var reset := client.settings_menu.reset_progress_button
	check(reset.visible, "Settings offers Reset progress offline")
	reset.pressed.emit()
	check(client.credits == 5000 and reset.text.contains("Confirm"), "The first press only asks for confirmation")
	reset.pressed.emit()
	check(await wait_until(func(): return docked(client) and client.credits == 0), "Confirming resets to a new docked pilot")
	check(not FileAccess.file_exists(OfflineAuthority.directory().path_join("pilots.json.corrupt")), "Reset also clears the kept copy")
	check(client.main_menu.home.visible and client.toast.contains("progress reset"), "Reset returns to the Overview and says so")

	# A failed save ends the offline session, not the game; a reset recovers.
	var store: PilotStore = client.session.local_authority.server.session.store
	store.fail("Simulated storage failure.")
	client.session.local_authority.server.session.stop_for_save_failure()
	check(await wait_until(func(): return not client.session.local and not client.session.connecting), "A failed offline save ends the offline session")
	check(StationUi.offline_preview(client) and client.toast.contains("could not be saved") and client.toast.contains("Simulated storage failure"), "The player is told progress could not be saved")
	await settle(0.3)
	check(not client.session.local and not client.session.connecting, "A failed offline server is not reconnected in a loop")
	client.session.reset_local_progress()
	check(await wait_until(docked.bind(client)), "Reset progress recovers from a failed offline save")
	await close_offline(client)

	# Online play keeps its dedicated server and ENet transport.
	var online := Sector.new()
	online.dedicated_server = true
	online.client_only = false
	var data := ProjectSettings.globalize_path("user://offline-economy-dedicated-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(data)
	var file := FileAccess.open(data.path_join("pilots.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "pilots": {"pilot0": {"verifier": test_token(0).sha256_text(), "credits": 0}}}))
	file.close()
	OS.set_environment("DORBIT_DATA_DIR", data)
	online.server_port = reserve_port(24697)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	viewport.add_child(online)
	await settle()
	check(online.session.active and online.multiplayer.multiplayer_peer is ENetMultiplayerPeer, "The dedicated server still listens on ENet")
	check(online.session.preview_tools_enabled and online.session.store.path.begins_with(data), "The dedicated server still reads its data directory and preview settings")
	check(not online.session.local and online.session.local_authority == null, "A dedicated server never starts an offline authority")
	online.session.disconnect_session("Test finished")
	OS.unset_environment("DORBIT_PREVIEW_TOOLS")
	OS.unset_environment("DORBIT_PREVIEW_PILOTS")
	viewport.queue_free()
	await settle()
	finish()

