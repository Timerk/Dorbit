extends "res://tests/network_test.gd"
## Offline mode runs the dedicated server's rules in-process: buy, fit, take a
## contract and earn credits through the real handlers, keep progress in one
## save file across a reload, set damaged saves aside and reset. Only one copy
## writes the save; others play in memory. Online hosting is unchanged.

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


## Another copy's owner record, for process `pid`.
func write_owner(token: String, pid: int) -> void:
	DirAccess.make_dir_recursive_absolute(OfflineOwnership.lock_path())
	write_file(OfflineOwnership.lock_path().path_join(OfflineOwnership.RECORD), JSON.stringify({"token": token, "pid": pid, "exe": OS.get_executable_path().get_file()}))


func lock_token() -> String:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(OfflineOwnership.lock_path().path_join(OfflineOwnership.RECORD))) != OK or not json.data is Dictionary:
		return ""
	return str(json.data.get("token", ""))


## A read that stops halfway, as a failing disk or browser storage might.
class ShortRead extends OfflineStore:
	func read_bytes(file: FileAccess, length: int) -> PackedByteArray:
		return file.get_buffer(length / 2)


func saved_pilot() -> Dictionary:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(save_path())) != OK or not json.data is Dictionary:
		return {}
	return json.data["pilots"][OfflineAuthority.PILOT]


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
	check(server.dedicated_server and server.session.store is OfflineStore and session.local_authority.notice.is_empty(), "The offline server is a dedicated Sector with a new offline save")
	check(not server.session.preview_tools_enabled, "Server preview tools stay off offline, whatever the environment says")
	check(InputMap.action_get_events("forward") == bindings, "The offline server leaves the player's key bindings alone")
	check(client.preflight and menu.home.visible and not StationUi.offline_preview(client), "The offline pilot opens docked, with real station pages instead of the preview")
	check(menu.start_caption.text == "LAUNCH FROM OUTPOST 01" and menu.ship_status.text == "ACTIVE SHIP" and not menu.start_button.disabled, "Overview launches the saved ship")
	check(not menu.exit_buttons[0].visible and session.leave_button.disabled, "The offline session cannot be disconnected by hand")
	check(client.credits == 0 and session.combat.inventory["items"].has("starter-laser"), "A new offline pilot starts with the starter fitting and no credits")
	check(session.ownership.saving() and session.local_authority.saving() and DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "The game owns and writes the offline save while it runs")
	check(saved_pilot().get("credits") == 0, "A new pilot is written at once")

	# Earn credits as a pilot would: launch, take a hunt and destroy aliens.
	session.combat.request_contract("accept", "heavy")
	check(await wait_until(func(): return client.active_contracts.has("heavy")), "Offline contracts are accepted by the server")
	check(saved_pilot()["contracts"].has("heavy"), "The accepted contract is written to the offline save")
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
	check(earned == int(saved_pilot()["credits"]) and earned > laser_price, "Kill and contract rewards are written: %d CR" % earned)
	session.quit_to_menu()
	var returned := await wait_until(func(): return client.preflight and docked(client))
	check(returned, "Quit to main menu docks the ship at the station")
	if not returned:
		finish()
		return

	# Alien damage during the hunt can keep station services on cooldown after docking.
	var shop_ready := await wait_until(func(): return client.shop.purchase_blocker("laser").is_empty(), 15.0)
	check(shop_ready, "Docked offline shop becomes available after combat (last blocker was '%s')" % client.shop.purchase_blocker("laser"))
	if not shop_ready:
		finish()
		return

	var combat := session.combat
	client.shop.purchase("laser")
	var replied := await wait_until(func(): return not combat.station_pending)
	var purchased: bool = (replied and combat.station_message == "Purchased. Item is in storage."
		and combat.inventory.get("items", {}).has("purchase-1"))
	check(purchased, "Offline shop purchases reach storage (station reply was '%s')" % combat.station_message)
	if not purchased:
		finish()
		return

	var saved_items: Dictionary = saved_pilot().get("equipment", {}).get("items", {})
	check(client.credits == earned - laser_price and saved_items.has("purchase-1"), "The purchase charges its price and is written at once")
	client.equipment_menu.move_item("purchase-1", "laser2")
	replied = await wait_until(func(): return not combat.station_pending)
	var fitted: bool = (replied and combat.station_message == "Fitting saved."
		and combat.inventory.get("items", {}).get("purchase-1", {}).get("slot") == "laser2")
	check(fitted, "Offline hangar fitting installs the laser (station reply was '%s')" % combat.station_message)
	if not fitted:
		finish()
		return
	saved_items = saved_pilot().get("equipment", {}).get("items", {})
	check(saved_items.get("purchase-1", {}).get("slot") == "laser2", "The fitting is written to the offline save")
	check(DirAccess.get_files_at(OfflineAuthority.directory()) == PackedStringArray(["pilots.json"]) and DirAccess.get_directories_at(OfflineAuthority.directory()) == PackedStringArray([OfflineOwnership.LOCK]), "The offline save is one file, with no journal, backup or ledger lock")
	var credits := client.credits
	await check_gate_switch(client)
	await check_coalescing(client)

	# Reload: a new game process finds the same pilot.
	var x1: int = ledger(client)["ammo"]["x1"]
	await close_offline(client)
	check(not DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "Closing the game releases its ownership")
	check(saved_pilot()["ammo"]["x1"] == x1, "Closing the game writes combat use not yet saved")
	client = make_offline("ReloadedPilot")
	check(await wait_until(docked.bind(client)), "The reloaded game reconnects to the offline pilot")
	var reloaded_items: Dictionary = client.session.combat.inventory.get("items", {})
	check(client.credits == credits and reloaded_items.get("purchase-1", {}).get("slot") == "laser2", "Credits and fitting persist across a reload")

	# A temporary file from a write that stopped before its rename is ignored.
	await close_offline(client)
	write_file(save_path("pilots.json.tmp"), "{")
	client = make_offline("InterruptedPilot")
	check(await wait_until(docked.bind(client)) and client.credits == credits and client.session.local_authority.notice.is_empty(), "An unfinished write keeps the saved pilot")
	check(not FileAccess.file_exists(save_path("pilots.json.tmp")), "The unfinished write is cleared")
	var good := FileAccess.get_file_as_string(save_path())

	# A damaged save is kept aside, and a new pilot starts with a notice.
	await close_offline(client)
	write_file(save_path(), "{\"version\": 8, \"pilots\": ")
	client = make_offline("DamagedPilot")
	check(await wait_until(docked.bind(client)), "A damaged save still starts offline play")
	check(client.credits == 0 and not client.session.combat.inventory["items"].has("purchase-1") and client.session.local_authority.saving(), "A damaged save is replaced by a new, saved pilot")
	check(client.session.local_authority.notice.contains("damaged") and client.toast.contains("pilots.json.corrupt"), "The player is told the save was damaged and kept")
	check(FileAccess.get_file_as_string(save_path("pilots.json.corrupt")) == "{\"version\": 8, \"pilots\": " and saved_pilot().get("credits") == 0, "The damaged save is kept beside the new one")

	# A save that is not this game's guest counts as damaged too.
	await close_offline(client)
	var foreign := JSON.stringify({"version": 1, "pilots": {OfflineAuthority.PILOT: {"verifier": "1".repeat(64), "credits": 7}}})
	write_file(save_path(), foreign)
	client = make_offline("ForeignPilot")
	check(await wait_until(docked.bind(client)) and client.credits == 0, "A save from elsewhere starts a new pilot")
	check(FileAccess.get_file_as_string(save_path("pilots.json.corrupt")) == foreign, "A save from elsewhere is kept aside")

	# A save that cannot be read is left alone, and the session plays in memory.
	await close_offline(client)
	DirAccess.remove_absolute(save_path())
	DirAccess.remove_absolute(save_path("pilots.json.corrupt"))
	DirAccess.make_dir_absolute(save_path())
	write_file(save_path().path_join("keep"), "x")
	client = make_offline("UnreadablePilot")
	check(await wait_until(docked.bind(client)) and not client.session.local_authority.saving(), "An unreadable save plays offline without saving")
	check(client.toast.contains("cannot be read") and client.toast.contains("not saved"), "The player is told progress cannot be read or saved")
	var memory: OfflineStore = client.session.local_authority.server.session.store
	check(memory.commit({OfflineAuthority.PILOT: 1234}) and DirAccess.dir_exists_absolute(save_path()) and not FileAccess.file_exists(save_path("pilots.json.corrupt")) and not FileAccess.file_exists(save_path("pilots.json.tmp")), "An unreadable save is neither replaced nor moved")

	# A reset that cannot delete the save keeps the pilot and says so.
	client.session.reset_local_progress()
	check(await wait_until(func(): return docked(client)) and client.toast.contains("Reset failed") and DirAccess.dir_exists_absolute(save_path()), "A reset that cannot delete the save says so")
	await close_offline(client)
	DirAccess.remove_absolute(save_path().path_join("keep"))
	DirAccess.remove_absolute(save_path())
	write_file(save_path(), good)

	# Reset from Settings: confirm, then a new pilot docks.
	client = make_offline("FundedPilot")
	check(await wait_until(docked.bind(client)) and client.credits == credits, "The pilot loads again once the save is readable")
	write_file(save_path("pilots.json.corrupt"), "old")
	var reset := client.settings_menu.reset_progress_button
	check(reset.visible, "Settings offers Reset progress offline")
	reset.pressed.emit()
	check(client.credits == credits and reset.text == SettingsMenu.RESET_CONFIRM, "The first press only asks for confirmation")
	var replaced := client.session.local_authority.store
	reset.pressed.emit()
	check(await wait_until(func(): return docked(client) and client.credits == 0), "Confirming resets to a new docked pilot")
	check(not replaced.locked and client.session.local_authority.store != replaced, "Reset closes the old offline save before the new pilot writes it")
	check(saved_pilot().get("credits") == 0 and not saved_pilot()["equipment"]["items"].has("purchase-1") and not FileAccess.file_exists(save_path("pilots.json.corrupt")), "Reset replaces the save and deletes the kept copy")
	check(client.main_menu.home.visible and client.toast.contains("progress reset"), "Reset returns to the Overview and says so")

	# A failed write ends the offline session, not the game; a reset recovers.
	var store: OfflineStore = client.session.local_authority.server.session.store
	print("Expected below: \"Save temporary path already exists\", from the directory this test puts at pilots.json.tmp.")
	DirAccess.make_dir_absolute(save_path("pilots.json.tmp"))
	var ammo: Dictionary = store.pilots[OfflineAuthority.PILOT]["ammo"].duplicate()
	ammo["x1"] -= 1
	check(store.commit_combat({OfflineAuthority.PILOT: ammo}), "Combat use is accepted before its write")
	check(await wait_until(func(): return not client.session.local and not client.session.connecting), "A failed offline write ends the offline session")
	check(StationUi.offline_preview(client) and client.toast.contains("could not be saved"), "The player is told progress could not be saved")
	await settle(0.3) # Nothing should happen: watch for a reconnect over a fixed window.
	check(not client.session.local and not client.session.connecting, "A failed offline server is not reconnected in a loop")
	DirAccess.remove_absolute(save_path("pilots.json.tmp"))
	client.session.reset_local_progress()
	check(await wait_until(docked.bind(client)), "Reset progress recovers from a failed offline write")

	# A long loading frame cannot time the in-process login out, and an
	# interrupted login is retried.
	var authority := client.session.local_authority
	check(client.session.multiplayer.auth_timeout == 0.0 and authority.server.multiplayer.auth_timeout == 0.0, "The in-process login has no wall-clock timeout")
	var switch_peer := authority.peer.next_client_id
	client.session.disconnect_session("Switching sessions.")
	# The in-process login finishes within a few process frames, often before
	# the next physics frame, so look for it on every process frame.
	check(await wait_until(func(): return client.session.connecting, 6.0, "", true), "Offline mode reconnects after switching sessions")
	client.session.multiplayer.multiplayer_peer.close()
	check(await wait_until(docked.bind(client)) and authority.peer.next_client_id - switch_peer == 2 and client.session.local_authority == authority, "An interrupted offline login is retried on the same offline server")

	# Logins the offline server keeps refusing are retried only a few times.
	var first_peer := authority.peer.next_client_id
	authority.server.session.store.pilots[OfflineAuthority.PILOT]["verifier"] = "0".repeat(64)
	client.session.disconnect_session("Switching sessions.")
	check(await wait_until(func(): return client.toast == FlightSession.LOCAL_LOGIN_FAILED), "Failed offline logins end with an offline-specific message")
	var tried := authority.peer.next_client_id - first_peer
	await settle(0.5) # Nothing should happen: watch for another attempt over a fixed window.
	check(tried == FlightSession.MAX_LOCAL_ATTEMPTS and authority.peer.next_client_id - first_peer == tried and not client.session.connecting, "Offline login is tried %d times, then stops" % tried)
	await close_offline(client)
	OfflineAuthority.discard_save()
	await check_silent_server()
	check_short_read()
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
	await wait_until(func(): return online.session.active)
	check(online.session.active and online.multiplayer.multiplayer_peer is ENetMultiplayerPeer, "The dedicated server still listens on ENet")
	check(online.session.preview_tools_enabled and online.session.store.path.begins_with(data), "The dedicated server still reads its data directory and preview settings")
	check(not online.session.store is OfflineStore and FileAccess.file_exists(data.path_join("pilots.json.combat")) and DirAccess.dir_exists_absolute(data.path_join("pilots.json.lock")), "The dedicated server keeps its ledger lock and combat journal")
	check(not online.session.local and online.session.local_authority == null and online.session.ownership == null, "A dedicated server never starts an offline authority")
	online.session.disconnect_session("Test finished")
	OS.unset_environment("DORBIT_PREVIEW_TOOLS")
	OS.unset_environment("DORBIT_PREVIEW_PILOTS")
	viewport.queue_free()
	await settle()
	finish()


## Combat ammo use reaches the file about a second later, in one write.
func check_coalescing(client: Sector) -> void:
	var store: OfflineStore = client.session.local_authority.server.session.store
	var before := FileAccess.get_file_as_string(save_path())
	var ammo: Dictionary = ledger(client)["ammo"].duplicate()
	ammo["x1"] -= 3
	check(store.commit_combat({OfflineAuthority.PILOT: ammo}) and store.unsaved_since >= 0, "Combat ammo use is accepted at once")
	var since := store.unsaved_since
	ammo = ammo.duplicate()
	ammo["x1"] -= 2
	store.commit_combat({OfflineAuthority.PILOT: ammo})
	check(store.flush(since + OfflineStore.FLUSH_MSEC - 1) and FileAccess.get_file_as_string(save_path()) == before, "Combat use is not written within a second of the first unsaved change")
	check(store.flush(since + OfflineStore.FLUSH_MSEC) and saved_pilot()["ammo"]["x1"] == ammo["x1"] and store.unsaved_since == -1, "Then all of it is written at once")
	# Unsaved use is written by the authority's own clock, too.
	ammo = ammo.duplicate()
	ammo["x1"] -= 1
	store.commit_combat({OfflineAuthority.PILOT: ammo})
	check(await wait_until(func(): return saved_pilot()["ammo"]["x1"] == ammo["x1"], 3.0), "The offline server writes combat use about a second later")
	# Leave one change unsaved; closing the game writes it.
	ammo = ammo.duplicate()
	ammo["x1"] -= 1
	store.commit_combat({OfflineAuthority.PILOT: ammo})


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
	check(client.session.multiplayer.auth_timeout == FlightSession.AUTH_TIMEOUT, "Leaving the offline session restores the normal login timeout")
	check(client.open_rift == -1 and server.open_rift == arena and gate.active, "Leaving the session closes the client's portal, not the server's run")
	check(SectorMaps.links(0, server.open_rift).has(arena) and not SectorMaps.links(0, client.open_rift).has(arena), "Each sector's gate links follow its own portal")
	check(await wait_until(docked.bind(client)), "The offline pilot reconnects after the switch")
	gate.reset()
	check(await wait_until(func(): return not gate.active and server.open_rift == -1), "The test closes the gate run")


## An offline server that logs the pilot in but never sends the sector is
## reconnected only a few times, then reported.
func check_silent_server() -> void:
	var client := make_offline("SilentServer")
	check(await wait_until(docked.bind(client)), "The offline pilot docks before its server goes quiet")
	var authority := client.session.local_authority
	var first_peer := authority.peer.next_client_id
	# Logins still complete, but the server's sector stops simulating and sending.
	authority.server.process_mode = Node.PROCESS_MODE_DISABLED
	client.session.disconnect_session("Switching sessions.")
	var deadline := Time.get_ticks_msec() + 20000
	while client.toast != FlightSession.LOCAL_LOGIN_FAILED and Time.get_ticks_msec() < deadline:
		# Skip the watchdog's wait for the first sector, which is 10 s per session.
		if client.session.active and not client.session.received_snapshot:
			client.session.connect_clock = FlightSession.CONNECT_TIMEOUT
		await physics_frame
	var tried := authority.peer.next_client_id - first_peer
	check(client.toast == FlightSession.LOCAL_LOGIN_FAILED, "Sessions that never receive a sector end with the offline message")
	await settle(0.5) # Nothing should happen: watch for another attempt over a fixed window.
	check(tried == FlightSession.MAX_LOCAL_ATTEMPTS and authority.peer.next_client_id - first_peer == tried and not client.session.connecting and not client.session.active, "A logged-in session without a sector is retried %d times, then stops" % tried)
	await close_offline(client)
	OfflineAuthority.discard_save()


## A save whose read stops short is left alone and the session does not save,
## instead of being called damaged and replaced.
func check_short_read() -> void:
	var folder := OfflineAuthority.directory().path_join("short-read")
	DirAccess.make_dir_recursive_absolute(folder)
	var text := JSON.stringify({"version": 1, "pilots": {OfflineAuthority.PILOT: {"verifier": OfflineAuthority.token().sha256_text(), "credits": 4321}}})
	write_file(folder.path_join(OfflineStore.FILE), text)
	var store := ShortRead.new()
	check(store.open_pilot(folder, OfflineAuthority.PILOT, OfflineAuthority.token().sha256_text()) and not store.saving, "A short read plays without saving")
	check(store.notice.contains("cannot be read") and store.notice.contains("read") and int(store.pilots[OfflineAuthority.PILOT]["credits"]) == 0, "A short read is reported as unreadable, not damaged")
	check(store.persist(store.pilots) and FileAccess.get_file_as_string(folder.path_join(OfflineStore.FILE)) == text and not FileAccess.file_exists(folder.path_join(OfflineStore.FILE + OfflineStore.CORRUPT_SUFFIX)), "A short read leaves the save file alone")
	store.close()
	var whole := OfflineStore.new()
	check(whole.open_pilot(folder, OfflineAuthority.PILOT, OfflineAuthority.token().sha256_text()) and whole.saving and int(whole.pilots[OfflineAuthority.PILOT]["credits"]) == 4321, "A full read of the same file loads the pilot")
	whole.close()
	for file: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)


## A copy that finds the desktop lock plays without saving and never clears the
## lock by itself, even when its owner crashed. Recover save lock clears it
## after the player confirms.
func check_ownership() -> void:
	var client := make_offline("FirstCopy")
	check(await wait_until(docked.bind(client)), "The first copy docks")
	check(client.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 900}), "The first copy saves credits")
	check(not client.settings_menu.recover_lock_button.visible, "A copy that owns the save offers no lock recovery")
	await close_offline(client)
	var saved := FileAccess.get_file_as_string(save_path())
	write_owner("another-copy", OS.get_process_id())
	client = make_offline("SecondCopy")
	check(await wait_until(docked.bind(client)) and client.credits == 900, "A second copy plays the saved pilot")
	check(not client.session.ownership.saving() and not client.session.local_authority.saving() and client.toast.contains(OfflineOwnership.DESKTOP_BUSY), "A second copy says its progress is not saved")
	check(client.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 5}) and FileAccess.get_file_as_string(save_path()) == saved, "A second copy never writes the other copy's save")
	client.session.reset_local_progress()
	check(FileAccess.get_file_as_string(save_path()) == saved and client.toast.contains("Reset progress is unavailable"), "A second copy cannot reset the other copy's save")
	await close_offline(client)
	check(lock_token() == "another-copy", "A second copy leaves the other copy's lock alone")

	# A crashed copy's lock (its process is gone) is not cleared automatically,
	# so two copies starting after a crash both play without saving.
	write_owner("crashed-copy", 2147483000)
	var first := make_offline("AfterCrashA")
	var second := make_offline("AfterCrashB")
	check(await wait_until(func(): return docked(first) and docked(second)), "Both copies dock after a crash")
	check(not first.session.ownership.saving() and not second.session.ownership.saving() and lock_token() == "crashed-copy", "Neither copy takes over a crashed copy's lock by itself")
	check(first.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 1}) and second.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 2}) and FileAccess.get_file_as_string(save_path()) == saved, "Neither copy writes the save")
	await close_offline(second)

	# Recover save lock, confirmed with a second press, makes this copy the writer.
	first.settings_menu.open()
	var recover := first.settings_menu.recover_lock_button
	await wait_until(func(): return first.settings_menu.panel.visible and recover.visible)
	check(recover.visible, "Settings offers Recover save lock while a lock blocks saving")
	recover.pressed.emit()
	check(recover.text == SettingsMenu.RECOVER_CONFIRM and lock_token() == "crashed-copy", "The first press only asks for confirmation")
	recover.pressed.emit()
	check(await wait_until(func(): return docked(first) and first.session.ownership.saving() and first.session.local_authority.saving()), "Confirming takes the lock and reloads the pilot in a saving session")
	check(first.credits == 900 and lock_token() == first.session.ownership.token and first.toast == FlightSession.LOCAL_LOCK_RECOVERED, "The saved pilot is reloaded and the player is told this window now saves")
	check(first.session.local_authority.server.session.store.commit({OfflineAuthority.PILOT: 950}) and int(saved_pilot()["credits"]) == 950, "The recovered copy writes the save")
	first.settings_menu.open()
	await wait_until(func(): return first.settings_menu.panel.visible and not recover.visible)
	check(first.settings_menu.panel.visible and not recover.visible, "Recover save lock is hidden once this copy owns the save")
	await close_offline(first)
	check(not DirAccess.dir_exists_absolute(OfflineOwnership.lock_path()), "The recovered copy releases the lock on close")
	OfflineAuthority.discard_save()
	OfflineOwnership.remove_lock()


## LoopbackPeer delivers what a peer sent before it closed, then announces the
## disconnection; it never announces a peer that left before it was seen.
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
	var client_events: Array[String] = []
	client_api.peer_packet.connect(func(id: int, _packet: PackedByteArray): client_events.append("packet %d" % id))

	var client := server.connect_client()
	client_api.multiplayer_peer = client
	check(await wait_until(func(): return events.has("connected %d" % client.unique_id), 2.0), "A loopback client connects")
	client_api.send_bytes(PackedByteArray([1, 2, 3]))
	client.close()
	await wait_until(func(): return events.has("disconnected %d" % client.unique_id), 2.0)
	check(events == ["connected %d" % client.unique_id, "packet %d" % client.unique_id, "disconnected %d" % client.unique_id], "A closing client's last packets arrive before its disconnection: %s" % [events])

	# Leaving before either side polled: no announcement, and nothing left over.
	for server_side: bool in [false, true]:
		events.clear()
		var early := server.connect_client()
		if server_side:
			server.disconnect_peer(early.unique_id)
		else:
			early.close()
		await settle(0.1) # Nothing should be announced: watch over a fixed window.
		check(events.is_empty() and not server.links.has(early.unique_id) and server.connects.is_empty() and server.disconnects.is_empty(), "A client the %s cancels before either side polls is never announced" % ["server" if server_side else "client"])

	# Leaving before the server polled the connection: never announced either way.
	for server_side: bool in [false, true]:
		events.clear()
		var brief := server.connect_client()
		brief.poll()
		if server_side:
			server.disconnect_peer(brief.unique_id)
		else:
			brief.close()
		await settle(0.1) # Nothing should be announced: watch over a fixed window.
		check(events.is_empty() and not server.links.has(brief.unique_id) and server.connects.is_empty(), "A client the %s drops before the server saw it is never announced" % ["server" if server_side else "client"])

	# The server closes: the client reads what was sent, then closes.
	var reader := server.connect_client()
	client_api.multiplayer_peer = reader
	check(await wait_until(func(): return reader.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and events.has("connected %d" % reader.unique_id), 2.0), "A second loopback client connects")
	server_api.send_bytes(PackedByteArray([4]), reader.unique_id)
	server.disconnect_peer(reader.unique_id)
	await wait_until(func(): return reader.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 2.0)
	check(client_events == ["packet 1"] and reader.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, "A client reads the server's last packet before it closes")
	client_api.multiplayer_peer = null

	# Forced disconnects drop packets already sent; normal ones keep them.
	for force: bool in [false, true]:
		var peer := server.connect_client()
		peer.poll()
		await settle(0.1)
		server.set_target_peer(peer.unique_id)
		server.put_packet(PackedByteArray([7]))
		server.disconnect_peer(peer.unique_id, force)
		check(peer.get_available_packet_count() == (0 if force else 1), "A %s disconnect %s packets already sent" % ["forced" if force else "normal", "discards" if force else "keeps"])
		peer.poll()
		check(peer.get_connection_status() == (MultiplayerPeer.CONNECTION_DISCONNECTED if force else MultiplayerPeer.CONNECTION_CONNECTED), "A client with nothing left to read closes on its next poll")
		peer.get_packet()
		peer.poll()
		check(peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, "A client closes once it has read the last packet")
	server_api.multiplayer_peer = null
	set_multiplayer(null, server_root.get_path())
	set_multiplayer(null, client_root.get_path())
	server_root.queue_free()
	client_root.queue_free()
	await settle(0.1)
