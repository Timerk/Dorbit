extends "res://tests/network_test.gd"
## The offline AI wingman: spawned and labelled only in offline play when
## enabled, fights aliens near the player through the normal combat code,
## shares rewards only for aliens the player damaged, relaunches after
## destruction and never reaches the dedicated server or online sessions.

const STEP := 1.0 / 60.0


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
	sector.set_physics_process(false)
	return sector


func simulate(sector: Sector, seconds: float) -> void:
	for frame in range(int(seconds / STEP)):
		sector._physics_process(STEP)


## Parks every alien far away so only the one under test can engage.
func isolate_aliens(sector: Sector) -> void:
	var index := 0
	for enemy: Alien in sector.map_rosters[0].values():
		index += 1
		enemy.home_position = SectorMaps.origin(enemy.map_id) + Vector3(-900, 300, 600 - index * 150)
		enemy.position = enemy.home_position


func run() -> void:
	OfflineWingman.notice_shown = false
	var sector := make_offline("OfflineWingman")
	await settle()
	var wingman := sector.wingman
	check(wingman != null and is_instance_valid(wingman.ship), "Offline play creates the AI wingman")
	if wingman == null:
		finish()
		return
	check(sector.settings.offline_wingman, "The AI wingman is on by default")
	check(sector.player.camera.current and not wingman.ship.camera.current, "The player's camera stays in charge")
	check(wingman.ship.get_meta("bot", false) and "BOT" in OfflineWingman.LABEL and "AI" in OfflineWingman.LABEL, "The wingman's world label names it as an AI bot")
	check(sector.main_menu.wingman_toggle.visible and sector.main_menu.wingman_toggle.button_pressed and "MULTIPLAYER" in sector.main_menu.wingman_caption.text,
		"The offline overview offers the wingman and says the full game is multiplayer")
	check(sector.main_menu.start_caption.text == "SOLO ENCOUNTER + AI WINGMAN", "START names the AI wingman")
	sector.session.launch()
	check(not sector.preflight and not sector.paused, "Offline START launches")
	simulate(sector, STEP)
	check(wingman.notice_time > 0.0 and "multiplayer" in OfflineWingman.NOTICE and "bot" in OfflineWingman.NOTICE, "Its first launch shows the bot notice")
	var contact := {}
	for entry in sector.hud.navigation.contacts():
		if entry["key"] == "wingman":
			contact = entry
	check(contact.get("bot", false) and contact["name"] == OfflineWingman.RADAR_NAME and contact["color"] == OfflineWingman.COLOR, "Radar lists the wingman as an AI bot in its own colour")

	# Formation: away from the outpost's protection, beside a stationary player.
	isolate_aliens(sector)
	sector.player.position = Vector3(0, 0, -450)
	wingman.ship.position = Vector3(-120, 0, -380)
	simulate(sector, 8.0)
	var slot := WingmanBrain.wing_position(sector.player.position, sector.player.rotation.y, OfflineWingman.FORMATION)
	check(wingman.brain.leader == sector.player and wingman.ship.position.distance_to(slot) < 60.0, "The wingman flies into formation beside the player (%.0f m from its slot)" % wingman.ship.position.distance_to(slot))
	check(wingman.ship.is_visible_in_tree() and wingman.ship.collision_layer == 2, "The wingman is visible and solid in flight")

	# Regroup: held far behind while escorting, it rejoins the player's wing.
	wingman.ship.position = sector.player.position + Vector3(0, 0, 650)
	wingman.ship.velocity = Vector3.ZERO
	wingman.behind_time = OfflineWingman.REGROUP_SECONDS
	simulate(sector, STEP * 2)
	check(wingman.ship.position.distance_to(sector.player.position) < 150.0, "A wingman left far behind while escorting regroups at the player's wing")
	# A regroup slot inside the outpost is skipped for the next clear one.
	var outpost_player := sector.player.position
	sector.player.position = Vector3(-50, -20, 25)
	sector.player.rotation = Vector3.ZERO
	await physics_frame
	var blocked := WingmanBrain.wing_position(sector.player.position, 0.0, OfflineWingman.FORMATION)
	check(not wingman.slot_clear(blocked), "The formation slot beside this outpost position is blocked")
	wingman.ship.position = sector.player.position + Vector3(0, 0, 650)
	wingman.behind_time = OfflineWingman.REGROUP_SECONDS
	wingman.tick(STEP)
	check(wingman.ship.position.distance_to(sector.player.position) < 150.0 and not wingman.ship.position.is_equal_approx(blocked) and wingman.slot_clear(wingman.ship.position),
		"A blocked regroup lands at a clear slot instead of inside the outpost")
	sector.player.position = outpost_player
	wingman.join_player()

	# Combat: an alien near the player is attacked with the normal lasers.
	var enemy: Alien = sector.aliens.values()[0]
	enemy.home_position = sector.player.position + Vector3(0, 0, -200)
	enemy.position = enemy.home_position
	var credits := sector.credits
	var health := enemy.hull + enemy.shield
	var ammo: int = wingman.ship.ammo["x1"]
	simulate(sector, 2.0)
	check(wingman.brain.enemy == enemy, "The wingman targets the alien near the player")
	# Leash resets clear the attacker, so check while the first engagement lasts.
	check(enemy.last_attacker == wingman.ship, "The alien knows the wingman attacked it")
	simulate(sector, 4.0)
	check(enemy.hull + enemy.shield < health or not enemy.alive, "Wingman lasers damage the alien")
	check(wingman.ship.ammo["x1"] < ammo, "The wingman fires through the normal ammunition path")
	check(OfflineWingman.alien_target(enemy, sector.player, wingman.ship) != null, "Aliens can choose the wingman as a target")
	var away := (wingman.ship.position - sector.player.position).normalized()
	enemy.position = wingman.ship.position + (away if away.length() > 0.5 else Vector3.RIGHT) * 100.0
	check(OfflineWingman.alien_target(enemy, sector.player, wingman.ship) == wingman.ship, "Aliens attack the nearer of the player and the wingman (wingman alive %s, %.0f m from the outpost)" % [wingman.ship.alive, wingman.ship.position.distance_to(Sector.STATION_POSITION)])
	check(OfflineWingman.alien_target(enemy, sector.player, null) != wingman.ship, "Without the wingman aliens consider only the player")

	# Rewards: a solo bot kill pays nothing; with the player's damage it pays in full.
	enemy.returning = false
	enemy.home_position = enemy.position
	var drops := sector.loot.next_id
	enemy.take_damage(1.0e9, wingman.ship)
	check(not enemy.alive, "The wingman can finish an alien")
	check(sector.credits == credits and sector.kills == 0, "A kill by the wingman alone earns the player nothing")
	check(sector.loot.next_id == drops, "A kill by the wingman alone drops no loot")
	var second: Alien = sector.aliens.values()[1]
	second.home_position = sector.player.position + Vector3(60, 0, -150)
	second.position = second.home_position
	second.take_damage(10.0, sector.player)
	second.take_damage(1.0e9, wingman.ship)
	var reward: int = second.tuning()["reward"]
	check(sector.credits == credits + reward and sector.kills == 1, "A wingman kill of an alien the player damaged pays the player in full")
	check(sector.loot.next_id == drops + 1, "A wingman kill of an alien the player damaged drops loot")

	# Destruction and relaunch.
	isolate_aliens(sector)
	wingman.ship.take_damage(1.0e9, enemy)
	check(not wingman.ship.alive and not wingman.ship.visible, "Aliens can destroy the wingman")
	check(sector.player.alive and sector.player_respawn <= 0.0, "Losing the wingman does not cost the player a rescue")
	simulate(sector, OfflineWingman.RELAUNCH_DELAY - 1.0)
	check(not wingman.ship.alive, "The wingman waits before relaunching")
	simulate(sector, 1.5)
	check(wingman.ship.alive and wingman.ship.hull == wingman.ship.max_hull and wingman.ship.is_visible_in_tree(), "The wingman relaunches with full health")
	simulate(sector, 1.0)
	check(wingman.brain.leader == sector.player, "The relaunched wingman rejoins the player")

	# A player rescue leaves the wingman's own state alone.
	wingman.ship.take_damage(20000.0, enemy)
	var damaged_hull := wingman.ship.hull
	sector.player.take_damage(1.0e9, enemy)
	simulate(sector, 3.5)
	check(sector.player.alive and wingman.ship.alive and wingman.ship.hull < wingman.ship.max_hull and wingman.ship.hull <= damaged_hull + 1.0,
		"A player rescue does not repair or refill a surviving wingman")
	wingman.ship.take_damage(1.0e9, enemy)
	sector.player.take_damage(1.0e9, enemy)
	simulate(sector, 3.5)
	check(sector.player.alive and not wingman.ship.alive, "A player rescue does not cut the wingman's relaunch countdown short")
	simulate(sector, OfflineWingman.RELAUNCH_DELAY - 3.0)
	check(wingman.ship.alive, "The wingman still relaunches on its own timer")

	# Disabled: the main menu toggle hides it, keeps it out of combat and is saved.
	sector.session.quit_to_menu()
	check(sector.preflight and wingman.ship.position.is_equal_approx(OfflineWingman.PARKED), "Returning to the main menu parks the wingman at the outpost")
	sector.main_menu.wingman_toggle.button_pressed = false
	await settle()
	check(not sector.settings.offline_wingman and sector.main_menu.wingman_toggle.text == "AI WINGMAN: OFF" and sector.main_menu.start_caption.text == "SOLO ENCOUNTER", "The toggle turns the wingman off")
	var saved := GameSettings.new()
	saved.load_from()
	check(not saved.offline_wingman, "The offline settings remember the choice")
	sector.session.launch()
	var parked := wingman.ship.position
	simulate(sector, 2.0)
	check(not wingman.ship.visible and wingman.ship.collision_layer == 0 and wingman.ship.position == parked, "A disabled wingman is not shown and does not fly")
	check(not sector.hud.navigation.has_contact("wingman"), "A disabled wingman is not on the radar")
	check(OfflineWingman.alien_target(enemy, sector.player, null) != wingman.ship, "A disabled wingman is never an alien target")
	sector.session.quit_to_menu()
	sector.main_menu.set_wingman(true)
	saved.load_from()
	check(saved.offline_wingman, "Turning it back on is saved too")

	# Listen hosting with existing bot aggro and a player assist from offline play.
	sector.session.launch()
	var aggro: Alien = sector.map_rosters[0].values()[2]
	aggro.returning = false
	aggro.life = 0
	sector.player.position = Vector3(0, 0, -450)
	aggro.home_position = sector.player.position + Vector3(0, 0, -100)
	aggro.position = aggro.home_position
	aggro.take_damage(10.0, sector.player)
	aggro.last_attacker = wingman.ship
	check(wingman.player_assisted(aggro), "Offline player damage counts as an assist")
	check(host_session(sector, 24796) == OK, "The offline client can start a listen host")
	check(not wingman.enabled() and not wingman.ship.visible and wingman.ship.collision_layer == 0, "Starting a session takes the wingman out of play at once")
	var remembered := false
	for alien: Alien in sector.world_aliens.values():
		remembered = remembered or alien.last_attacker == wingman.ship
	check(not remembered, "No alien remembers the wingman as an attacker once a session starts")
	check(not wingman.player_assisted(aggro), "Offline assists lapse when a session starts")
	for frame in range(120):
		sector._physics_process(STEP)
	check(wingman.ship.alive and wingman.ship.hull == wingman.ship.max_hull, "Session aliens never attack the hidden wingman")
	sector.session.combat.destroyed(wingman.ship)
	check(sector.session.active, "Session death handling ignores ships outside the roster")
	sector.session.disconnect_session("Listen host stopped.")
	check(not sector.session.active and sector.preflight, "Stopping the host returns to the offline menu")
	sector.session.launch()
	aggro.life = 0
	aggro.returning = false
	aggro.alive = true
	sector.player.position = Vector3(0, 0, -450)
	wingman.ship.position = sector.player.position + Vector3(40, 0, 0)
	aggro.home_position = sector.player.position + Vector3(0, 0, -100)
	aggro.position = aggro.home_position
	credits = sector.credits
	drops = sector.loot.next_id
	check(not wingman.player_assisted(aggro), "Damage from before the session does not count for the reset alien")
	aggro.take_damage(1.0e9, wingman.ship)
	check(not aggro.alive and sector.credits == credits and sector.loot.next_id == drops, "A wingman kill after the session pays and drops nothing without fresh player damage")
	sector.session.quit_to_menu()

	# Browser warm-up: the waiting ship sits in the camera's view at a narrow size.
	var incoming := Sector.browser
	Sector.browser = true
	var narrow := make_offline("WingmanWarmUp")
	(narrow.get_viewport() as SubViewport).size = Vector2i(600, 900)
	await process_frame
	await process_frame
	check(narrow.warming_flight_view and narrow.wingman.ship.visible and narrow.player.camera.is_position_in_frustum(narrow.wingman.ship.global_position),
		"During the browser warm-up the wingman is drawn inside a 600x900 view")
	RenderingServer.frame_post_draw.emit()
	await process_frame
	check(not narrow.warming_flight_view and narrow.wingman.ship.position.is_equal_approx(OfflineWingman.PARKED), "After the warm-up the wingman returns to its parking spot")
	Sector.browser = incoming

	# Never online: no wingman on the dedicated server or an online client, and
	# an offline client that joins a server hides its own.
	var server := make_sector("WingmanServer", true, 24794)
	var online := make_sector("WingmanOnline")
	await settle()
	check(server.wingman == null and online.wingman == null, "The dedicated server and online clients create no wingman")
	sector.session.credential_id = "pilot0"
	sector.session.credential_token = test_token(0)
	check(sector.session.join("127.0.0.1", test_port(24794)) == OK, "The offline client can still join a server")
	var deadline := Time.get_ticks_msec() + 8000
	while not sector.session.received_snapshot and Time.get_ticks_msec() < deadline:
		server.session.send_snapshot()
		await process_frame
	check(sector.session.active and not wingman.enabled(), "An active session disables the wingman")
	await settle()
	check(not wingman.ship.visible and wingman.ship.collision_layer == 0 and not sector.hud.navigation.has_contact("wingman"), "Online, the wingman is hidden and off the radar")
	check(server.session.ships.size() == 1, "The server sees only the human pilot")
	for ship: Pilot in server.session.ships.values():
		check(not ship.get_meta("bot", false), "No bot ship reaches the server")
	sector.session.disconnect_session("Wingman test finished.")
	finish()
