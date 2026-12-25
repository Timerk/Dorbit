extends "res://tests/network_test.gd"
## Telegraphed attacks across a real connection with a 150 ms round trip: the
## client draws what the server announced, on the timeline of its own ship, and
## the server alone decides the hit.

const PORT := 24933


func run() -> void:
	var server := make_sector("AttackServer", true, PORT)
	var client := make_sector("AttackClient")
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	server.set_physics_process(true)
	client.set_physics_process(true)
	if not await wait_until(func(): return server.session.active, 8.0, "the dedicated server opens its port"):
		finish()
		return
	client.session.use_net_simulator = true
	client.session.net_simulator.set_seed(5)
	client.session.net_simulator.set_round_trip(150.0, 0.0, 0.0)
	check(client.session.join("127.0.0.1", test_port(PORT)) == OK, "Client joins through the simulator")
	check(await wait_until(func(): return client.session.received_snapshot, 10.0), "Snapshots arrive through the relay")
	var id := client.multiplayer.get_unique_id()
	if not server.session.ships.has(id):
		finish()
		return
	var remote := server.session.ships[id]
	var sentinel: Alien
	for enemy: Alien in server.map_rosters[0].values():
		if enemy.kind == "Sentinel" and sentinel == null:
			sentinel = enemy
		else:
			enemy.alive = false
			enemy.respawn = 600.0
	var hits := [0]
	sentinel.attacked.connect(func(event: Dictionary, _marked: Pilot) -> void: hits[0] += int(event["stage"] == "hit"))
	remote.max_hull = 100000000.0
	remote.hull = remote.max_hull
	remote.position = sentinel.home_position + Vector3(0, 0, 170)
	sentinel.last_attacker = remote
	await create_timer(1.0).timeout

	check(await wait_until(func(): return not client.attack_warnings.is_empty(), 12.0), "The client shows the wind-up")
	var warning: AttackWarning = client.attack_warnings.values()[0]
	check(warning.on_me and warning.attack == Alien.Attacks.LANCE, "The warning is aimed at this pilot")
	var pressed := hits[0] as int
	check(await wait_until(func(): return warning.locked, 6.0), "The lock arrives")
	print("Lock first drawn %.2f s after the server's, on the pilot's timeline" % warning.age)
	check(warning.age < Alien.Attacks.LOCK, "At 150 ms the line is still drawn before the launch")
	# Where the bolt is drawn when the server reports the hit, on the client's clock.
	var gap := INF
	var closest_age := 0.0
	while is_instance_valid(warning) and not warning.over():
		if warning.launched:
			var distance := warning.heads[0].global_position.distance_to(client.player.global_position)
			if distance < gap:
				gap = distance
				closest_age = warning.age
		await process_frame
	check(hits[0] == pressed + 1, "The server lands the shot on a pilot who holds still")
	check(gap < 12.0, "The drawn bolt reaches the drawn ship (%.1f m at %.2f s)" % [gap, closest_age])
	check(server.attack_warnings.is_empty(), "The dedicated server draws nothing")

	# The evade key reaches the server and avoids the next shot.
	check(await wait_until(func(): return client.attack_warnings.values().any(func(next: AttackWarning) -> bool: return next.locked and next.fading < 0.0 and not next.launched), 15.0), "A second lock arrives")
	var before := hits[0] as int
	var start := remote.position
	Input.action_press("strafe_right")
	Input.action_press("evade")
	await create_timer(0.5).timeout
	Input.action_release("evade")
	check(remote.evade_cooldown > 0 and remote.position.distance_to(start) > 12.0, "The server flies the burst")
	await create_timer(1.2).timeout
	Input.action_release("strafe_right")
	check(hits[0] == before, "The burst avoids the shot at a 150 ms round trip")
	client.session.disconnect_session("Test leave")
	check(client.attack_warnings.is_empty(), "Leaving clears the warnings")
	finish()
