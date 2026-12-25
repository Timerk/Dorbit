extends "res://tests/dedicated_server_test.gd"
## Independent encounters over real ENet peers, including life changes and late joins.


func fire_at(server: Sector, clients: Array[Sector], enemies: Array[Alien], life: int = -1, phase: String = "fire") -> void:
	# All simultaneous intents must reach the server in the same turn, so combat
	# can consume them together however long each frame takes.
	var intents: Array[Dictionary] = []
	for index in range(clients.size()):
		var enemy := enemies[index]
		intents.append(intent(true, int(clients[index].player.get_meta("life", 0)), enemy.life if life < 0 else life, enemy.alien_id))
	check(await deliver_intents(server, clients, intents, phase), "Server receives fresh fire intents for every requested encounter")


func run() -> void:
	var server := make_sector("HuntServer", true)
	var first := make_sector("First")
	var second := make_sector("Second")
	var late := make_sector("Late")
	var clients: Array[Sector] = [first, second, late]
	for index in range(2):
		clients[index].session.credential_id = "pilot%d" % index
		clients[index].session.credential_token = test_token(index)
		clients[index].session.join("127.0.0.1", test_port(24683))
	await wait_until(func(): return server.session.ships.size() == 2 and first.session.active and second.session.active)
	check(server.session.ships.size() == 2, "Two authenticated pilots join the hunt")
	if server.session.ships.size() != 2:
		await finish()
		return
	var combat := server.session.combat
	var first_id := first.multiplayer.get_unique_id()
	var second_id := second.multiplayer.get_unique_id()
	var p := server.session.ships[first_id]
	var q := server.session.ships[second_id]
	var scout := server.aliens[1]
	var heavy := server.aliens[4]
	var original := scout.position
	scout.position = Sector.STATION_POSITION + Vector3.RIGHT * Sector.PROTECTION_RADIUS
	p.position = scout.position - Vector3.RIGHT
	q.position = scout.position + Vector3.RIGHT * 20
	check(combat.choose_target(scout) == q, "A nearer protected pilot cannot hide an eligible target")
	q.position = scout.position + Vector3.RIGHT * float(scout.tuning()["detection"])
	check(combat.choose_target(scout) == null, "A pilot exactly at the detection limit stays out of range")
	scout.position = original
	p.position = scout.position + Vector3(0, 0, 90)
	q.position = heavy.position + Vector3(0, 0, 90)
	await physics_frame
	await replicate(server)
	check(server.aliens.size() == 5 and first.aliens.size() == 5, "Bounded roster contains two Scouts, two Sentinels and one Heavy")
	for enemy: Alien in server.aliens.values():
		check(SnapshotCodec.alien_entry(combat.pack_alien(enemy), 1).size() <= 58, "Alien snapshot entry stays compact")
		check(not first.aliens[enemy.alien_id].simulation_authority, "Clients cannot simulate any alien")
	first.session.send_command(Vector3.ZERO, Vector3.ZERO, false, true, 0, 0, 999)
	await settle(0.06) # A refused intent has no reply to wait for.
	check(not combat.remote_firing(first_id), "Unknown alien IDs cannot fire or claim a reward")
	# Regress CI stalls after settings have loaded: fire intents age in server
	# ticks, so slow frames alone never expire them.
	var previous_max_fps := Engine.max_fps
	Engine.max_fps = 1
	await fire_at(server, [first, second], [scout, heavy], -1, "slow-frame simultaneous encounters")
	combat.tick(0.01)
	# Own polling during this regression so a convenient automatic poll cannot
	# hide a missing receipt barrier in fire_at. Restore it before other fixtures.
	var previous_multiplayer_poll := multiplayer_poll
	multiplayer_poll = false
	await process_frame
	await process_frame
	check(combat.remote_firing(first_id) and combat.remote_firing(second_id), "Slow frames without server ticks keep both fire intents")
	# Server ticks without input packets expire the intents at the production timeout.
	server.session.server_tick += FlightSession.INPUT_TIMEOUT_TICKS
	check(not combat.remote_firing(first_id) and not combat.remote_firing(second_id), "Input timeout ticks expire both received fire intents")
	await fire_at(server, [first, second], [scout, heavy], -1, "slow-frame retry after expiry")
	check(combat.remote_firing(first_id) and combat.remote_firing(second_id), "ENet retries restore both fresh intents together after expiry")
	multiplayer_poll = previous_multiplayer_poll
	Engine.max_fps = previous_max_fps
	check(scout.shield < scout.max_shield and heavy.shield < heavy.max_shield, "Two simultaneous fire intents damage independent aliens")
	check(scout.contributors == [first_id] and heavy.contributors == [second_id], "Contributions belong only to the damaged alien")
	check(combat.choose_target(scout) == p and combat.choose_target(heavy) == q, "Aliens independently choose nearby eligible opponents")
	check(scout.engaged and heavy.engaged, "Both encounters run at the same time")
	await replicate(server)
	second.select_target(second.aliens[4])
	second.auto_fire = true
	q.position = heavy.position + Vector3(0, 0, 900)
	await replicate(server)
	second.validate_target()
	check(second.target == second.aliens[4] and second.auto_fire, "Replicated movement beyond selection and weapon range keeps the client lock and fire intent")
	q.position = heavy.position + Vector3(0, 0, 90)
	await replicate(server)
	second.validate_target()
	check(second.target == second.aliens[4] and second.auto_fire, "Returning to combat range preserves the same client lock")
	var heavy_health := heavy.hull + heavy.shield
	var heavy_life := heavy.life
	await fire_at(server, [second], [heavy], -1, "Heavy before Scout death")
	check(combat.remote_firing(second_id), "Heavy fire command is fresh before another alien dies")
	scout.take_damage(scout.max_hull + scout.max_shield + 1.0, p)
	check(combat.remote_firing(second_id), "Scout death preserves the Heavy fire command before its timeout")
	await replicate(server)
	check(combat.records[first_id]["credits"] == 300 and combat.records[second_id]["credits"] == 0, "Scout pays only its contributor")
	check(heavy.hull + heavy.shield == heavy_health and heavy.life == heavy_life and heavy.contributors == [second_id], "Scout death preserves Heavy health, life and contributions")
	# These clients disable physics/input heartbeats. Snapshot convergence may take
	# longer than the input timeout; check retained intent independently of its age.
	var heavy_command: Dictionary = server.session.commands.get(second_id, {})
	check(second.target == second.aliens[4] and second.auto_fire and combat.remote_target(second_id) == heavy and heavy_command.get("fire", false) and heavy_command.get("encounter", -1) == heavy.life, "Another alien's death preserves Heavy targeting and fire intent")
	var timer := scout.respawn
	var damaged_hull := heavy.hull
	var damaged_shield := heavy.shield
	# Crossing the limit of a hunt invalidates the life before any queued lethal shot can land.
	heavy.position = heavy.home_position + Vector3(float(heavy.tuning()["leash"]) * Alien.CHASE_LEASH + 1, 0, 0)
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, q)
	check(heavy.alive, "Lethal damage outside the leash cannot grant a kill")
	combat.tick(0.01)
	check(heavy.returning and heavy.life == heavy_life + 1 and heavy.contributors.is_empty(), "Leash reset clears only that life's contributions")
	check(heavy.hull == damaged_hull and heavy.shield == damaged_shield and scout.respawn < timer, "Retreat preserves damaged health without restarting another respawn")
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, q)
	check(heavy.alive and combat.records[second_id]["credits"] == 0, "Returning alien rejects damage and rewards")
	await replicate(server)
	check(second.target == second.aliens[4] and not second.auto_fire, "Returning target remains locked while stale fire stops on its client")
	late.session.credential_id = "pilot2"
	late.session.credential_token = test_token(2)
	late.session.join("127.0.0.1", test_port(24683))
	await wait_until(admitted.bind(late), 8.0, "late is admitted")
	await replicate(server)
	for enemy: Alien in server.aliens.values():
		var copy := late.aliens[enemy.alien_id]
		check(copy.kind == enemy.kind and copy.life == enemy.life and copy.alive == enemy.alive and copy.returning == enemy.returning
			and absf(copy.hull - enemy.hull) <= 0.125 and absf(copy.shield - enemy.shield) <= 0.125
			and is_equal_approx(copy.respawn, enemy.respawn) and copy.position.distance_to(enemy.position) <= 0.0034,
			"Late join receives exact identity and respawn state and bounded public pose and health")
	# Reject stale snapshots independently; another entity's older chunk is still useful.
	var newer := combat.pack_alien(heavy)
	newer["hull"] = 200.0
	var sequence := server.session.snapshot_sequence + 2
	late.session.snapshot({}, newer, sequence)
	late.session.snapshot({}, combat.pack_alien(heavy), sequence - 1)
	late.session.snapshot({}, combat.pack_alien(scout), sequence - 1)
	check(late.aliens[4].hull == 200 and not late.aliens[1].alive, "Reordered alien chunks converge independently")
	server.session.snapshot_sequence = sequence
	# This loop simulates up to 30 s of combat. Random alien homes can place
	# another alien near the parked pilot, whose death would erase its command
	# and reject the stale-encounter intent below. Keep both pilots protected.
	p.position = Sector.STATION_POSITION
	q.position = Sector.STATION_POSITION + Vector3(0, 120, 0)
	for step in range(1800):
		if not heavy.returning:
			break
		await physics_frame
		combat.tick(1.0 / 60.0)
	check(heavy.position.distance_to(heavy.home_position) <= float(heavy.tuning()["leash"]) - heavy.leash_margin(), "Returning alien actually flies back inside its leash")
	check(not heavy.returning and heavy.available(), "Alien becomes huntable again once back inside its leash")
	check(heavy.hull == damaged_hull, "Returning home before the recovery delay preserves hull damage")
	await fire_at(server, [second], [heavy], heavy_life, "stale encounter after retreat")
	check(not combat.remote_firing(second_id), "Old fire intent cannot cross a retreat reset")
	# Abandoning an active fight for station protection also resets eligibility.
	q.position = Sector.STATION_POSITION + Vector3(0, 120, 0)
	var shield := q.shield
	heavy.try_fire(q)
	check(q.shield == shield, "Alien cannot attack a station-protected pilot")
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, q)
	check(heavy.alive and heavy.contributors.is_empty(), "Protected pilot cannot farm an alien")
	p.position = heavy.position + Vector3(0, 0, 90)
	heavy.take_damage(1, p)
	heavy.engaged = true
	p.position = Sector.STATION_POSITION
	combat.tick(0.01)
	check(heavy.contributors.is_empty(), "Abandoned encounter loses reward eligibility")
	# A new life rewards only new contributions, including equal integer splitting.
	heavy.position = heavy.home_position
	combat.tick(0.01)
	p.position = heavy.position + Vector3(0, 0, 90)
	q.position = heavy.position + Vector3(20, 0, 90)
	heavy.take_damage(1, p)
	p.take_damage(p.max_hull + p.max_shield + 1.0, heavy)
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, q)
	check(combat.records[first_id]["credits"] == 5290 and combat.records[second_id]["credits"] == 5000, "Heavy pool splits equally, including a contributor awaiting rescue after its fee")
	heavy.take_damage(heavy.max_hull + heavy.max_shield + 1.0, q)
	check(combat.records[second_id]["credits"] == 5000, "Repeated destruction cannot pay twice")
	# No connected pilots are needed to restore the bounded population.
	for client in clients:
		client.session.disconnect_session("Empty-sector check")
	await wait_until(func(): return server.session.ships.is_empty())
	for step in range(25):
		server.session.tick(1.0)
	check(server.session.ships.is_empty() and server.aliens.size() == 5, "Empty server keeps the fixed population bound")
	for enemy: Alien in server.aliens.values():
		check(enemy.alive and enemy.contributors.is_empty(), "Every slot respawns without stale contributors")
	check(scout.life == 1 and heavy.life == 3, "Each death respawns once and retreat resets increment only their own life")
	var blocked := server.aliens[0]
	blocked.take_damage(100.0, null)
	var blocked_hull := blocked.hull
	var blocked_shield := blocked.shield
	blocked.position = blocked.home_position + Vector3(float(blocked.tuning()["leash"]) + 10.0, 0, 0)
	blocked.check_retreat(null)
	SectorVisuals.add_box_collider(server, blocked.position, Vector3(30, 30, 30))
	await physics_frame
	blocked.fly(0.01, null, Sector.STATION_POSITION)
	check(blocked.returning, "Blocked return stays unavailable")
	blocked.fly(Alien.RETURN_TIMEOUT, null, Sector.STATION_POSITION)
	check(blocked.available() and blocked.position.is_equal_approx(blocked.home_position) and blocked.contributors.is_empty(), "Return timeout restores a blocked slot safely at home")
	check(blocked.hull == blocked_hull and blocked.shield == blocked_shield, "Return timeout never refills health independently of combat recovery")
	# Each Tab selects by cursor distance, even when another target is already locked.
	var control := first
	(control.get_parent() as SubViewport).size = Vector2i(1280, 720)
	control.player.position = Sector.SPAWN_POSITION
	for enemy: Alien in control.aliens.values():
		enemy.position = enemy.home_position
		enemy.returning = false
		enemy.reset_health()
	# Random homes can be behind the camera; arrange an on-screen targeting fixture.
	control.aliens[2].position = control.player.position + Vector3(20, 0, -150)
	var cursor := control.player.camera.unproject_position(control.aliens[2].global_position)
	control.cycle_target(cursor)
	check(control.target == control.aliens[2], "Tab selects the available enemy nearest the cursor")
	control.cycle_target(cursor)
	check(control.target == control.aliens[2], "Repeated Tab does not cycle away from the cursor")
	control.select_target(control.aliens[1])
	control.aliens[1].returning = true
	control.validate_target()
	check(control.target == control.aliens[1], "Returning enemy retains its lock")
	control.select_target(control.aliens[0])
	control.player.position = Vector3(0, 0, 699)
	control.validate_target()
	check(control.target == control.aliens[0], "Out-of-range target remains locked")
	control.player.position = Vector3(0, 100, 0)
	control.player.rotation = Vector3.ZERO
	control.aliens[2].position = Vector3(0, 100, -80)
	control.aliens[2].returning = false
	await physics_frame
	await process_frame
	control.pick_target(control.player.camera.unproject_position(control.aliens[2].global_position))

	check(control.target == control.aliens[2], "Left click selects the alien under the camera ray")
	control.aliens[2].alive = false
	control.validate_target()
	check(control.target == null, "Destroyed click target clears")
	server.session.disconnect_session("Complete")
	await finish()
