extends "res://tests/network_combat_test.gd"
## A server has no local pilot. Exercise all ten slots and combat with real ENet clients.


func without_industry(pilot: Dictionary) -> Dictionary:
	var result := pilot.duplicate(true)
	result.erase("skylab") # Server-time production continues during purchases and rejected retries.
	return result


func conserved_ledger(text: String) -> Dictionary:
	var result: Dictionary = JSON.parse_string(text)
	for pilot: Dictionary in result["pilots"].values(): pilot.erase("skylab")
	return result


func deliver_command(server: Sector, client: Sector, movement: Vector3, boost: bool, fire: bool, encounter: int) -> void:
	# Ten worlds compete with other CI checks; wait for receipt rather than a delay
	# or a wall-clock age. Combat sees the receipt in the same turn.
	var received := await deliver_intents(server, [client], [intent(fire, 0, encounter, 0, movement, boost)], "dedicated")
	check(received and server.session.combat.remote_firing(client.multiplayer.get_unique_id()) == fire, "Dedicated server receives fresh flight intent within the convergence timeout")


func run() -> void:
	var server := make_sector("Dedicated", true)
	# Ten rendered fixture worlds can starve authentication frames under CI load.
	# This positive capacity check has its own budget; rejection tests retain the
	# production timeout and production settings are unchanged.
	server.multiplayer.auth_timeout = 15.0
	check(server.player == null and server.hud == null and server.audio == null and server.session.menu == null, "Server creates no local player, HUD, audio or menu")
	check(server.session.active and server.session.ships.is_empty(), "Dedicated server starts with zero pilots")
	check(server.find_children("*", "MeshInstance3D", true, false).is_empty(), "Server creates no render meshes")
	var time := server.alien.patrol_time
	server.session.tick(0.1)
	check(server.alien.patrol_time > time, "Empty server continues simulating without a host pilot")
	var challenges: Dictionary[int, int] = {}
	var proofs: Dictionary[int, String] = {}
	server.multiplayer.peer_authenticating.connect(func(id: int): challenges[id] = Time.get_ticks_msec())
	server.multiplayer.auth_callback = func(id: int, data: PackedByteArray):
		server.session.authenticate(id, data)
		proofs[id] = "verified" if server.session.pilot_ids.has(id) else "rejected"
	var clients: Array[Sector] = []
	var peer_ids: Array[int] = []
	var failed_at: Dictionary[int, int] = {}
	for index in range(10):
		var client := make_sector("Client%d" % index)
		client.session.credential_id = "pilot%d" % index
		client.session.credential_token = test_token(index)
		client.multiplayer.auth_timeout = 15.0
		client.multiplayer.peer_authentication_failed.connect(func(_id: int): failed_at[index] = Time.get_ticks_msec())
		clients.append(client)
	# Build all viewport worlds before starting authentication deadlines. Heavy
	# synchronous scene creation must not stall the first peers' handshakes.
	var started := Time.get_ticks_msec()
	for index in range(clients.size()):
		var client := clients[index]
		var result := client.session.join("127.0.0.1", test_port(24683))
		check(result == OK and client.multiplayer.auth_timeout == 15.0, "Client %d begins joining within its own login budget" % index)
		peer_ids.append(client.multiplayer.multiplayer_peer.get_unique_id() if result == OK else 0)
	# Admission spans several ENet/authentication frames. Wait for the actual roster,
	# rather than assuming all ten peers finish within 500 ms on a busy CI runner.
	var deadline := Time.get_ticks_msec() + 20000
	while (server.session.ships.size() < 10 or clients.any(func(peer: Sector): return not peer.session.active)) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(server.session.ships.size() == 10 and not server.session.ships.has(1), "All ten slots belong to clients, with no ghost host ship")
	if server.session.ships.size() != 10:
		for index in range(clients.size()):
			var client := clients[index]
			var peer_id := peer_ids[index]
			var challenge_ms := challenges[peer_id] - started if challenges.has(peer_id) else -1
			var failed_ms := failed_at[index] - started if failed_at.has(index) else -1
			print("Admission diagnostic: pilot%d peer=%d challenge_ms=%d proof=%s client_sent_proof=%s failed_ms=%d active=%s status=%s" % [
				index, peer_id, challenge_ms, proofs.get(peer_id, "not received"), client.session.auth_proof_sent, failed_ms,
				client.session.active, client.session.status])
		finish()
		return
	deadline = Time.get_ticks_msec() + 8000
	while clients.any(func(peer: Sector): return not peer.session.received_snapshot) and Time.get_ticks_msec() < deadline:
		await replicate(server)
	for client in clients:
		check(client.session.ships.size() == 10 and client.session.received_snapshot, "Client receives full ten-player roster and snapshot")
	check(server.find_children("*", "Camera3D", true, false).is_empty(), "Remote server pilots create no cameras")
	check(collision_geometry(server) == collision_geometry(clients[0]), "Headless station and asteroid colliders match the rendered client's geometry")
	server.autopilot.collect_obstacles()
	for pilot_id in server.session.ships:
		var berth := server.session.ships[pilot_id].position
		check(berth.distance_to(Sector.STATION_POSITION) <= Sector.REPAIR_RADIUS
			and server.session.clear_berth(pilot_id, berth) == berth
			and server.autopilot.segment_clear(berth, berth + Vector3.FORWARD * 150.0),
			"Every concurrent departure starts in a distinct protected berth with a clear lane")
	for index in FlightSession.MAX_PLAYERS:
		var alternate := FlightSession.alternate_berth(index)
		check(alternate.distance_to(Sector.STATION_POSITION) <= Sector.REPAIR_RADIUS
			and server.autopilot.segment_clear(alternate, alternate + Vector3.FORWARD * 150.0),
			"Alternate launch and rescue positions clear the crossbeam and stay in service range")
	var client := clients[0]
	var id := client.multiplayer.get_unique_id()
	var remote := server.session.ships[id]
	var combat := server.session.combat
	var alien := server.alien
	remote.position = Vector3(0, 200, 0)
	alien.position = Vector3(0, 200, -100)
	alien.home_position = alien.position
	var start := remote.position
	await deliver_command(server, client, Vector3(0, 0, -1), true, false, alien.life)
	server.session.tick(0.1)
	check(remote.position.z < start.z and remote.energy < 100, "Dedicated server simulates client movement and boost")
	await physics_frame
	var initial := alien.shield
	await deliver_command(server, client, Vector3.ZERO, false, true, alien.life)
	combat.tick(0.01)
	check(alien.shield < initial and id in alien.contributors, "Dedicated server validates client fire and contribution")
	alien.take_damage(alien.max_hull + alien.max_shield + 1.0, remote)
	await replicate(server)
	check(client.credits == 1500 and client.kills == 1, "Dedicated server awards the full pool to the sole contributor")
	check(clients[1].credits == 0, "Uninvolved clients receive no reward")
	remote.take_damage(remote.max_shield + remote.max_hull / 12.0, alien)
	remote.position = combat.records[id]["spawn"]
	remote.velocity = Vector3.ZERO
	remote.time_since_hit = 6
	await request_repair(client)
	await replicate(server)
	check(client.credits == 1498 and client.player.hull == remote.max_hull, "Repair is charged and confirmed by the dedicated server")
	check(clients[1].session.ships[id].hull == remote.max_hull, "An observing client receives repaired health")
	remote.take_damage(remote.max_hull + remote.max_shield + 1.0, alien)
	await replicate(server)
	check(not client.player.alive and client.credits == 1488, "Dedicated server applies destruction and rescue fee")
	combat.tick(3.1)
	await replicate(server)
	check(client.player.alive and client.player.position.is_equal_approx(remote.position), "Dedicated server respawns the player")
	var sequence := server.session.snapshot_sequence + 2
	var saved: Dictionary = client.session.goals[id].duplicate()
	var newer := saved.duplicate()
	newer["shield"] = 20.0
	client.session.snapshot({id: newer}, combat.pack_alien(alien), sequence)
	client.session.snapshot({id: saved}, combat.pack_alien(alien), sequence - 1)
	check(client.player.shield == 20.0, "An older chunk cannot roll back a newer player snapshot")
	var other_id := clients[1].multiplayer.get_unique_id()
	var other: Dictionary = client.session.goals[other_id].duplicate()
	other["shield"] = 30.0
	client.session.snapshot({other_id: other}, combat.pack_alien(alien), sequence - 1)
	check(client.session.ships[other_id].shield == 30.0, "An out-of-order chunk for a different pilot is still applied")
	server.session.snapshot_sequence = sequence
	await replicate(server)
	check(client.player.shield == remote.shield, "Subsequent server snapshots converge after reordered chunks")
	for peer in clients:
		peer.session.disconnect_session("Test disconnect")
	await wait_until(func(): return server.session.ships.is_empty() and combat.records.is_empty())
	check(server.session.active and server.session.ships.is_empty() and combat.records.is_empty(), "Last player leaving keeps the server running and clears player state")
	server.session.tick(13)
	check(server.alien.alive, "Alien respawns on an empty server")
	client.client_only = true
	client.session.join("127.0.0.1", test_port(24683))
	await wait_until(admitted.bind(client), 8.0, "client is admitted")
	await replicate(server)
	check(client.session.ships.size() == 1 and client.session.received_snapshot, "A player reconnects to the still-running server")
	client.session.launch()
	await wait_until(func(): return not client.preflight)
	check(client.credits == 1488, "Reconnect restores the authenticated pilot's saved credits")
	server.session.disconnect_session("Test shutdown")
	await wait_until(func(): return not client.session.active)
	check(not client.session.active and client.session.menu.visible, "Server shutdown returns client to connection menu")
	var before := client.alien.patrol_time
	client.set_paused(false)
	client._physics_process(1.0)
	check(client.alien.patrol_time == before, "Disconnected normal client cannot start a separate solo simulation")
	print("Dedicated server checks complete")
	finish()


func collision_geometry(sector: Sector) -> Dictionary:
	var result: Dictionary = {}
	for body: StaticBody3D in sector.find_children("*", "StaticBody3D", true, false):
		for collider: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
			result[str(body.global_position)] = collider.shape.get_debug_mesh().get_aabb()
	return result
