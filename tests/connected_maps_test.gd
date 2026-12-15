extends "res://tests/dedicated_server_test.gd"
## Bidirectional travel, map isolation and stale packets over authenticated ENet peers.


func replicate(host: Sector) -> void:
	var expected := host.session.snapshot_sequence + 1
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		host.session.send_snapshot()
		await settle(0.05)
		var complete := true
		for viewport in worlds:
			var peer := viewport.get_child(0) as Sector
			if peer == host or not peer.session.active:
				continue
			for alien_id: int in host.map_rosters[peer.map_id]:
				complete = complete and peer.session.alien_sequences.get(alien_id, -1) >= expected
			for id: int in host.session.ships:
				if id != peer.multiplayer.get_unique_id() and (host.session.ships[id].map_id != peer.map_id or host.session.ships[id].get_meta("docked", false)):
					continue
				complete = complete and peer.session.player_sequences.get(id, -1) >= expected
		if complete:
			return
	check(false, "Current-map snapshots converge")


func travel(server: Sector, client: Sector, destination: int) -> void:
	var id := client.multiplayer.get_unique_id()
	var ship := server.session.ships[id]
	var source := ship.map_id
	ship.position = SectorMaps.gate_position(source, destination)
	server.session.jump_until.erase(id)
	await replicate(server)
	client.set_paused(false)
	client.session.request_jump()
	await wait_until(func(): return ship.map_id == destination and client.map_id == destination and not client.session.jump_pending)
	check(ship.map_id == destination and client.map_id == destination, "Gate transfers authority and owner from M%d to M%d" % [source + 1, destination + 1])
	check(not client.session.jump_pending and ship.velocity.is_zero_approx() and client.target == null and not client.auto_fire, "Transfer clears intent and finishes acknowledgement")
	check(ship.position.distance_to(SectorMaps.gate_position(destination, source)) <= SectorMaps.JUMP_RADIUS and SectorMaps.protected(ship), "Arrival is beside the reciprocal gate and protected")
	await replicate(server)
	for enemy: Alien in client.world_aliens.values():
		check(enemy.visible == (enemy.map_id == destination and enemy.alive), "Only current-map aliens are rendered")
	check((client.get_node("SpaceDust") as SpaceDust).visible, "Space dust stays visible after jumping to M%d" % [destination + 1])


func check_gate_covers() -> void:
	# Headless travel skips the first-visit presentation entirely.
	for destination: int in SectorMaps.MAPS:
		var source := 1 if destination == 0 else 0
		var cover := GateCover.new(source, destination)
		var map: Dictionary = SectorMaps.MAPS[destination]
		check(cover.departure == SectorMaps.code(source) and cover.arrival + " / " + cover.title == map["name"].to_upper(), "Transit shows the departure code and full destination")
		check(cover.accent == map["color"] and cover.color.a == 1.0, "Transit uses the destination tint on an opaque field")
		check(cover.anchor_right == 1.0 and cover.anchor_bottom == 1.0 and not cover.is_processing(), "Transit fills the viewport without continuous animation")
		for unit in [1.0, 2.4]:
			var pixels := cover.title_size(unit)
			var width := StationUi.BOLD.get_string_size(cover.title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
			check(width <= GateCover.TITLE_WIDTH * unit + 2.0 and pixels >= 28 * unit, "Destination fits at native size between gate markers")
		cover.free()


func run() -> void:
	check_gate_covers()
	var server := make_sector("MapServer", true)
	var orientation_probe := Alien.new()
	orientation_probe.render_enabled = false
	orientation_probe.map_id = 3
	server.add_child(orientation_probe)
	orientation_probe.home_position = Vector3(45000, 100, 100)
	orientation_probe.position = orientation_probe.home_position - Vector3(0.4, 0, 0)
	orientation_probe.patrol_time = -0.1
	orientation_probe.fly(0.1, null, Sector.STATION_POSITION)
	check((-orientation_probe.global_basis.z).dot(Vector3.RIGHT) > 0.1, "Frontier alien turns toward a nearby point despite approximate global point equality")
	orientation_probe.queue_free()
	var first := make_sector("FirstMapPilot")
	var second := make_sector("SecondMapPilot")
	var late := make_sector("LateMapPilot")
	var clients: Array[Sector] = [first, second, late]
	var arena_slots := 0
	for gate_id: String in GalaxyGates.ORDER:
		arena_slots += GalaxyGates.pool_kinds(gate_id).size()
	check(server.world_aliens.size() == 20 + arena_slots and server.map_rosters.size() == 4 + GalaxyGates.ORDER.size(), "Four bounded maps contain five alien slots each, plus the dormant gate arena pools")
	var gates := 0
	for map: int in SectorMaps.GATES:
		for destination: int in SectorMaps.GATES[map]:
			gates += 1
			check(SectorMaps.GATES[destination].has(map), "Every gate has a reciprocal return gate")
			check(SectorMaps.GATES[map][destination].length() + SectorMaps.PROTECTION_RADIUS < Sector.MAP_RADIUS, "Gate protection remains inside safe space")
	check(gates == 8 and not SectorMaps.GATES[0].has(2) and not SectorMaps.GATES[0].has(3), "Approved topology contains exactly eight gates")
	for enemy: Alien in server.world_aliens.values():
		if GalaxyGates.is_arena(enemy.map_id):
			check(not enemy.alive, "Gate arena aliens stay dormant without a run")
			continue
		check(server.alien_home_clear(enemy.home_position, enemy), "Alien homes avoid gates, station and colliders")
		check(not CargoResources.roll(enemy.kind).is_empty(), "Every alien type has resource loot")
	for property: String in ["hull", "shield", "damage", "reward"]:
		check(Alien.TYPES["Marauder"][property] > Alien.TYPES["Raider"][property] and Alien.TYPES["Ravager"][property] > Alien.TYPES["Warden"][property], "All new-map encounters increase %s between tiers" % property)
	for index in range(2):
		clients[index].client_only = true
		clients[index].session.credential_id = "pilot%d" % index
		clients[index].session.credential_token = test_token(index)
		clients[index].session.join("127.0.0.1", test_port(24683))
		# Authenticate in order so the second pilot occupies the outer berth.
		await wait_until(func(): return server.session.ships.size() == index + 1 and clients[index].session.active)
	await wait_until(func(): return server.session.ships.size() == 2 and first.session.active and second.session.active)
	check(server.session.ships.size() == 2, "Two authenticated pilots connect")
	if server.session.ships.size() != 2:
		await finish()
		return
	await replicate(server)
	first.session.launch()
	await wait_until(func(): return not first.preflight)
	# Headless clients normally skip the launch shot. Exercise the same
	# camera while the second pilot's real spawn arrives over ENet.
	if DisplayServer.get_name() == "headless":
		BayDeparture.play(first)
	var departure := first.departure
	var other_id := second.multiplayer.get_unique_id()
	var joining := server.session.ships[other_id]
	joining.set_ship_model("phoenix")
	second.session.launch()
	check(await wait_until(func(): return not second.preflight and first.session.ships.has(other_id)), "The first pilot sees the second pilot launch")
	await process_frame
	check(is_instance_valid(departure) and first.departure == departure and departure.current and not first.hud.visible, "A remote pilot launching leaves the local departure camera in control")
	if is_instance_valid(first.departure):
		departure.set_process(false)
		await replicate(server)
		var outside := first.session.ships[other_id]
		departure.elapsed = BayDeparture.CUT + 0.3
		departure.frame(0.0)
		check(outside.ship_model == "phoenix" and outside.model == departure.escort_model and outside.model.visible,
			"The first public snapshot replaces the launch placeholder with the equipped hull")
		check(outside.model.global_position.distance_to(outside.global_position) > 5.0 and outside.global_position.is_equal_approx(joining.position),
			"Only the joining model travels through the cinematic")
		first.departure.finish()
		var idle := not outside.exhaust.plumes.is_empty()
		for plume in outside.exhaust.plumes:
			var power: Variant = plume.get_instance_shader_parameter("throttle")
			idle = idle and power is float and is_equal_approx(power, ShipExhaust.IDLE_THROTTLE)
		check(outside.model.position.is_zero_approx() and outside.exhaust.is_processing()
			and idle,
			"Skipping during the bank restores the remote model and its rendered idle throttle immediately")
	# Inspect the same launch from the other berth. The earlier pilot
	# should be moving above the second without displacing either body.
	if DisplayServer.get_name() == "headless":
		BayDeparture.play(second)
	var preceding := second.session.ships[first.multiplayer.get_unique_id()]
	var berth := preceding.global_transform
	if is_instance_valid(second.departure):
		var shot := second.departure
		shot.elapsed = BayDeparture.CUT + 0.15
		shot.frame(0.0)
		check(shot.escort == preceding and preceding.model.visible and preceding.model.global_position.y > shot.hull.global_position.y,
			"The second pilot sees the prior launch climb above the sill")
		check(preceding.global_transform.is_equal_approx(berth), "The lead pilot stays at the replicated berth")
		var clear := true
		for i in 61:
			shot.elapsed = lerpf(BayDeparture.CUT, BayDeparture.DURATION, i / 60.0)
			shot.frame(0.0)
			var lead := preceding.model.global_position
			var own := shot.hull.global_position
			var separation := shot.unproject_position(own).distance_to(shot.unproject_position(lead))
			if lead.distance_to(own) < 5.9 or separation < shot.get_viewport().size.y * 0.16 or not shot.is_position_in_frustum(lead):
				clear = false
		check(clear, "The preceding pilot stays framed and clear of the second ship through the bank")
		shot.finish()
		check(preceding.model.position.is_zero_approx() and preceding.exhaust.is_processing(),
			"Skipping in the second seat immediately releases the lead")
		BayDeparture.play(second)
		var interrupted := second.departure
		interrupted.join_launch(preceding, true)
		interrupted.elapsed = 2.07
		interrupted.frame(0.0)
		var seen := interrupted.global_transform.affine_inverse() * preceding.model.global_transform
		var eye := interrupted.global_position
		interrupted.finish(true)
		var live := second.player.camera
		var resumed := live.global_transform.affine_inverse() * preceding.model.global_transform
		check(second.departure == null and live.current and second.hud.visible
			and preceding.exhaust.is_processing() and preceding.global_transform.is_equal_approx(berth),
			"Skipping releases steering and the neighbor's drive without moving its body")
		check(resumed.origin.distance_to(seen.origin) < 0.001 and resumed.basis.is_equal_approx(seen.basis),
			"The neighbor keeps its full view-space pose on the first playable frame")
		check(eye.distance_to(live.global_position) < 0.01, "The nearby pier stays registered on skip")
		var glide := preceding.model.get_parent() as BayDeparture.EscortReturn
		check(glide != null, "The lead has its own visual path back to formation")
		if glide != null:
			var last := preceding.model.global_position
			var largest := 0.0
			var start_gap := last.distance_to(second.player.model.global_position)
			var spacing_held := true
			for step in 40:
				if glide.is_queued_for_deletion():
					break
				second.player.settle_launch_eye(1.0 / 60.0)
				glide._process(1.0 / 60.0)
				largest = maxf(largest, last.distance_to(preceding.model.global_position))
				last = preceding.model.global_position
				var gap := last.distance_to(second.player.model.global_position)
				if gap < minf(start_gap, 6.0) - 0.01 or gap > maxf(start_gap, 6.0) + 0.01:
					spacing_held = false
			check(spacing_held, "The formation turns together without stretching then reversing across the pier")
			check(largest < 1.0 and preceding.model.get_parent() == preceding
				and preceding.model.position.is_zero_approx() and preceding.global_transform.is_equal_approx(berth),
				"The wing settles continuously onto the replicated pose")
	else:
		check(false, "The second pilot has a departure")
	joining.set_ship_model("liberator")
	check(first.player.camera.current and first.hud.visible, "The local chase view resumes after departure")
	await replicate(server)
	var id := first.multiplayer.get_unique_id()
	var ship := server.session.ships[id]
	var combat := server.session.combat
	for map: int in SectorMaps.GATES:
		ship.map_id = map
		for destination: int in SectorMaps.GATES[map]:
			for direction: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.FORWARD]:
				ship.position = SectorMaps.gate_position(map, destination) + direction * 75.0
				check(SectorMaps.protected(ship), "Every gate protects pilots at its 75 m boundary in full 3D")
				ship.position += direction * 0.1
				check(not SectorMaps.protected(ship), "Gate protection ends immediately beyond 75 m")
	ship.map_id = 0
	ship.position = Sector.STATION_POSITION + Vector3.UP * 120.0
	check(SectorMaps.protected(ship), "Home station retains main's 120 m protection radius")
	ship.position.y += 0.1
	check(not SectorMaps.protected(ship), "Station protection ends immediately beyond 120 m")
	ship.position = Sector.SPAWN_POSITION
	ship.set_meta("docked", true)
	check(not server.session.jump(id, 0, 1).is_empty(), "Docked pilots cannot request travel")
	ship.set_meta("docked", false)
	ship.alive = false
	check(not server.session.jump(id, 0, 1).is_empty(), "Dead pilots cannot request travel")
	ship.alive = true
	check(not server.session.jump(id, 0, 2).is_empty(), "Authority rejects a nonexistent direct M1-M3 gate")
	check(not server.session.jump(id, 0, 1).is_empty(), "Authority rejects distant jump requests")
	ship.hull -= 123
	ship.shield -= 456
	ship.energy = 63
	var resources := {"promerium": 7}
	combat.cargo_holds[id]["starter"] = resources.duplicate()
	var ammo := ship.ammo.duplicate()
	var hull := ship.hull
	var shield := ship.shield
	var old_visit := first.player.map_visit
	var old_alien := combat.pack_alien(server.alien)
	await travel(server, first, 1)
	check(ship.hull == hull and ship.shield == shield and ship.energy == 63 and ship.ammo == ammo and combat.cargo_holds[id]["starter"] == resources, "Jump preserves health, boost, ammunition and cargo")
	check(not server.session.jump(id, combat.records[id]["life"], 0).is_empty(), "Authority enforces jump cooldown")
	check(not first.repair_blocker().is_empty(), "Station services are unavailable on M2")
	check(not first.session.ships[other_id].visible and not second.session.ships[id].visible, "Pilots on different maps are hidden")
	first.session.snapshot({}, old_alien, 999999, old_visit)
	first.session.combat.loot_changed(999, {"map": 0, "position": Vector3.ZERO, "resources": {"prometium": 1}}, old_visit)
	var effect_count := first.get_child_count()
	first.session.combat.show_laser(first.player.position, first.player.position + Vector3.FORWARD * 50, true, "x1", old_visit)
	first.session.combat.show_explosion(first.player.position, 10, old_visit)
	first.session.combat.ammo_snapshot(PackedInt32Array(), 999999, {}, old_visit)
	check(first.get_child_count() == effect_count and first.player.ammo == ammo, "Delayed effects and owner ammunition cannot enter the new visit")
	check(first.world_aliens[0].snapshot_goal.is_empty() and not first.loot.drops.has(999), "Delayed world snapshots and loot from a prior visit are discarded")
	first.session.send_command(Vector3.ONE, Vector3.ZERO, false, true, 0, 0, 0)
	await settle(0.06) # The server drops this packet silently, so there is no reply to wait for.
	check(not server.session.commands.has(id), "Prior-flight movement and fire cannot cross the gate")
	var enemy: Alien = server.map_rosters[1][100]
	var home := enemy.home_position
	enemy.position = ship.position + Vector3(0, 0, -100)
	enemy.home_position = enemy.position
	check(ship.firing_blocker(enemy) == "STATION PROTECTION" and enemy.firing_blocker(ship) == "STATION PROTECTION" and ship.rockets.target_blocker(enemy, "r-310") == "STATION PROTECTION", "Gate protection blocks lasers and rockets in both directions")
	var protected_health := enemy.hull + enemy.shield
	enemy.take_damage(1000, ship)
	check(enemy.hull + enemy.shield == protected_health and combat.choose_target(enemy) == null, "Protected pilots cannot damage or aggro aliens")
	enemy.position = home
	enemy.home_position = home
	var same_position := enemy.position
	var other := server.session.ships[other_id]
	other.position = same_position + Vector3(0, 0, 10)
	check(combat.choose_target(enemy) == null, "Map membership prevents aggro even with overlapping coordinates")
	var health := enemy.hull + enemy.shield
	enemy.take_damage(10000, other)
	check(enemy.hull + enemy.shield == health, "Cross-map direct damage is rejected")
	other.position = Sector.SPAWN_POSITION
	ship.position = enemy.position + Vector3(0, 0, 50)
	ship.rotation = Vector3.ZERO
	await physics_frame
	await replicate(server)
	first.select_target(first.aliens[100])
	await fire_at(first, first.aliens[100])
	combat.tick(0.01)
	check(enemy.shield < enemy.max_shield and enemy.contributors == [id], "New-map aliens receive authorized laser fire")
	enemy.take_damage(enemy.hull + enemy.shield + 1, ship)
	await replicate(server)
	check(combat.records[id]["credits"] == Alien.TYPES["Skirmisher"]["reward"] and first.loot.drops.size() == 1 and second.loot.drops.is_empty(), "New alien rewards and loot remain in their map")
	var other_hold: Dictionary = combat.cargo_holds[other_id]["starter"].duplicate()
	other.position = server.loot.drops.values()[0]["position"]
	combat.collect_loot()
	check(combat.cargo_holds[other_id]["starter"] == other_hold, "Loot cannot be collected from another map at overlapping coordinates")
	other.position = Sector.SPAWN_POSITION
	await travel(server, second, 1)
	check(first.session.ships[other_id].visible and second.session.ships[id].visible, "Pilots become visible together on M2")
	var rocket_target: Alien = server.map_rosters[1][101]
	ship.position = rocket_target.position + Vector3(0, 0, 50)
	ship.rotation = Vector3.ZERO
	await physics_frame
	check(ship.rockets.fire_single(rocket_target).is_empty() and not ship.rockets.pending.is_empty(), "Authority launches a rocket before transfer")
	var rocket_health := rocket_target.hull + rocket_target.shield
	await travel(server, first, 2)
	ship.rockets.tick(1)
	check(ship.rockets.pending.is_empty() and rocket_target.hull + rocket_target.shield == rocket_health, "A rocket launched on M2 cannot hit after its owner jumps to M3")
	late.client_only = true
	late.session.credential_id = "pilot2"
	late.session.credential_token = test_token(2)
	late.session.join("127.0.0.1", test_port(24683))
	await wait_until(admitted.bind(late), 8.0, "late is admitted")
	await replicate(server)
	check(late.session.active and late.map_id == 0 and late.session.ships[id].map_id == 2 and not late.session.ships[id].visible, "Late join starts on M1 and knows off-map roster membership")
	for destination in [3, 2, 1, 3, 1, 0]:
		await travel(server, first, destination)
	check(first.loot.drops.is_empty(), "Returning home removes the previous map's loot presentation")
	var current_alien := first.alien.position
	first.session.snapshot({}, old_alien, 999999, old_visit)
	check(first.alien.position == current_alien, "Returning to M1 still rejects packets from the initial M1 visit")
	await travel(server, first, 1)
	await travel(server, first, 3)
	ship.take_damage(ship.max_hull + ship.max_shield + 1, null)
	combat.records[id]["respawn"] = 0.001
	combat.tick(0.01)
	await wait_until(func(): return first.map_id == 0 and first.player.alive)
	await replicate(server)
	check(first.map_id == 0 and ship.map_id == 0 and ship.alive and first.player.alive and ship.position == combat.records[id]["spawn"], "Death on M4 rescues the pilot to the home station")
	await travel(server, first, 1)
	await travel(server, first, 2)
	first.session.quit_to_menu()
	await wait_until(func(): return first.preflight and ship.get_meta("docked", false) and first.map_id == 0)
	await replicate(server)
	check(first.preflight and first.map_id == 0 and ship.map_id == 0 and ship.get_meta("docked", false), "Quit to station from another map returns home")
	first.session.launch()
	await wait_until(func(): return not first.preflight)
	await replicate(server)
	check(first.map_id == 0 and not first.preflight and not ship.get_meta("docked", false), "Relaunch starts on home map")
	for viewer in clients:
		viewer.session.disconnect_session("Map validation complete")
	await wait_until(func(): return server.session.ships.is_empty())
	server.session.disconnect_session("Validation complete")
	await finish()


func fire_at(client: Sector, enemy: Alien) -> void:
	var fire := intent(true, int(client.player.get_meta("life", 0)), enemy.life, enemy.alien_id)
	check(await deliver_intents(authority_for(client), [client], [fire], "fire at alien %d" % enemy.alien_id), "Server receives the fire intent")
