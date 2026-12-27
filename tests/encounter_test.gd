extends SceneTree
## Headless integration checks against the actual encounter and physics world.
const TestProfile := preload("res://tests/test_profile.gd")

var sector: Sector
var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func sync_physics() -> void:
	await physics_frame
	await process_frame


func tap_key(code: Key, physical: bool = true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code if physical else KEY_NONE
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame


func flight_response_time(player: Pilot, initial: Vector3, command: Vector3, boost: bool, step: float) -> float:
	player.position = Vector3(0, 2000, 0)
	player.rotation = Vector3.ZERO
	player.velocity = initial
	player.energy = 100.0
	var acceleration_preserved := true
	for frame in range(int(5.0 / step)):
		var before := player.velocity.length()
		player.fly_command(step, command, boost)
		acceleration_preserved = acceleration_preserved and player.velocity.length() <= before + 40.0 * step + 0.001
		# Direction changes clear the old momentum without requiring the ship
		# to regain cruise speed; recovery uses the original acceleration.
		var settled := player.velocity.is_zero_approx() if command.is_zero_approx() else player.velocity.dot(initial.normalized()) <= initial.length() * 0.05
		if settled:
			check(acceleration_preserved, "Braking, turns and reversals never increase speed faster than original acceleration")
			return (frame + 1) * step
	check(false, "Flight response settles within five seconds")
	return 5.0


func check_speed_inertia(player: Pilot) -> void:
	var original_speed := player.cruise_speed
	var original_boost := player.boost_speed
	var original_position := player.position
	# Speed gain retains the original acceleration; assistance only reduces
	# braking and old-direction momentum, even beyond current roster speeds.
	for step: float in [1.0 / 60.0, 1.0 / 120.0]:
		var previous: Array[float] = []
		for speed: float in [41.0, 81.0, 161.0, 321.0, 641.0]:
			player.cruise_speed = speed
			player.boost_speed = speed + ShipCatalog.BOOST_BONUS
			for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
				for boost: bool in [false, true]:
					player.position = Vector3(0, 2000, 0)
					player.rotation = Vector3.ZERO
					player.velocity = Vector3.ZERO
					player.energy = 100.0
					for frame in range(int(round(0.1 / step))):
						player.fly_command(step, direction, boost)
					check(is_equal_approx(player.velocity.length(), 4.0), "Launch and boost retain original acceleration on every axis at %.0f m/s" % speed)
					player.velocity = direction * (speed * 0.5)
					player.fly_command(step, direction, boost)
					check(absf(player.velocity.length() - speed * 0.5 - 40.0 * step) < 0.001, "Gaining speed retains original acceleration at %.0f m/s" % speed)
			var times: Array[float] = [
				flight_response_time(player, Vector3.FORWARD * speed, Vector3.ZERO, false, step),
				flight_response_time(player, Vector3.FORWARD * speed, Vector3.BACK, false, step),
				flight_response_time(player, Vector3.RIGHT * speed, Vector3.FORWARD, false, step),
				flight_response_time(player, Vector3.FORWARD * player.boost_speed, Vector3.ZERO, false, step),
			]
			if speed == 41.0:
				check(absf(times[0] - 41.0 / 60.0) <= step, "Starter braking retains its original response")
			else:
				for index in range(times.size()):
					check(times[index] <= previous[index] + step, "Faster ships do not worsen response %d at %.0f m/s" % [index, speed])
			if speed >= 321.0:
				check(times[0] < 0.23 and times[2] < 0.7, "High-speed braking and redirection retain a short drift")
			previous = times
		player.cruise_speed = 33.0
		player.velocity = Vector3.ZERO
		player.fly_command(0.1, Vector3.UP, false)
		check(is_equal_approx(player.velocity.y, 4.0), "Slower hulls retain their original thrust")
	player.cruise_speed = original_speed
	player.boost_speed = original_boost
	player.position = original_position
	player.velocity = Vector3.ZERO
	player.energy = 100.0


func check_alien_recovery(player: Pilot) -> void:
	var original_position := player.position
	var enemy := Alien.new()
	enemy.kind = "Heavy"
	enemy.render_enabled = false
	enemy.position = Vector3(300, 300, 300)
	enemy.home_position = enemy.position
	sector.add_child(enemy)
	enemy.laser_damage = 0.0
	var pilot := Pilot.new()
	pilot.render_enabled = false
	pilot.max_hull = 30000.0
	pilot.max_shield = enemy.max_shield
	sector.add_child(pilot)
	# Deplete both shields, then compare the actual shared regeneration rules.
	player.position = enemy.position + Vector3(0, 0, 90)
	enemy.take_damage(7500.0, player)
	pilot.take_damage(pilot.max_shield / pilot.shield_absorption, enemy)
	var damaged_hull := enemy.hull
	enemy.shot_cooldown = 0.5
	player.position = Sector.STATION_POSITION
	enemy.check_retreat(null)
	check(enemy.returning and enemy.hull == damaged_hull and enemy.shield == 0.0, "Losing the attacker starts retreat without restoring hull or shields")
	check(enemy.time_since_hit == 0.0 and enemy.shot_cooldown == 0.5, "Retreat preserves the last-hit delay and weapon cooldown")
	enemy.tick_combat(5.0)
	pilot.tick_combat(5.0)
	check(enemy.shield == 0.0 and pilot.shield == 0.0, "Alien and pilot shields both wait after damage")
	enemy.fly(0.01, null, Sector.STATION_POSITION)
	check(enemy.available() and enemy.hull == damaged_hull and enemy.shield == 0.0, "Arriving home early does not refill either health pool")
	enemy.tick_combat(1.0)
	pilot.tick_combat(1.0)
	check(is_equal_approx(enemy.shield, pilot.shield) and is_equal_approx(enemy.shield, enemy.max_shield / 12.0), "Alien shields recover at the pilot rate after the same six-second delay")
	enemy.tick_combat(Alien.HULL_RESET_DELAY - 6.0 - 0.01)
	check(enemy.hull == damaged_hull, "Hull damage persists until the full disengagement delay")
	# Acquisition without another hit must also cancel the pending hull reset.
	player.position = enemy.position + Vector3(0, 0, 90)
	enemy.fly(0.01, player, Sector.STATION_POSITION)
	enemy.tick_combat(Alien.HULL_RESET_DELAY + 1.0)
	check(enemy.engaged and enemy.hull == damaged_hull, "Re-engagement without a hit prevents hull recovery during a long fight")
	player.position = Sector.STATION_POSITION
	enemy.check_retreat(null)
	enemy.tick_combat(Alien.HULL_RESET_DELAY - 0.01)
	check(enemy.hull == damaged_hull, "A second disengagement requires a new full recovery delay")
	# Even at the hull-reset boundary, shield charge is never refilled by it.
	enemy.shield = 0.0
	enemy.time_since_hit = 0.0
	enemy.tick_combat(0.01)
	check(enemy.hull == enemy.max_hull and enemy.shield == 0.0, "Delayed hull reset leaves shield recovery independent")
	enemy.position = enemy.home_position
	enemy.fly(0.01, null, Sector.STATION_POSITION)
	player.position = enemy.position + Vector3(0, 0, 90)
	enemy.take_damage(100.0, player)
	damaged_hull = enemy.hull
	enemy.tick_combat(Alien.HULL_RESET_DELAY + 1.0)
	check(enemy.hull == damaged_hull and enemy.recovery_time == 0.0, "A new hit restarts recovery and keeps damage through combat")
	enemy.engaged = false
	enemy.simulation_authority = false
	enemy.shield = 0.0
	enemy.tick_combat(Alien.HULL_RESET_DELAY + 1.0)
	check(enemy.hull == damaged_hull and enemy.shield == 0.0, "Client replicas cannot recover hull or shields locally")
	enemy.simulation_authority = true
	enemy.take_damage(enemy.max_hull + enemy.max_shield + 1.0, player)
	enemy.tick_combat(Alien.HULL_RESET_DELAY + 1.0)
	check(not enemy.alive and enemy.hull == 0.0, "Recovery cannot revive a destroyed alien")
	enemy.reset_encounter()
	check(enemy.alive and enemy.hull == enemy.max_hull and enemy.shield == enemy.max_shield and enemy.recovery_time == 0.0, "Respawn still starts with full health and a fresh recovery timer")
	enemy.queue_free()
	pilot.queue_free()
	player.position = original_position


func check_orchard_defenders() -> void:
	var pilot := Pilot.new()
	pilot.render_enabled = false
	pilot.map_id = SectorMaps.LAST_LIGHT
	pilot.max_hull = 356000.0
	root.add_child(pilot)
	var home := SectorMaps.origin(pilot.map_id) + Vector3.UP * 5000.0
	pilot.position = home + Vector3.FORWARD * 240.0
	var last_reward := 0
	for kind: String in ["Needle", "Grafter", "Custodian"]:
		var enemy := Alien.new()
		enemy.render_enabled = false
		enemy.map_id = pilot.map_id
		enemy.kind = kind
		enemy.home_position = home
		enemy.position = home
		root.add_child(enemy)
		pilot.reset_health()
		check(enemy.laser_range < pilot.laser_range and enemy.tuning()["detection"] > enemy.laser_range,
			kind + " detects first but can be out-ranged")
		check(enemy.tuning()["reward"] > last_reward and CargoResources.roll(kind).get("seprom", 0) > 0,
			kind + " advances credit rewards and drops Violetite")
		last_reward = enemy.tuning()["reward"]
		enemy.fly(0.1, pilot, Vector3.ZERO)
		match kind:
			"Needle":
				var flank := enemy.velocity.x
				enemy.alien_id += 1
				enemy.velocity = Vector3.ZERO
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(flank * enemy.velocity.x < 0 and enemy.velocity.z < 0, "Needles close on opposite flanks")
			"Grafter":
				check(is_equal_approx(enemy.shot_cooldown, enemy.laser_interval), "Shielded Grafter fires at full rate")
				enemy.take_damage(enemy.max_shield * 1.25, pilot)
				enemy.tick_combat(enemy.laser_interval)
				enemy.fly(1.0, pilot, Vector3.ZERO)
				check(is_equal_approx(enemy.shot_cooldown, 2.0 * enemy.laser_interval)
					and is_equal_approx(enemy.velocity.length(), enemy.flight_speed(pilot) * 0.5),
					"Breaking Grafter armor halves its chase speed and fire rate")
			"Custodian":
				check(enemy.blooming and pilot.hull == pilot.max_hull, "Custodian opens before it fires")
				var combat := sector.session.combat
				var entry := SnapshotCodec.alien_entry(combat.pack_alien(enemy), 1)
				var packet := SnapshotCodec.encode_world(1, 0, 1, {SnapshotCodec.alien_key(entry): entry})[0]
				check(SnapshotCodec.decode_world(packet)["aliens"][enemy.alien_id]["blooming"],
					"The warning survives a server snapshot")
				enemy.tick_combat(Alien.Tactics.CUSTODIAN_WARNING - 0.1)
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(pilot.hull == pilot.max_hull, "No damage during the two-second warning")
				pilot.position = home + Vector3.FORWARD * 285.0
				enemy.tick_combat(0.2)
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(not enemy.blooming and pilot.hull == pilot.max_hull, "Escaping reach interrupts the volley")
				pilot.position = home + Vector3.FORWARD * 240.0
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(enemy.blooming and enemy.shot_cooldown == Alien.Tactics.CUSTODIAN_WARNING, "Re-entry gives a fresh warning")
				for shot in 3:
					enemy.tick_combat(Alien.Tactics.CUSTODIAN_WARNING if shot == 0 else enemy.laser_interval)
					enemy.fly(0.1, pilot, Vector3.ZERO)
				check(not enemy.blooming and enemy.shot_cooldown == Alien.Tactics.CUSTODIAN_RELOAD and
					pilot.hull + pilot.shield == pilot.max_hull + pilot.max_shield - 3.0 * enemy.laser_damage,
					"Three shots leave a fitted solo pilot alive and force a reload")
				enemy.tick_combat(Alien.Tactics.CUSTODIAN_RELOAD)
				enemy.fly(0.1, pilot, Vector3.ZERO)
				var rock := Node3D.new()
				root.add_child(rock)
				SectorVisuals.add_box_collider(rock, home + Vector3.FORWARD * 120.0, Vector3.ONE * 12.0)
				await sync_physics()
				var remaining := pilot.hull
				enemy.tick_combat(Alien.Tactics.CUSTODIAN_WARNING)
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(not enemy.blooming and pilot.hull == remaining, "Taking cover cancels the charged shot")
				rock.free()
				await sync_physics()
				enemy.fly(0.1, pilot, Vector3.ZERO)
				check(enemy.blooming and pilot.hull == remaining, "Leaving cover cannot trigger an instant shot")
				enemy.reset_encounter()
				check(not enemy.blooming and enemy.shot_cooldown == 0.0, "A new encounter discards the old burst")
		enemy.free()
	pilot.free()


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var player := sector.player
	var alien := sector.alien
	# Put the Scout under the cursor so this input check is independent of OS mouse position.
	# Headless runs report the exact corner, where rounding can leave the Scout off screen.
	var view := root.get_visible_rect().grow(-1.0)
	var cursor := root.get_mouse_position().clamp(view.position, view.end)
	sector.aliens[1].position = player.camera.project_position(cursor, 100.0)
	await tap_key(KEY_TAB)
	check(sector.target == sector.aliens[1], "Tab input selects the Scout nearest the cursor")
	sector.aliens[1].position = sector.aliens[1].home_position
	await tap_key(KEY_SPACE)
	check(sector.auto_fire, "Space input toggles laser fire")
	await tap_key(KEY_F3)
	check(sector.show_performance, "F3 input toggles performance overlay")
	await tap_key(KEY_F3, false)
	check(not sector.show_performance, "Logical-only keyboard input is supported")
	await tap_key(KEY_ESCAPE)
	check(sector.paused, "Escape input pauses the game")
	await tap_key(KEY_ESCAPE)
	check(not sector.paused, "Escape input resumes the game")
	sector.select_target(null)

	# Damage splits by absorption; depleted shield share spills into the hull.
	player.take_damage(2500.0, alien)
	check(is_equal_approx(player.shield, 0.0), "Shield absorbs its 40% share")
	check(is_equal_approx(player.hull, player.max_hull - 1500.0), "The remaining 60% damages hull")
	player.tick_combat(5.0)
	check(is_zero_approx(player.shield), "Shields wait before regenerating")
	player.tick_combat(1.0)
	check(player.shield > 0.0, "Shields regenerate after the combat delay")
	player.reset_health()
	check_alien_recovery(player)
	await check_orchard_defenders()

	# Services include the boundary in every axis and stop immediately beyond it.
	player.velocity = Vector3.ZERO
	player.time_since_hit = 10.0
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		player.position = Sector.STATION_POSITION + axis * 120.0
		check(sector.repair_blocker().is_empty(), "Station services reach the doubled 120 m boundary in 3D")
		player.position = Sector.STATION_POSITION + axis * 120.1
		check(sector.repair_blocker() == "Move within 120 m of Outpost 01 to repair.", "Outside service range reports the current radius")
		player.position = Sector.STATION_POSITION + axis * 120.0
		alien.position = player.position + Vector3(0, 0, -50)
		alien.home_position = alien.position
		check(player.firing_blocker(alien) == "STATION PROTECTION", "Pilot lasers are blocked at the shared protection boundary")
		check(alien.firing_blocker(player) == "STATION PROTECTION", "Alien lasers cannot hit a pilot at the protection boundary")
		check(player.rockets.target_blocker(alien, "r-310") == "STATION PROTECTION", "Rockets share the shared protection boundary")
		var health := alien.hull + alien.shield
		alien.take_damage(1.0, player)
		check(alien.hull + alien.shield == health, "Protected pilots cannot bypass weapon validation with direct damage")
		player.position = Sector.STATION_POSITION + axis * 120.1
		check(player.firing_blocker(alien) != "STATION PROTECTION", "Pilot lasers become eligible immediately outside protection")
		check(alien.firing_blocker(player) != "STATION PROTECTION", "Alien lasers become eligible immediately outside protection")
		check(player.rockets.target_blocker(alien, "r-310").is_empty(), "Rockets become eligible immediately outside protection")

	# A shot needs range, aim, line of sight, and an available cooldown.
	player.position = Vector3(0, 200, 0)
	player.rotation = Vector3.ZERO
	alien.position = Vector3(0, 200, -100)
	alien.home_position = alien.position
	await sync_physics()
	check(player.try_fire(alien), "Valid target can be fired on")
	var after_first_shot := alien.shield
	check(not player.try_fire(alien), "Cooldown prevents an immediate second shot")
	check(is_equal_approx(alien.shield, after_first_shot), "Blocked shot does not apply damage")
	player.tick_combat(1.0)
	alien.position.z = -450
	await sync_physics()
	check(not player.try_fire(alien), "Out-of-range target cannot be hit")
	alien.position.z = 100
	await sync_physics()
	check(not player.try_fire(alien), "Target behind ship cannot be hit")
	alien.position.z = -100
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 20, 4)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 200, -50)
	sector.add_child(wall)
	await sync_physics()
	check(not player.try_fire(alien), "An obstacle blocks laser damage")
	wall.queue_free()
	await sync_physics()
	check(player.try_fire(alien), "Removing an obstacle restores line of sight")

	# Weapons outrange detection: hits from beyond it stick and draw the alien in.
	# The offline sector passes no pilot beyond detection, as fly() receives here.
	var scout: Alien = sector.aliens[1]
	var scout_home := scout.home_position
	player.tick_combat(1.0)
	alien.position = Vector3(0, 200, 400) # Clear the line of fire.
	scout.position = Vector3(0, 200, -280)
	scout.home_position = scout.position
	await sync_physics()
	var scout_life := scout.life
	check(player.try_fire(scout), "Lasers reach a Scout at 280 m, beyond its detection range")
	var scout_health := scout.hull + scout.shield
	for step in range(120):
		scout.fly(1.0 / 60.0, null, Sector.STATION_POSITION)
	check(scout.life == scout_life and scout.hull + scout.shield == scout_health and scout_health < scout.max_hull + scout.max_shield, "Laser damage from beyond detection range sticks")
	check(scout.engaged and scout.position.distance_to(player.position) < 280.0, "The Scout engages its out-of-detection attacker")
	scout.position = scout_home
	scout.home_position = scout_home
	scout.reset_encounter()
	alien.position = Vector3(0, 200, -325)
	alien.home_position = alien.position
	alien.reset_encounter()
	var alien_life := alien.life
	player.ammo["plt-2021"] = 1
	player.rockets.select("plt-2021")
	for seed_candidate in range(1000):
		player.rockets.rng.seed = seed_candidate
		if player.rockets.rng.randf() < float(Ammunition.ROCKETS["plt-2021"]["accuracy"]):
			player.rockets.rng.seed = seed_candidate
			break
	check(player.rockets.fire_single(alien).is_empty(), "A 335 m rocket fires at an alien 325 m away")
	for step in range(180):
		player.rockets.tick(1.0 / 60.0)
		alien.fly(1.0 / 60.0, null, Sector.STATION_POSITION)
	check(player.rockets.pending.is_empty() and alien.life == alien_life and alien.hull + alien.shield < alien.max_hull + alien.max_shield, "Rocket damage from beyond detection range sticks")
	alien.position = Vector3(0, 200, -100)
	alien.home_position = alien.position
	alien.reset_encounter()
	player.reset_health()

	# Death is one transition: repeated hits never award repeated rewards.
	sector.select_target(alien)
	sector.auto_fire = true
	alien.take_damage(alien.max_hull + alien.max_shield + 1.0, player)
	alien.take_damage(alien.max_hull + alien.max_shield + 1.0, player)
	check(sector.credits == int(alien.tuning()["reward"]), "One kill awards exactly one reward")
	check(sector.kills == 1 and not alien.alive, "Alien destruction updates the encounter")
	check(sector.target == null and not sector.auto_fire, "Destroyed target clears lock and autofire")
	check(alien.respawn > 0.0, "A replacement alien is scheduled")

	# Repair must require a safe, slow station approach, and allow recovery at zero credits.
	player.take_damage(100.0, alien)
	player.time_since_hit = 10.0
	check(not sector.request_repair(), "Repairs are rejected away from the station")
	player.position = Sector.SPAWN_POSITION
	player.velocity = Vector3(20, 0, 0)
	check(not sector.request_repair(), "Repairs require slowing down")
	player.velocity = Vector3.ZERO
	player.time_since_hit = 0.0
	check(not sector.request_repair(), "Recent damage prevents instant repairs")
	player.time_since_hit = 6.0
	var expected_cost := sector.repair_cost()
	check(expected_cost > 0, "Hull damage has a repair cost")
	check(sector.request_repair(), "Docking repairs succeed")
	check(sector.credits == int(alien.tuning()["reward"]) - expected_cost, "Repair cost is deducted once")
	check(player.hull == player.max_hull and player.shield == player.max_shield, "Repair restores hull and shields")
	check(sector.objective_stage == 4, "Hunt and repair complete the first encounter")
	sector.credits = 0
	player.take_damage(100.0, alien)
	player.time_since_hit = 6.0
	check(sector.request_repair() and sector.credits == 0, "A broke player can recover without negative credits")

	# Destruction and rescue preserve remaining credits and reset motion and target state.
	sector.credits = 25
	player.take_damage(player.max_hull + player.max_shield + 1.0, alien)
	player.take_damage(player.max_hull + player.max_shield + 1.0, alien)
	check(sector.credits == 15, "Rescue fee is charged once")
	check(not player.alive and sector.player_respawn > 0.0, "Destruction schedules rescue")
	sector._physics_process(3.1)
	check(player.alive and player.position.is_equal_approx(Sector.SPAWN_POSITION), "Rescue respawns at station")
	check(player.velocity.is_zero_approx() and player.hull == player.max_hull, "Rescue resets health and velocity")
	check(not alien.alive and alien.respawn > 0.0, "Rescue leaves the alien respawn independent")

	# Verify input wiring, braking, pause, and boost through actual movement.
	var start := player.position
	Input.action_press("forward")
	for frame in range(30):
		player.fly(1.0 / 60.0)
		await sync_physics()
	Input.action_release("forward")
	check(player.position.z < start.z - 1.0, "W moves forward along the ship axis")
	for frame in range(50):
		player.fly(1.0 / 60.0)
	check(player.velocity.is_zero_approx(), "Releasing movement brakes the ship")
	# Acceleration, momentum, and assisted braking apply equally on every flight axis.
	player.position = Vector3(0, 200, 0)
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		player.velocity = Vector3.ZERO
		player.fly_command(0.1, direction, false)
		check(player.velocity.dot(direction) > 0.0 and player.velocity.length() < player.cruise_speed * 0.25, "Movement starts promptly without jumping to cruise speed")
		for frame in range(60):
			player.fly_command(1.0 / 60.0, direction, false)
		check(is_equal_approx(player.velocity.length(), player.cruise_speed), "Sustained input reaches cruise speed on every axis")
		player.fly_command(0.1, Vector3.ZERO, false)
		check(player.velocity.dot(direction) > 0.0 and player.velocity.length() < player.cruise_speed, "Release preserves a short braking drift")
		for frame in range(36):
			player.fly_command(1.0 / 60.0, Vector3.ZERO, false)
		check(player.velocity.is_zero_approx(), "Assisted braking settles at rest")
	player.velocity = Vector3.FORWARD * player.cruise_speed
	player.fly_command(0.1, Vector3.BACK, false)
	check(player.velocity.z < 0.0, "Reversing cannot instantly flip momentum")
	for frame in range(30):
		player.fly_command(1.0 / 60.0, Vector3.BACK, false)
	check(player.velocity.z > 0.0, "Counter-thrust starts reversing within 0.6 seconds at Liberator speed")
	player.velocity = Vector3.FORWARD * player.cruise_speed
	player.rotation.y = PI / 2.0
	player.fly_command(0.1, Vector3.FORWARD, false)
	check(player.velocity.z < -20.0 and player.velocity.x < 0.0, "Turning redirects thrust while retaining world-space momentum")
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	for frame in range(150):
		player.fly_command(1.0 / 60.0, Vector3.ONE, true)
	check(is_equal_approx(player.velocity.length(), player.boost_speed), "Diagonal boost respects the shared speed cap")
	player.fly_command(0.1, Vector3.ONE, false)
	check(player.velocity.length() > player.cruise_speed and player.velocity.length() < player.boost_speed, "Boost release eases back toward cruise speed")
	player.velocity = Vector3.ZERO
	Input.action_press("move_up")
	Input.action_press("boost")
	player.fly(0.1)
	Input.action_release("boost")
	Input.action_release("move_up")
	check(player.velocity.y > 0.0 and player.energy < 100.0, "Vertical movement and boost consume energy")
	check_speed_inertia(player)
	var mouse_button := InputEventMouseButton.new()
	mouse_button.button_index = MOUSE_BUTTON_RIGHT
	mouse_button.pressed = true
	player.handle_mouse(mouse_button)
	var mouse_motion := InputEventMouseMotion.new()
	mouse_motion.relative = Vector2(100, -50)
	mouse_motion.screen_relative = Vector2(100, -50)
	player.handle_mouse(mouse_motion)
	check(player.rotation.is_zero_approx(), "Mouse motion waits for flight simulation instead of snapping the ship")
	player.fly_command(1.0 / 60.0, Vector3.ZERO, false)
	check(player.rotation.y < 0.0 and player.rotation.x > 0.0, "Right-mouse steering changes yaw and pitch")
	check(absf(player.rotation.y) < 0.3, "The first steering frame preserves some turning inertia")
	for frame in range(59):
		player.fly_command(1.0 / 60.0, Vector3.ZERO, false)
	var first_rotation := player.rotation
	player.rotation = Vector3.ZERO
	mouse_motion.relative = Vector2(50, -25)
	player.handle_mouse(mouse_motion)
	for frame in range(30):
		player.fly_command(1.0 / 30.0, Vector3.ZERO, false)
	check(player.rotation.is_equal_approx(first_rotation), "Viewport scaling does not change mouse steering sensitivity")
	mouse_motion.relative = Vector2(0, -10000)
	mouse_motion.screen_relative = Vector2(0, -10000)
	player.handle_mouse(mouse_motion)
	for frame in range(60):
		player.fly_command(1.0 / 60.0, Vector3.ZERO, false)
	check(player.rotation.x <= 1.481, "Camera pitch stays within comfortable limits")
	player.handle_mouse(mouse_motion)
	sector.set_paused(true)
	check(not player.steering and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Pause releases mouse capture")
	check(player.pending_look.is_zero_approx(), "Pause clears queued steering")
	var paused_position := player.position
	sector._physics_process(1.0)
	check(player.position == paused_position, "Pause freezes simulation")
	sector.set_paused(false)

	print("Encounter checks: %d passed, %d failed" % [checks - failures, failures])
	sector.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
