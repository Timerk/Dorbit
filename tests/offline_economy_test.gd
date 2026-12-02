extends "res://tests/network_test.gd"
## Offline mode runs the dedicated server's rules in-process: buy, fit, take a
## contract and earn credits through the real handlers, keep progress across a
## reload, recover damaged saves and reset. One copy at a time owns the save.
## Online hosting is unchanged.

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


func save_path(file: String = "pilots.json") -> String:
	return OfflineAuthority.directory().path_join(file)


func write_file(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func ledger(sector: Sector) -> Dictionary:
	return sector.session.local_authority.server.session.store.pilots[OfflineAuthority.PILOT]


## Another copy's owner record: fresh unless `age` seconds old.
func write_owner(token: String, age: float = 0.0) -> void:
	DirAccess.make_dir_recursive_absolute(OfflineOwnership.lock_path())
	write_file(OfflineOwnership.lock_path().path_join(OfflineOwnership.RECORD), JSON.stringify({"token": token, "time": Time.get_unix_time_from_system() - age}))


func run() -> void:
	OfflineAuthority.discard_save()
	OfflineOwnership.remove_lock()
	await check_loopback()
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
	check(session.ownership.state == OfflineOwnership.State.HELD and DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "The game owns the offline save while it runs")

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
	await check_gate_switch(client)

	# Reload: a new game process finds the same pilot.
	await close_offline(client)
	check(not DirAccess.dir_exists_absolute(save_path("pilots.json.lock")) and not DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "Closing the game releases the offline ledger and its ownership")
	client = make_offline("ReloadedPilot")
	check(await wait_until(docked.bind(client)), "The reloaded game reconnects to the offline pilot")
	check(client.credits == credits and client.session.combat.inventory["items"]["purchase-1"]["slot"] == "laser2", "Credits and fitting persist across a reload")

	# A stale lock and an interrupted temporary file from a closed tab do not block loading.
	await close_offline(client)
	DirAccess.make_dir_absolute(save_path("pilots.json.lock"))
	write_file(save_path("pilots.json.tmp"), "{")
	client = make_offline("StalePilot")
	check(await wait_until(docked.bind(client)) and client.credits == credits and client.session.local_authority.notice.is_empty(), "A stale lock and unfinished save keep the saved pilot")

	# A damaged save restores its backup, which holds the state before the last change.
	client.equipment_menu.move_item("purchase-1", "")
	check(await wait_until(func(): return ledger(client)["equipment"]["items"]["purchase-1"]["slot"] == ""), "Unfitting the laser is saved")
	await close_offline(client)
	write_file(save_path(), "{\"version\": 8, \"pilots\": ")
	client = make_offline("RestoredPilot")
	check(await wait_until(docked.bind(client)), "A damaged save with a good backup still starts offline play")
	check(client.credits == credits and client.session.combat.inventory["items"]["purchase-1"]["slot"] == "laser2", "The backup restores the pilot from before the last change")
	check(client.session.local_authority.notice.contains("backup was restored") and client.toast.contains("backup was restored"), "The player is told the backup was restored")
	check(FileAccess.file_exists(save_path("pilots.json.corrupt")) and FileAccess.get_file_as_string(save_path("pilots.json.corrupt")).begins_with("{\"version\": 8, \"pilots\": "), "The damaged save is kept beside the restored one")

	# A damaged save and backup start a new pilot with a notice and keep copies.
	await close_offline(client)
	write_file(save_path(), "{\"version\": 8, \"pilots\": ")
	write_file(save_path("pilots.json.bak"), "not json")
	client = make_offline("RecoveredPilot")
	check(await wait_until(docked.bind(client)), "A damaged save and backup still start offline play")
	check(client.credits == 0 and not client.session.combat.inventory["items"].has("purchase-1"), "The damaged save is replaced by a new pilot")
	check(client.session.local_authority.notice.contains("could not be read") and client.toast.contains("could not be read"), "The player is told the save was replaced")
	check(FileAccess.get_file_as_string(save_path("pilots.json.corrupt")).begins_with("{\"version\": 8") and FileAccess.get_file_as_string(save_path("pilots.json.bak.corrupt")) == "not json", "The unreadable save and backup are kept beside the new one")

	# A save that cannot be read at all is an I/O error, not damage: nothing is replaced.
	await close_offline(client)
	var primary := FileAccess.get_file_as_string(save_path())
	DirAccess.rename_absolute(save_path(), save_path("pilots.json.moved"))
	DirAccess.make_dir_absolute(save_path())
	client = make_offline("UnreadablePilot")
	await settle(0.4)
	check(not client.session.local and client.session.local_authority.failure().contains("cannot be read or saved"), "An unreadable save is reported as a storage error")
	check(FileAccess.file_exists(save_path("pilots.json.bak")) and FileAccess.file_exists(save_path("pilots.json.combat")), "A storage error replaces none of the save")
	await close_offline(client)
	DirAccess.remove_absolute(save_path())
	DirAccess.rename_absolute(save_path("pilots.json.moved"), save_path())
	check(FileAccess.get_file_as_string(save_path()) == primary, "The test puts the readable save back")

	# Reset from Settings: confirm, then a new pilot docks.
	client = make_offline("FundedPilot")
	check(await wait_until(docked.bind(client)), "The pilot loads again once the save is readable")
	check(client.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 5000}), "Fund the pilot before resetting")
	client.session.local_authority.server.session.combat.records.values()[0]["credits"] = 5000
	check(await wait_until(func(): return client.credits == 5000), "Funding reaches the client")
	var reset := client.settings_menu.reset_progress_button
	check(reset.visible, "Settings offers Reset progress offline")

	# A reset that cannot move the save aside keeps the old pilot.
	DirAccess.make_dir_recursive_absolute(save_path("pilots.json.discarded"))
	write_file(save_path("pilots.json.discarded").path_join("keep"), "x")
	client.session.reset_local_progress()
	check(await wait_until(func(): return docked(client) and client.credits == 5000), "A failed reset reconnects the kept pilot")
	check(client.toast.contains("Reset failed") and FileAccess.file_exists(save_path("pilots.json.combat")) and FileAccess.file_exists(save_path("pilots.json.bak")), "A failed reset says so and puts the moved files back")
	DirAccess.remove_absolute(save_path("pilots.json.discarded").path_join("keep"))
	DirAccess.remove_absolute(save_path("pilots.json.discarded"))

	reset.pressed.emit()
	check(client.credits == 5000 and reset.text.contains("Confirm"), "The first press only asks for confirmation")
	reset.pressed.emit()
	check(await wait_until(func(): return docked(client) and client.credits == 0), "Confirming resets to a new docked pilot")
	check(not FileAccess.file_exists(save_path("pilots.json.corrupt")) and not FileAccess.file_exists(save_path("pilots.json.discarded")), "Reset also clears the kept copies")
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

	# A long loading frame cannot time the in-process login out, and a login that
	# ends before the server answers, without a refusal, is retried.
	var authority := client.session.local_authority
	check(client.session.multiplayer.auth_timeout == 0.0 and authority.server.multiplayer.auth_timeout == 0.0, "The in-process login has no wall-clock timeout")
	client.session.disconnect_session("Switching sessions.")
	check(await wait_until(func(): return client.session.connecting), "Offline mode reconnects after switching sessions")
	client.session.multiplayer.multiplayer_peer.close()
	check(await wait_until(docked.bind(client)), "An interrupted offline login is retried rather than treated as refused")
	check(not client.session.local_refused, "Only a refusal by the offline server stops the retries")

	# A login the offline server refuses is not retried with ever newer peers.
	authority.server.session.store.pilots[OfflineAuthority.PILOT]["verifier"] = "0".repeat(64)
	client.session.disconnect_session("Switching sessions.")
	await settle(0.6)
	var next_peer := authority.peer.next_client_id
	await settle(0.4)
	check(not client.session.local and not client.session.connecting and authority.peer.next_client_id == next_peer, "A refused offline login is not retried")
	check(client.toast.contains("did not accept the saved pilot"), "The player is told how to recover from a refused login")
	await close_offline(client)

	# A valid ledger without this game's guest is kept and reported, not replaced.
	var foreign := JSON.stringify({"version": 1, "pilots": {OfflineAuthority.PILOT: {"verifier": "1".repeat(64), "credits": 7}}})
	OfflineAuthority.discard_save()
	write_file(save_path(), foreign)
	client = make_offline("ForeignPilot")
	await settle(0.4)
	check(not client.session.local and client.session.local_authority.failure().contains("no guest pilot made by this game"), "A save from elsewhere is reported")
	check(FileAccess.get_file_as_string(save_path()) == foreign and not FileAccess.file_exists(save_path("pilots.json.corrupt")), "A save from elsewhere is kept unchanged")
	client.session.reset_local_progress()
	check(await wait_until(func(): return docked(client) and client.credits == 0), "Reset replaces a save from elsewhere")
	await close_offline(client)
	await check_ownership()

	# Online play keeps its dedicated server and ENet transport.
	var online := Sector.new()
	online.dedicated_server = true
	online.client_only = false
	var data := ProjectSettings.globalize_path("user://offline-economy-dedicated-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(data)
	write_file(data.path_join("pilots.json"), JSON.stringify({"version": 1, "pilots": {"pilot0": {"verifier": test_token(0).sha256_text(), "credits": 0}}}))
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
	check(not online.session.local and online.session.local_authority == null and online.session.ownership == null, "A dedicated server never starts an offline authority")
	online.session.disconnect_session("Test finished")
	OS.unset_environment("DORBIT_PREVIEW_TOOLS")
	OS.unset_environment("DORBIT_PREVIEW_PILOTS")
	viewport.queue_free()
	await settle()
	finish()


## The client's gate state is its own: leaving a session does not close the
## server's open run, whose portal the server's links keep.
func check_gate_switch(client: Sector) -> void:
	var server := client.session.local_authority.server
	var gate := server.session.combat.gate
	var gate_id: String = GalaxyGates.ORDER[0]
	var arena := int(GalaxyGates.info(gate_id)["map"])
	gate.start(gate_id, OfflineAuthority.PILOT)
	check(await wait_until(func(): return client.open_rift == arena), "The open galaxy gate reaches the offline client")
	client.session.disconnect_session("Switching sessions.")
	check(client.open_rift == -1 and server.open_rift == arena and gate.active, "Leaving the session closes the client's portal, not the server's run")
	check(SectorMaps.links(0, server.open_rift).has(arena) and not SectorMaps.links(0, client.open_rift).has(arena), "Each sector's gate links follow its own portal")
	check(await wait_until(docked.bind(client)), "The offline pilot reconnects after the switch")
	gate.reset()
	check(await wait_until(func(): return not gate.active and server.open_rift == -1), "The test closes the gate run")


## A second copy waits for the first and takes over only a stale lock; a copy
## whose lock was taken stops saving.
func check_ownership() -> void:
	write_owner("another-copy")
	var client := make_offline("SecondCopy")
	await settle(0.6)
	check(not client.session.local and client.session.waiting_for_ownership, "A second copy does not open a save another copy owns")
	check(StationUi.blocker(client) == OfflineOwnership.DESKTOP_BUSY and client.toast == OfflineOwnership.DESKTOP_BUSY, "The second copy says another copy has the save")
	client.session.reset_local_progress()
	check(FileAccess.file_exists(save_path()) and not client.session.local, "The second copy cannot reset the other copy's save")
	write_owner("another-copy", OfflineOwnership.STALE_SECONDS + 5.0)
	check(await wait_until(docked.bind(client), 8.0) and StationUi.offline_reason.is_empty(), "A copy that stopped refreshing its lock is taken over")
	write_owner("another-copy")
	check(await wait_until(func(): return not client.session.local, 8.0), "A copy whose lock was taken over stops its offline session")
	check(client.toast.contains(OfflineOwnership.LOST), "The player is told another copy took over")
	await close_offline(client)
	check(DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "A copy that lost its lock leaves the new owner's lock alone")
	OfflineOwnership.remove_lock()


## LoopbackPeer drops traffic from a peer that has left before SceneMultiplayer
## sees it, and never announces a peer that left before it was seen.
func check_loopback() -> void:
	var server_root := Node.new()
	server_root.name = "LoopbackServer"
	var client_root := Node.new()
	client_root.name = "LoopbackClient"
	root.add_child(server_root)
	root.add_child(client_root)
	var server_api := SceneMultiplayer.new()
	var client_api := SceneMultiplayer.new()
	set_multiplayer(server_api, server_root.get_path())
	set_multiplayer(client_api, client_root.get_path())
	# The offline session serves without relay, as FlightSession.host() does.
	server_api.server_relay = false
	client_api.server_relay = false
	var server := LoopbackPeer.create_server()
	server_api.multiplayer_peer = server
	var events: Array[String] = []
	server_api.peer_connected.connect(func(id: int): events.append("connected %d" % id))
	server_api.peer_disconnected.connect(func(id: int): events.append("disconnected %d" % id))
	server_api.peer_packet.connect(func(id: int, _packet: PackedByteArray): events.append("packet %d" % id))

	var client := server.connect_client()
	client_api.multiplayer_peer = client
	check(await wait_until(func(): return events.has("connected %d" % client.unique_id), 2.0), "A loopback client connects")
	client_api.send_bytes(PackedByteArray([1, 2, 3]))
	client.close()
	check(server.incoming.is_empty(), "Closing a client drops its queued packets before the server polls")
	await settle(0.1)
	check(events.has("disconnected %d" % client.unique_id) and not events.has("packet %d" % client.unique_id), "The server sees the disconnection and none of the dropped traffic")

	# Leaving before the server polled the connection: never announced either way.
	events.clear()
	var brief := server.connect_client()
	brief.poll()
	brief.close()
	await settle(0.1)
	check(events.is_empty() and not server.links.has(brief.unique_id), "A client that leaves before the server saw it is never announced")

	# Server-side disconnects: packets already sent arrive unless forced.
	for force: bool in [false, true]:
		var peer := server.connect_client()
		peer.poll()
		await settle(0.1)
		server.set_target_peer(peer.unique_id)
		server.put_packet(PackedByteArray([7]))
		server.disconnect_peer(peer.unique_id, force)
		check(peer.get_available_packet_count() == (0 if force else 1), "A %s disconnect %s packets already sent" % ["forced" if force else "normal", "discards" if force else "keeps"])
		peer.poll()
		check(peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, "The disconnected client closes on its next poll")
	server_api.multiplayer_peer = null
	client_api.multiplayer_peer = null
	set_multiplayer(null, server_root.get_path())
	set_multiplayer(null, client_root.get_path())
	server_root.queue_free()
	client_root.queue_free()
	await settle(0.1)
