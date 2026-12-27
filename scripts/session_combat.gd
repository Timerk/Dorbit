class_name SessionCombat
extends Node
## Host-owned encounter state. Clients send intent and receive snapshots, never damage or money.

## Pilot progress sent only to its owner; other viewers never receive these keys.
const PRIVATE_FIELDS: Array[String] = ["credits", "kills", "stage", "respawn", "contracts"]
## Milliseconds a station request may take before menus show the wait. Most
## replies arrive within a few frames; flashing a lock and a message for them
## reads as flicker. request_station() refuses a second request regardless.
const WAIT_NOTICE := 400

var session: FlightSession
var records: Dictionary[int, Dictionary] = {}
var solo: Dictionary = {}
var inventory: Dictionary = {}
var cargo_holds: Dictionary[int, Dictionary] = {}
var station_pending: bool = false:
	set(value):
		if value and not station_pending:
			station_sent = Time.get_ticks_msec()
		station_pending = value
var station_sent := 0
var station_action: String = ""
var station_message: String = ""
var preview_tools_available: bool = false
var wallet_sequence: int = -1
var ammo_sequence: int = -1
var boost_save_clock: float = 0.0
var boost_sequence: int = -1
var lab_snapshot: Dictionary = {}

# Server-side Vashar Gate run; clients keep the latest published summary.
var gate := GateRun.new(self)
var intercepts := preload("res://scripts/story_intercepts.gd").new()
var gate_summary: Dictionary = {"active": false}
# Server-side station assault; clients keep the latest published summary.
var assault := StationAssault.new(self)
var assault_summary: Dictionary = {"active": false}
var part_rng := RandomNumberGenerator.new()

var rocket_request_sequence: int = 0
var rocket_sequences: Dictionary[int, int] = {}
var rocket_maps: Dictionary[String, int] = {}
# Server-side station and Skylab request handling.
var desk := StationDesk.new(self)
var trading := PlayerTrading.new(self)
var budget := RequestBudget.new()
# Client-only private trade state, received independently of world snapshots.
var trade_state: Dictionary = {}
var trade_candidates: Array = []
var trade_pending := false
var outgoing_invite_id := ""
var trade_message := ""


func connect_rockets(ship: Pilot) -> void:
	if not ship.rockets.launched.is_connected(on_rocket_launch):
		ship.rockets.launched.connect(on_rocket_launch)
		ship.rockets.resolved.connect(on_rocket_resolved)


func debit_rockets(kind: String, count: int, id: int) -> bool:
	var ship := session.ships[id]
	var pilot_id: String = session.pilot_ids[id]
	var pilot: Dictionary = session.store.pilots[pilot_id]
	var next := ship.ammo.duplicate()
	next[kind] -= count
	var boost := ship.resource_boosts.duplicate(true)
	ResourceBoosts.consume_rockets(boost, count)
	var holds: Dictionary = pilot["boosts"].duplicate(true)
	holds[pilot["equipment"]["active_ship"]] = boost
	if session.store.commit_combat({pilot_id: next}, {pilot_id: holds}):
		ship.resource_boosts = boost
		return true
	session.stop_for_save_failure()
	return false


func request_rocket(action: String, kind: String = "") -> void:
	var sector := session.sector
	if sector.paused or sector.preflight or not sector.player.alive or (sector.client_only and not session.active):
		return
	var enemy := sector.target as Alien
	if not session.active or multiplayer.is_server():
		var result := rocket_action(sector.player, action, kind, enemy)
		if not result.is_empty():
			sector.notify(result)
	else:
		rocket_request_sequence += 1
		rocket_request.rpc_id(1, rocket_request_sequence, int(sector.player.get_meta("life", 0)), action, kind, enemy.alien_id if is_instance_valid(enemy) else -1, enemy.life if is_instance_valid(enemy) else -1)


@rpc("any_peer", "call_remote", "reliable")
func rocket_request(sequence: int, life: int, action: String, kind: String, target_id: int, encounter: int) -> void:
	if not session.active or not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not records.has(id) or sequence <= rocket_sequences.get(id, 0):
		return
	rocket_sequences[id] = sequence # Reject replays, including previously rejected shots.
	var ship := session.ships[id]
	if records[id]["life"] != life or not ship.alive or ship.get_meta("docked", false):
		return
	var enemy: Alien = session.sector.world_aliens.get(target_id)
	if is_instance_valid(enemy) and (enemy.life != encounter or enemy.map_id != ship.map_id):
		enemy = null
	var result := rocket_action(ship, action, kind, enemy)
	if not result.is_empty():
		message(id, result)


func rocket_action(ship: Pilot, action: String, kind: String, target: Alien) -> String:
	match action:
		"select":
			return "" if ship.rockets.select(kind) else "UNKNOWN ROCKET AMMUNITION"
		"single":
			return ship.rockets.fire_single(target)
		"launcher":
			return ship.rockets.activate(target)
		"unload":
			ship.rockets.unload()
			return "LAUNCHER UNLOADED"
	return "UNKNOWN ROCKET ACTION"


func on_rocket_launch(event: Dictionary) -> void:
	rocket_maps[event["id"]] = int(event.get("map", 0))
	if session.active and multiplayer.is_server():
		session.map_event("show_rocket", [event], event.get("map", 0))
	elif not session.active:
		show_rocket(event)


func on_rocket_resolved(id: String, location: Vector3, hit: bool) -> void:
	var map: int = rocket_maps.get(id, session.sector.map_id)
	rocket_maps.erase(id)
	if session.active and multiplayer.is_server():
		session.map_event("resolve_rocket", [id, location, hit], map)
	elif not session.active:
		resolve_rocket(id, location, hit)


@rpc("authority", "call_local", "reliable")
func show_rocket(event: Dictionary, visit: int = -1) -> void:
	if not session.sector.dedicated_server and session.receives_map(visit):
		RocketEffect.spawn(session.sector, event)


@rpc("authority", "call_local", "reliable")
func resolve_rocket(id: String, location: Vector3, hit: bool, visit: int = -1) -> void:
	if not session.sector.dedicated_server and session.receives_map(visit):
		RocketEffect.resolve(session.sector, id, location, hit)


func begin() -> void:
	var sector := session.sector
	if not sector.dedicated_server:
		CombatVfx.reset(sector) # A new session world starts without leftover presentation.
		AttackWarning.reset(sector)
	sector.active_contracts = {}
	solo = {"credits": sector.credits, "kills": sector.kills, "stage": sector.objective_stage, "cargo": sector.cargo.duplicate(true)}
	if not sector.dedicated_server:
		solo["ammo"] = sector.player.ammo.duplicate()
		solo["ammo_type"] = sector.player.ammo_type
	sector.cargo = {}
	sector.loot.clear()
	cargo_holds.clear()
	records.clear()
	boost_save_clock = 0.0
	wallet_sequence = -1
	boost_sequence = -1
	sector.credits = 0
	sector.kills = 0
	sector.objective_stage = 0
	sector.player_respawn = 0.0
	if not sector.dedicated_server:
		sector.player.simulation_authority = multiplayer.is_server()
	for alien: Alien in sector.world_aliens.values():
		alien.simulation_authority = multiplayer.is_server()
		if multiplayer.is_server() and not GalaxyGates.is_arena(alien.map_id):
			sector.relocate_alien(alien)
		alien.position = alien.home_position
		alien.patrol_time = 0.0
		alien.respawn = 0.0
		alien.returning = false
		alien.clear_snapshots()
		alien.reset_encounter()
		alien.life = 0
		alien.set_meta("feedback_health_received", false)
		alien.visible = multiplayer.is_server() and alien.map_id == sector.map_id
		alien.collision_layer = 2 if multiplayer.is_server() else 0
		if not alien.damaged.is_connected(record_damage):
			alien.damaged.connect(record_damage)
	gate.reset()
	gate_summary = {"active": false}
	assault.reset()
	assault_summary = {"active": false}
	part_rng.randomize()
	sector.notify_flight("Alien contacts scattered across the sector. Press %s to choose a destination." % GameSettings.binding_text("sector_map"))


func add_player(id: int, location: Vector3) -> void:
	var ship := session.ships[id]
	connect_rockets(ship)
	ship.simulation_authority = multiplayer.is_server()
	ship.set_meta("life", 0)
	ship.set_meta("feedback_health_received", false)
	if multiplayer.is_server():
		records[id] = {"credits": 0, "kills": 0, "stage": 0, "respawn": 0.0, "life": 0, "spawn": location, "scan": 0.0}
		records[id]["contracts"] = {}
		cargo_holds[id] = CargoResources.empty_holds(Equipment.starter())
		if session.sector.dedicated_server:
			ship.ammo = session.store.pilots[session.pilot_ids[id]]["ammo"].duplicate()
			ship.ammo_debit = debit_ammo.bind(id)
			ship.rockets.debit = debit_rockets.bind(id)
			cargo_holds[id] = session.store.pilots[session.pilot_ids[id]]["cargo"].duplicate(true)
			records[id]["credits"] = session.store.pilots[session.pilot_ids[id]]["credits"]
			records[id]["contracts"] = session.store.pilots[session.pilot_ids[id]]["contracts"].duplicate(true)
			apply_equipment(id)
			ship.reset_health() # Initial spawn, not a fitting change.


func apply_equipment(id: int) -> void:
	var pilot: Dictionary = session.store.pilots[session.pilot_ids[id]]
	var ship := session.ships[id]
	ship.resource_boosts = pilot["boosts"][pilot["equipment"]["active_ship"]].duplicate(true)
	Equipment.apply_stats(ship, ResourceBoosts.stats(Equipment.stats(pilot["equipment"]), ship.resource_boosts))
	ship.repair_seconds = Equipment.MODELS.get(Equipment.extra(pilot["equipment"], "repair").get("model", ""), {}).get("repair_seconds", 0.0) / (1.0 + Research.bonus(pilot["equipment"], "repair"))
	ship.repair_auto = Extras.enabled(Equipment.extra(pilot["equipment"], "repair-auto"))
	ship.repair_requested = false
	ship.robot_repairing = false


func prepare_extras(id: int, delta: float) -> Dictionary:
	var ship := session.ships[id]
	ship.extras_clock += delta
	if ship.extras_clock < 1.0 or not ship.alive or ship.get_meta("docked", false):
		return {}
	ship.extras_clock = 0.0
	var pilot_id: String = session.pilot_ids[id]
	# Extras change only the wallet and these fields; equipment, items and the
	# Foundry are read in place instead of deep-copied every second.
	var source: Dictionary = session.store.pilots[pilot_id]
	var pilot := source.duplicate()
	for field: String in ["ammo", "cargo", "boosts"]:
		pilot[field] = source[field].duplicate(true)
	var boosts := ship.resource_boosts.duplicate(true)
	if not Extras.automatic_update(pilot, boosts):
		return {}
	return pilot


func tick_extras(ids: Array, delta: float) -> bool:
	var pending := {}
	var balances := {}
	var cargo := {}
	var ammo := {}
	var boosts := {}
	for id: int in ids:
		var pilot := prepare_extras(id, delta)
		if pilot.is_empty():
			continue
		var pilot_id: String = session.pilot_ids[id]
		pending[id] = pilot
		balances[pilot_id] = pilot["credits"]
		cargo[pilot_id] = pilot["cargo"]
		ammo[pilot_id] = pilot["ammo"]
		boosts[pilot_id] = pilot["boosts"]
	if pending.is_empty():
		return true
	# No supply, stats or owner notification is published until the whole batch is durable.
	if not session.store.commit(balances, {}, cargo, ammo, boosts):
		session.stop_for_save_failure()
		return false
	for id: int in pending:
		apply_extras(id, pending[id])
	return true


func apply_extras(id: int, pilot: Dictionary) -> void:
	var ship := session.ships[id]
	var boosts: Dictionary = pilot["boosts"][pilot["equipment"]["active_ship"]]
	records[id]["credits"] = pilot["credits"]
	ship.ammo = pilot["ammo"].duplicate()
	ship.resource_boosts = boosts
	cargo_holds[id] = pilot["cargo"].duplicate(true)
	Equipment.apply_stats(ship, ResourceBoosts.stats(Equipment.stats(pilot["equipment"]), boosts))
	cargo_result.rpc_id(id, pilot["cargo"][pilot["equipment"]["active_ship"]], CargoResources.capacity(pilot["equipment"]))
	message(id, "Extras: automatic supplies applied.")


func flush_boosts(ids: Array = []) -> bool:
	if not session.active or not session.sector.dedicated_server or session.store == null or session.store.failed:
		return true
	var saved := {}
	for id: int in (records.keys() if ids.is_empty() else ids):
		if not session.pilot_ids.has(id) or not session.ships.has(id):
			continue
		var pilot_id: String = session.pilot_ids[id]
		var pilot: Dictionary = session.store.pilots[pilot_id]
		var next: Dictionary = pilot["boosts"].duplicate(true)
		var ship: String = pilot["equipment"]["active_ship"]
		if next[ship] != session.ships[id].resource_boosts:
			next[ship] = session.ships[id].resource_boosts.duplicate(true)
			saved[pilot_id] = next
	return saved.is_empty() or session.store.commit_combat({}, saved)


func remove_player(id: int) -> void:
	trading.cancel(id, "Trade cancelled: a pilot disconnected.")
	rocket_sequences.erase(id)
	budget.forget(id)
	records.erase(id)
	cargo_holds.erase(id)
	for alien: Alien in session.sector.world_aliens.values():
		alien.contributors.erase(id)


func debit_ammo(id: int) -> bool:
	var ship := session.ships[id]
	var pilot_id: String = session.pilot_ids[id]
	var pilot: Dictionary = session.store.pilots[pilot_id]
	var next_ammo := ship.ammo.duplicate()
	next_ammo[ship.ammo_type] -= ship.laser_count
	var next_boosts: Dictionary = pilot["boosts"].duplicate(true)
	var boost: Dictionary = ship.resource_boosts.duplicate(true)
	next_boosts[pilot["equipment"]["active_ship"]] = boost
	if boost.has("lasers"):
		boost["lasers"]["remaining"] = maxi(0, int(boost["lasers"]["remaining"]) - ship.laser_count)
		if boost["lasers"]["remaining"] == 0:
			boost.erase("lasers")
	# One write commits ammunition, laser reserve and live timed reserves together.
	if session.store.commit_combat({pilot_id: next_ammo}, {pilot_id: next_boosts}):
		ship.resource_boosts = boost.duplicate(true)
		return true
	session.stop_for_save_failure()
	return false


func request_ammo(kind: String) -> void:
	if Ammunition.ROCKETS.has(kind):
		request_rocket("select", kind)
		return
	if not Ammunition.TYPES.has(kind) or session.sector.paused or session.sector.preflight or not session.sector.player.alive:
		return
	if not session.active or multiplayer.is_server():
		session.sector.player.ammo_type = kind
	else:
		select_ammo.rpc_id(1, int(session.sector.player.get_meta("life", 0)), kind)


@rpc("any_peer", "call_remote", "reliable")
func select_ammo(life: int, kind: String) -> void:
	if not session.active or not multiplayer.is_server() or not Ammunition.TYPES.has(kind):
		return
	var id := multiplayer.get_remote_sender_id()
	if not records.has(id) or records[id]["life"] != life or not session.ships[id].alive or session.ships[id].get_meta("docked", false):
		return
	session.ships[id].ammo_type = kind


func record_damage(ship: SpaceShip, attacker: SpaceShip) -> void:
	if not session.active or not multiplayer.is_server():
		return
	var id: Variant = session.ships.find_key(attacker)
	var alien := ship as Alien
	if id != null and id not in alien.contributors:
		alien.contributors.append(id)
	assault.damaged(alien, id)


func tick(delta: float) -> void:
	var sector := session.sector
	intercepts.scout_delay = maxf(0.0, intercepts.scout_delay - delta)
	if sector.dedicated_server: trading.tick()
	boost_save_clock += delta
	for alien: Alien in sector.world_aliens.values():
		if alien.available():
			alien.check_retreat(choose_target(alien))
		if sector.target == alien and not alien.available():
			if not alien.alive:
				sector.release_destroyed_target(alien)
			else:
				sector.auto_fire = false
	if sector.dedicated_server: session.store.begin_combat_tick()
	var phase_started := Time.get_ticks_usec() if session.benchmark_timing else 0
	var combatants: Array[int] = []
	var firing_targets: Dictionary[int, Alien] = {}
	pay_pending_contracts_batch(records.keys())
	if sector.dedicated_server and session.store.failed: return
	for id: int in records:
		var ship := session.ships[id]
		if sector.dedicated_server:
			var expired := false
			for group: String in ["shields", "engines"]:
				if not ship.resource_boosts.has(group):
					continue
				ship.resource_boosts[group]["remaining"] = maxf(0, ResourceBoosts.remaining(ship.resource_boosts, group) - delta)
				if ResourceBoosts.remaining(ship.resource_boosts, group) <= 0:
					ship.resource_boosts.erase(group)
					expired = true
			if expired:
				var pilot: Dictionary = session.store.pilots[session.pilot_ids[id]]
				Equipment.apply_stats(ship, ResourceBoosts.stats(Equipment.stats(pilot["equipment"]), ship.resource_boosts))
		ship.tick_combat(delta)
		if sector.dedicated_server and session.store.failed: return
		if not ship.alive:
			records[id]["respawn"] = maxf(0.0, records[id]["respawn"] - delta)
			if records[id]["respawn"] <= 0.0:
				var change_map := ship.map_id != 0
				if change_map:
					ship.map_id = 0
					ship.map_visit += 1
				ship.reset_health()
				if ship.get_meta("docked", false):
					ship.hide()
					ship.collision_layer = 0
				ship.energy = 100.0
				ship.position = session.clear_berth(id, records[id]["spawn"])
				ship.rotation = Vector3.ZERO
				records[id]["life"] += 1
				ship.set_meta("life", records[id]["life"])
				session.clear_commands(id)
				if change_map:
					session.announce_map_change(id)
			continue
		if ship.get_meta("docked", false):
			ship.repair_requested = false
			ship.robot_repairing = false
			continue
		if ship.position.distance_to(Sector.STATION_POSITION) > Sector.PROTECTION_RADIUS:
			records[id]["stage"] = maxi(records[id]["stage"], 1)
		var firing := sector.auto_fire and not sector.paused if id == 1 else remote_firing(id)
		Extras.tick_repair(ship, delta, firing)
		combatants.append(id)
		# Validate intent before checkpoint I/O; recheck encounter availability before firing.
		var enemy: Alien = sector.target as Alien if id == 1 else remote_target(id)
		if firing and is_instance_valid(enemy):
			firing_targets[id] = enemy
	# Prepare after timer expiry/rescue, then checkpoint before any pilot can fire.
	# Later journal debits and kill rewards cannot be overwritten by staged supplies.
	if sector.dedicated_server and not tick_extras(combatants, delta):
		return
	if sector.dedicated_server:
		for id: int in combatants:
			if not tick_story(id, delta) or not Expedition.tick(session, id, delta):
				return
			if not SideQuests.tick(session, id, delta):
				return
	for id: int in firing_targets:
		var ship := session.ships[id]
		var enemy := firing_targets[id]
		if is_instance_valid(enemy) and enemy.available():
			records[id]["stage"] = maxi(records[id]["stage"], 2)
			ship.try_fire(enemy)
			if sector.dedicated_server and session.store.failed: return
	if sector.dedicated_server: session.store.end_combat_tick()
	if sector.dedicated_server and session.store.failed: return
	if session.benchmark_timing:
		session.benchmark_phases["pilot_combat_us"] = Time.get_ticks_usec() - phase_started
		phase_started = Time.get_ticks_usec()
	for alien: Alien in sector.world_aliens.values():
		alien.tick_combat(delta)
		if alien.interceptor and (not alien.alive or alien.returning):
			if alien.alive:
				intercepts.scout_lost(alien, false)
				GateRun.dormant(alien)
			continue
		if alien.alive:
			alien.fly(delta, choose_target(alien), Sector.STATION_POSITION)
		elif not GalaxyGates.is_arena(alien.map_id) and not StationAssault.owns(alien): # Gate runs and assaults own their spawns.
			alien.respawn = maxf(0.0, alien.respawn - delta)
			if alien.respawn <= 0.0:
				sector.relocate_alien(alien)
				alien.returning = false
				alien.reset_encounter()
	gate.tick(delta)
	if sector.dedicated_server and session.store.failed: return
	assault.tick(delta)
	if sector.dedicated_server and session.store.failed: return
	if records.has(1):
		update_local(records[1])
	if session.benchmark_timing:
		session.benchmark_phases["alien_combat_us"] = Time.get_ticks_usec() - phase_started
		phase_started = Time.get_ticks_usec()
	if sector.dedicated_server and boost_save_clock >= 5.0:
		boost_save_clock = 0.0
		if not flush_boosts():
			session.stop_for_save_failure()
			return
	sector.loot.tick(delta)
	if session.benchmark_timing: session.benchmark_phases["loot_and_boost_flush_us"] = Time.get_ticks_usec() - phase_started


func remote_target(id: int) -> Alien:
	var enemy: Alien = session.sector.world_aliens.get(session.commands.get(id, {}).get("target", -1))
	return enemy if enemy != null and enemy.map_id == session.ships[id].map_id else null


func remote_firing(id: int) -> bool:
	var command: Dictionary = session.commands.get(id, {})
	var alien := remote_target(id)
	return is_instance_valid(alien) and alien.available() and command.get("fire", false) and command.get("encounter", -1) == alien.life and session.server_tick - int(command.get("tick", -FlightSession.INPUT_TIMEOUT_TICKS)) < FlightSession.INPUT_TIMEOUT_TICKS


func choose_target(alien: Alien) -> Pilot:
	var target: Pilot = null
	var raider := StationAssault.owns(alien)
	if raider and not assault.hunts(alien):
		return null # Siege craft fight back only when hit.
	var nearest: float = alien.tuning()["detection"]
	for ship: Pilot in session.ships.values():
		if ship.map_id != alien.map_id or not ship.alive:
			continue
		var distance := ship.position.distance_to(alien.position)
		# Only a closer candidate needs the dock and gate protection checks.
		if distance < nearest and not ship.get_meta("docked", false) and not SectorMaps.protected(ship) and (not raider or assault.defends(ship)):
			target = ship
			nearest = distance
	# Offline only: the in-process server's AI wingman is a target like a pilot.
	var wingman := session.sector.wingman
	if wingman != null and wingman.server() and wingman.targetable():
		var bot := wingman.ship
		if bot.map_id == alien.map_id and bot.position.distance_to(alien.position) < nearest and not SectorMaps.protected(bot):
			target = bot
	return target


func destroyed(ship: SpaceShip, attacker: SpaceShip = null) -> void:
	if not multiplayer.is_server():
		return
	var wingman := session.sector.wingman
	if ship is Pilot and session.ships.find_key(ship) == null:
		# Not a session pilot: the offline AI wingman, which has no ledger.
		if wingman != null and ship == wingman.ship:
			session.map_event("show_explosion", [ship.position, SectorVisuals.destruction_size(ship)], ship.map_id)
			wingman.lost()
		return
	session.map_event("show_explosion", [ship.position, SectorVisuals.destruction_size(ship)], ship.map_id)
	if ship is Alien:
		var alien := ship as Alien
		var contributors := alien.contributors
		# The offline AI wingman never contributes. Its kills pay only pilots who
		# damaged the alien, in full when that is the offline pilot alone, and an
		# alien it destroys alone pays and drops nothing.
		var by_wingman := wingman != null and attacker == wingman.ship
		intercepts.scout_lost(alien, not contributors.is_empty())
		if by_wingman and contributors.is_empty():
			if wingman.leader_id != 0:
				message(wingman.leader_id, "Your AI wingman destroyed an alien alone. Damage aliens yourself to earn their credits and loot.")
			alien.respawn = alien.tuning()["respawn"]
			session.sector.release_destroyed_target(alien)
			for id: int in session.commands:
				if session.commands[id].get("target", -1) == alien.alien_id:
					session.commands[id]["fire"] = false
			return
		var pool: int = alien.tuning()["reward"]
		# Conserve each pool; distribute integer remainders in peer-ID order.
		contributors.sort()
		var balances: Dictionary[int, int] = {}
		var contracts: Dictionary[int, Dictionary] = {}
		var payouts: Dictionary[int, Dictionary] = {}
		var research: Dictionary[int, int] = {}
		var stories: Dictionary[int, Dictionary] = {}
		for index in range(contributors.size()):
			var id := contributors[index]
			var reward := int(pool / contributors.size()) + (1 if index < pool % contributors.size() else 0)
			# Bounty Claims adds to each pilot's own share without reducing anyone else's.
			if session.sector.dedicated_server:
				reward += int(reward * Research.bonus(session.store.pilots[session.pilot_ids[id]]["equipment"], "credits"))
			balances[id] = mini(PilotStore.MAX_CREDITS, records[id]["credits"] + reward)
			var next: Dictionary = records[id]["contracts"].duplicate(true)
			var kind := alien.kind.to_lower()
			if next.has(kind):
				next[kind] = HuntingContracts.after_kill(next[kind], kind)
			payouts[id] = HuntingContracts.settle(next, balances[id])
			balances[id] = payouts[id]["credits"]
			contracts[id] = payouts[id]["contracts"]
			research[id] = payouts[id]["research"]
			# Story kills follow the same contribution rules as hunting contracts.
			if session.sector.dedicated_server:
				var story := Story.advance(Story.state(session.store.pilots[session.pilot_ids[id]]["equipment"]), "kill", 1, alien.kind)
				if not story.is_empty():
					stories[id] = story
					balances[id] = mini(PilotStore.MAX_CREDITS, balances[id] + story["credits"])
					research[id] += story["research"]
		var saved_stories: Dictionary[int, Dictionary] = {}
		for id: int in stories:
			saved_stories[id] = stories[id]["story"]
		if not balances.is_empty() and not session.save_balances(balances, contracts, research, saved_stories):
			return
		session.sector.loot.spawn_drop(alien, roll_gate_parts(alien))
		for id: int in balances:
			var reward: int = balances[id] - records[id]["credits"] - payouts[id]["reward"] - int(stories.get(id, {}).get("credits", 0))
			records[id]["credits"] = balances[id]
			records[id]["contracts"] = contracts[id]
			records[id]["kills"] += 1
			records[id]["stage"] = maxi(records[id]["stage"], 3)
			var notice := ("Alien destroyed with your AI wingman. Your share: +%d credits." if by_wingman else "Alien destroyed. Your share: +%d credits.") % reward
			if payouts[id]["reward"] > 0:
				notice += " " + HuntingContracts.paid_notice(payouts[id])
			message(id, notice)
			if stories.has(id):
				announce_story(id)
			elif research[id] > 0:
				publish_inventory(id)
		contributors.clear()
		alien.respawn = alien.tuning()["respawn"]
		session.sector.release_destroyed_target(alien)
		for id: int in session.commands:
			if session.commands[id].get("target", -1) == alien.alien_id:
				session.commands[id]["fire"] = false
	else:
		var id: int = session.ships.find_key(ship)
		var fee := mini(records[id]["credits"], Sector.RESPAWN_FEE)
		if not session.save_balances({id: records[id]["credits"] - fee}):
			return
		records[id]["credits"] -= fee
		records[id]["respawn"] = 3.0
		session.clear_commands(id)
		if ship == session.sector.player:
			session.sector.select_target(null)
			session.sector.autopilot.cancel()
			ship.release_mouse()
		message(id, "Ship lost. Recovery cost: %d credits. Rescue in three seconds." % fee)
		if GalaxyGates.is_arena(ship.map_id):
			gate.died(id)


func request_repair() -> bool:
	if session.sector.dedicated_server:
		return false
	session.sector.auto_fire = false
	if multiplayer.is_server():
		return repair(1, records[1]["life"])
	repair_request.rpc_id(1, int(session.sector.player.get_meta("life", 0)))
	return false # Host confirms the result asynchronously.


func tick_story(id: int, delta: float) -> bool:
	var story := Story.state(session.store.pilots[session.pilot_ids[id]]["equipment"])
	var step := Story.current(story)
	if step.is_empty():
		return true
	if step["type"] == "contract":
		return records[id]["contracts"].is_empty() or advance_story(id, "contract")
	if step["type"] == "kill" and step["kind"] == "Scout":
		intercepts.hunt(session, id, step, story["progress"])
		return true
	if not step["type"] in Story.POSITIONAL:
		return true
	var ship := session.ships[id]
	var site := Story.site(story, ship.map_id, session.server_tick)
	if site.has("intercept"):
		intercepts.approach(session, id, site)
	if site.has("choice"):
		var channel := Story.channel(ship)
		if records[id].get("channel") != channel:
			records[id]["channel"] = channel
			records[id]["scan"] = 0.0
	if site.is_empty() or not Story.on_site(site, ship):
		records[id]["scan"] = 0.0
		return true
	if step["type"] != "scan":
		return advance_story(id, step["type"])
	records[id]["scan"] += delta
	return records[id]["scan"] < step["required"] or advance_story(id, "scan", step["required"])


# Save one pilot's story event and reward before announcing either.
func advance_story(id: int, type: String, amount: int = 1) -> bool:
	var result := Story.advance(Story.state(session.store.pilots[session.pilot_ids[id]]["equipment"]), type, amount, "", records[id].get("channel", ""))
	if result.is_empty():
		return true
	var balance := mini(PilotStore.MAX_CREDITS, records[id]["credits"] + result["credits"])
	if not session.save_balances({id: balance}, {}, {id: result["research"]}, {id: result["story"]}):
		return false
	records[id]["credits"] = balance
	announce_story(id)
	return true


# Owners present the contact's lines from the published chapter position.
func announce_story(id: int) -> void:
	records[id]["scan"] = 0.0
	publish_inventory(id)
	session.refresh_construction()


func pay_pending_contracts(id: int) -> void:
	pay_pending_contracts_batch([id])


func pay_pending_contracts_batch(ids: Array) -> void:
	var payouts := {}
	var balances: Dictionary[int, int] = {}
	var contracts: Dictionary[int, Dictionary] = {}
	var research: Dictionary[int, int] = {}
	for id: int in ids:
		var payout := HuntingContracts.settle(records[id]["contracts"], records[id]["credits"])
		if payout["reward"] == 0:
			continue
		payouts[id] = payout
		balances[id] = payout["credits"]
		contracts[id] = payout["contracts"]
		research[id] = payout["research"]
	if payouts.is_empty() or not session.save_balances(balances, contracts, research):
		return
	for id: int in payouts:
		var payout: Dictionary = payouts[id]
		records[id]["credits"] = payout["credits"]
		records[id]["contracts"] = payout["contracts"]
		message(id, HuntingContracts.paid_notice(payout))
		if payout["research"] > 0:
			publish_inventory(id)


func request_contract(action: String, offer: String = "") -> void:
	if not session.active or session.sector.dedicated_server:
		return
	var current: Dictionary = session.sector.active_contracts.get(offer, {})
	var run: String = current.get("run", "")
	var life := int(session.sector.player.get_meta("life", 0))
	if multiplayer.is_server():
		contract_action(1, life, action, offer, run)
	else:
		contract_request.rpc_id(1, life, action, offer, run)


@rpc("any_peer", "call_remote", "reliable")
func contract_request(life: int, action: String, offer: String, run: String) -> void:
	if session.active and multiplayer.is_server() and admit(multiplayer.get_remote_sender_id()):
		contract_action(multiplayer.get_remote_sender_id(), life, action, offer, run)


# A run ID prevents old abandon requests from affecting a repeated hunt.
func contract_action(id: int, life: int, action: String, offer: String, run: String) -> bool:
	if not multiplayer.is_server() or not records.has(id) or records[id]["life"] != life:
		return false
	var blocker := session.sector.menu_blocker(session.ships[id])
	if not blocker.is_empty():
		message(id, blocker)
		return false
	var current: Dictionary = records[id]["contracts"]
	var next := current.duplicate(true)
	var balance: int = records[id]["credits"]
	var notice: String
	match action:
		"accept":
			if current.has(offer) or not run.is_empty() or not HuntingContracts.OFFERS.has(offer):
				return false
			if current.size() >= HuntingContracts.MAX_ACTIVE:
				message(id, "All three hunt slots are occupied. Complete or abandon a hunt first.")
				return false
			next[offer] = HuntingContracts.accept(offer)
			notice = "Contract accepted. " + HuntingContracts.objective(next[offer])
		"abandon":
			if not current.has(offer) or current[offer]["run"] != run:
				return false
			next.erase(offer)
			notice = "Contract abandoned. No credits charged."
		_:
			return false
	if not session.save_balances({id: balance}, {id: next}):
		return false
	records[id]["credits"] = balance
	records[id]["contracts"] = next
	session.clear_commands(id)
	message(id, notice)
	if id == 1:
		update_local(records[id])
	return true


@rpc("any_peer", "call_remote", "reliable")
func repair_request(life: int) -> void:
	if session.active and multiplayer.is_server() and admit(multiplayer.get_remote_sender_id()):
		repair(multiplayer.get_remote_sender_id(), life)


# Spends a request token for a remote pilot whose request may save the ledger.
# Over budget, it sends the busy notice and the caller does nothing.
func admit(id: int) -> bool:
	if not records.has(id):
		return false
	if budget.allow(id):
		return true
	message(id, RequestBudget.BUSY)
	return false


func repair(id: int, life: int) -> bool:
	if not records.has(id) or records[id]["life"] != life:
		return false
	var ship := session.ships[id]
	if ship.get_meta("docked", false):
		message(id, "Launch before requesting repairs.")
		return false
	if ship.position.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS and ship.repair_seconds > 0.0:
		var robot_blocker := Extras.repair_blocker(ship)
		if not robot_blocker.is_empty():
			message(id, robot_blocker)
			return false
		ship.repair_requested = not ship.repair_requested
		message(id, "Repair robot started. Combat interrupts repair." if ship.repair_requested else "Repair robot stopped.")
		return true
	var blocker := session.sector.repair_blocker(ship)
	if not blocker.is_empty():
		message(id, blocker)
		return false
	var cost := session.sector.repair_cost(ship, records[id]["credits"])
	if not session.save_balances({id: records[id]["credits"] - cost}):
		return false
	records[id]["credits"] -= cost
	ship.reset_health()
	ship.energy = 100.0
	session.clear_commands(id)
	if records[id]["stage"] >= 3:
		records[id]["stage"] = 4
	message(id, "Repairs complete. Cost: %d credits." % cost, "purchase")
	if id == 1:
		session.sector.auto_fire = false
	return true


func health(ship: SpaceShip) -> Dictionary:
	return {"hull": ship.hull, "shield": ship.shield, "alive": ship.alive, "since_hit": ship.time_since_hit}


## Public ship state for every viewer on the map. `owner_view` adds the pilot's
## private progress for the owning peer only.
func pack_player(id: int, owner_view: bool = false) -> Dictionary:
	var data := health(session.ships[id])
	# The rescue/dock origin stays on the authority; clients receive current position.
	# The flight life is public so viewers can reset interpolation and reject stale state.
	data["life"] = records[id]["life"]
	if owner_view:
		for field: String in PRIVATE_FIELDS:
			data[field] = records[id][field]
	var ship := session.ships[id]
	# Replicate combat and movement stats without exposing the owner's full inventory.
	data["stats"] = Vector4(ship.laser_damage, ship.max_shield, ship.cruise_speed, ship.boost_speed)
	data["model"] = ship.ship_model
	# Group fitting scalars to leave room for membership and three active hunts
	# without fragmenting the ENet world datagram.
	data["fitting"] = Vector4(ship.max_hull, ship.shield_absorption, ship.npc_laser_damage, ship.shield_regen_bonus)
	data["systems"] = PackedFloat32Array([ship.radiation_exposure, ship.repair_seconds, 1.0 if ship.robot_repairing else 0.0])
	data["docked"] = ship.get_meta("docked", false)
	data["map"] = ship.map_id
	data["visit"] = ship.map_visit
	return data


## Owner-only ammunition counts followed by the selected laser ammunition index.
func ammo_rounds(id: int) -> PackedInt32Array:
	var ship := session.ships[id]
	var rounds := PackedInt32Array()
	for kind: String in Ammunition.types():
		rounds.append(ship.ammo[kind])
	rounds.append(Ammunition.TYPES.keys().find(ship.ammo_type))
	return rounds


## Applies the owner's ammunition from a world snapshot.
func ammo_snapshot(rounds: PackedInt32Array, sequence: int, rocket_data: Dictionary = {}, visit: int = -1) -> void:
	if not session.active or sequence <= ammo_sequence or not session.receives_map(visit):
		return
	ammo_sequence = sequence
	var ship := session.sector.player
	for index in range(Ammunition.types().size()):
		ship.ammo[Ammunition.types().keys()[index]] = int(rounds[index])
	ship.ammo_type = Ammunition.TYPES.keys()[rounds[Ammunition.types().size()]]
	if not rocket_data.is_empty():
		ship.rockets.apply_state(rocket_data)


func pack_alien(alien: Alien) -> Dictionary:
	var data := health(alien)
	data["blooming"] = alien.blooming
	data.merge({"map": alien.map_id, "id": alien.alien_id, "kind": alien.kind, "home": alien.home_position if not StationAssault.owns(alien) else Vector3.ZERO, "position": alien.position, "rotation": alien.rotation, "respawn": alien.respawn, "encounter": alien.life, "returning": alien.returning, "engaged": alien.engaged})
	return data


func apply_health(ship: SpaceShip, data: Dictionary) -> void:
	# Only decreases in authoritative snapshots produce feedback; initial joins and rescue do not.
	if ship.alive and bool(ship.get_meta("feedback_health_received", false)):
		# Present before assigning, but tell it the incoming shield so a 10 -> 0 update shatters.
		var shield_hit := float(data["shield"]) < ship.shield
		ship.present_impact(shield_hit, float(data["hull"]) < ship.hull, shield_hit and float(data["shield"]) <= 0.0)
	elif not ship.alive and bool(data["alive"]) and ship.render_enabled:
		CombatVfx.clear_ship(ship) # A rescue or respawn starts clean.
	ship.set_meta("feedback_health_received", true)
	ship.hull = data["hull"]
	ship.shield = data["shield"]
	ship.alive = data["alive"]
	ship.time_since_hit = data["since_hit"]
	ship.visible = ship.alive and (session.sector.dedicated_server or ship.map_id == session.sector.map_id)
	ship.set_collision_layer_value(2, ship.visible)
	if data.get("docked", false):
		ship.hide()
		ship.collision_layer = 0
	if not ship.alive:
		ship.velocity = Vector3.ZERO


func apply_player(id: int, data: Dictionary, sequence: int = -1) -> bool:
	var ship := session.ships[id]
	var systems: PackedFloat32Array = data["systems"]
	ship.repair_seconds = systems[1]
	ship.robot_repairing = systems[2] > 0.0
	var same_life: bool = int(ship.get_meta("life", 0)) == data["life"]
	var reset: bool = not same_life or ship.alive != data["alive"]
	var changed_map := ship.map_id != int(data["map"])
	if ship.render_enabled and same_life and not changed_map and ship.alive and not data["alive"]:
		DestructionVfx.snapshot_death(ship, data["position"], session.remote_buffers.get(id))
	ship.set_meta("life", data["life"])
	ship.map_id = int(data["map"])
	ship.map_visit = int(data["visit"])
	if ship == session.sector.player and changed_map:
		session.sector.activate_map(ship.map_id)
	if reset:
		ship.set_meta("feedback_health_received", false)
	var stats: Vector4 = data["stats"]
	var fitting: Vector4 = data["fitting"]
	Equipment.apply_stats(ship, {"model": data["model"], "hull": fitting.x, "npc_damage": fitting.z, "regen_bonus": fitting.w, "damage": stats.x, "shield": stats.y, "absorption": fitting.y, "speed": stats.z, "boost": stats.w})
	apply_health(ship, data)
	ship.radiation_exposure = systems[0]
	if ship == session.sector.player:
		# Only owner packets carry private progress; a public packet must not reset it.
		if data.has("credits"):
			update_local(data, sequence)
		else:
			push_error("Owner state for peer %d arrived without private progress." % id)
		if reset:
			session.sector.select_target(null)
			session.sector.autopilot.cancel()
			ship.release_mouse()
	return reset


func update_local(data: Dictionary, sequence: int = -1) -> void:
	session.sector.active_contracts = data["contracts"].duplicate(true)
	# Local authority calls have no sequence. Remote snapshots must be newer than
	# both the last wallet snapshot and any same-tick station transaction.
	if sequence < 0 or sequence > wallet_sequence:
		session.sector.credits = data["credits"]
		wallet_sequence = maxi(wallet_sequence, sequence)
	session.sector.kills = data["kills"]
	session.sector.objective_stage = maxi(session.sector.objective_stage, data["stage"])
	session.sector.player_respawn = data["respawn"]


## Applies an alien's newest state, sent on server `tick`. Its transform goes
## into the alien's interpolation buffer; a reset (new encounter, death,
## respawn or the end of a return home) snaps to it and starts a new buffer.
func apply_alien(data: Dictionary, tick: int = 0) -> void:
	var alien: Alien = session.sector.world_aliens.get(data["id"])
	if alien == null and data["map"] == session.sector.map_id:
		if StationAssault.slot_kind(data["id"]) == data["kind"]:
			if not assault_summary.get("active", false):
				return # A late packet from an assault that already ended.
			alien = StationAssault.create_slot(session.sector, data["id"])
			scale_flagship()
		else:
			alien = intercepts.slot(session.sector, data["map"], data["id"], data["kind"])
	if alien == null or alien.kind != data["kind"] or alien.map_id != session.sector.map_id:
		return
	var reset: bool = alien.life != data["encounter"] or alien.alive != data["alive"]
	if alien.render_enabled and alien.alive and not data["alive"] and alien.life == data["encounter"]:
		DestructionVfx.snapshot_death(alien, data["position"], alien.snapshot_buffer)
	if session.sector.target == alien:
		if not data["alive"]:
			session.sector.release_destroyed_target(alien)
		elif reset or data["returning"]:
			# Keep tracking the living alien, but never carry fire into a reset encounter.
			session.sector.auto_fire = false
	if reset or alien.snapshot_goal.is_empty() or alien.returning != data["returning"]:
		alien.position = data["position"]
		alien.rotation = data["rotation"]
		alien.snapshot_buffer.clear()
	alien.snapshot_buffer.push(tick, data["position"], data["rotation"], true)
	alien.life = data["encounter"]
	alien.home_position = data["home"]
	alien.returning = data["returning"]
	alien.engaged = data["engaged"]
	alien.blooming = data.get("blooming", false)
	alien.respawn = data["respawn"]
	apply_health(alien, data)
	alien.snapshot_goal = data


## Buffers the transform of an alien state that arrived after a newer one,
## when it belongs to the same encounter and state as the current motion.
func buffer_late_alien(data: Dictionary, tick: int) -> void:
	var alien: Alien = session.sector.world_aliens.get(data["id"])
	if alien == null or alien.kind != data["kind"] or alien.map_id != session.sector.map_id or alien.snapshot_buffer.is_empty():
		return
	if alien.life == data["encounter"] and alien.alive == data["alive"] and alien.returning == data["returning"]:
		alien.snapshot_buffer.push(tick, data["position"], data["rotation"])


## Draws this map's aliens at `render_tick` (see FlightSession.render_remote),
## adding to `counts`: [interpolated, extrapolated, held, underruns].
func interpolate(render_tick: float, counts: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])) -> void:
	for alien: Alien in session.sector.aliens.values():
		if alien.snapshot_goal.is_empty():
			continue
		FlightSession.draw_sample(alien, alien.snapshot_buffer, render_tick, counts, true)


func message(id: int, text: String, sound_cue: String = "") -> void:
	if id == 1:
		receive_message(text, sound_cue)
	else:
		receive_message.rpc_id(id, text, sound_cue)


@rpc("authority", "call_remote", "reliable")
func receive_message(text: String, sound_cue: String = "") -> void:
	if session.active:
		session.sector.notify(text)
		if is_instance_valid(session.sector.story_sites):
			var step := Story.current(session.sector.story_state())
			if step.has("warning") and text == step["warning"]:
				session.sector.story_sites.radio.warn(step)
		if not sound_cue.is_empty() and not session.sector.dedicated_server:
			SectorVisuals.sound(session.sector, sound_cue, session.sector.player.position)


@rpc("authority", "call_local", "unreliable", 3)
func show_laser(start: Vector3, finish: Vector3, hostile: bool, ammo_type: String = "x1", visit: int = -1) -> void:
	if session.active and not session.sector.dedicated_server and session.receives_map(visit):
		var local_shot := not hostile and session.sector.audio.matches_launch(start)
		SectorVisuals.laser(session.sector, session.drawn_point(start), session.drawn_point(finish), hostile, ammo_type, local_shot)


## A stage of an alien's telegraphed attack. It is drawn on the local pilot's own
## timeline, so a bolt reaches the ship when the server judges it.
@rpc("authority", "call_local", "reliable")
func show_attack(event: Dictionary, visit: int = -1) -> void:
	if session.active and not session.sector.dedicated_server and session.receives_map(visit):
		AttackWarning.present(session.sector, event, (session.predicted_tick() - float(event["tick"])) / ServerClock.TICK_RATE)


@rpc("authority", "call_local", "reliable")
func show_explosion(location: Vector3, diameter: float, visit: int = -1) -> void:
	if session.active and not session.sector.dedicated_server and session.receives_map(visit):
		var victim := DestructionVfx.snapshot_victim(session.sector, location, diameter)
		SectorVisuals.explosion(session.sector, location, diameter, victim)


func finish() -> void:
	intercepts.finish(session.sector)
	assault.reset()
	assault_summary = {"active": false}
	trading.trades.clear()
	trade_state = {}
	trade_candidates = []
	trade_pending = false
	outgoing_invite_id = ""
	trade_message = ""
	rocket_maps.clear()
	rocket_request_sequence = 0
	rocket_sequences.clear()
	if is_instance_valid(session.sector.player):
		session.sector.player.rockets.pending.clear()
		session.sector.player.rockets.debit = Callable()
		session.sector.player.rockets.unload()
	session.sector.active_contracts = {}
	session.sector.loot.clear()
	gate.reset()
	gate_summary = {"active": false}
	cargo_holds.clear()
	session.sector.cargo = {}
	inventory.clear()
	if is_instance_valid(session.sector.hud):
		session.sector.hud.navigation.contact_cache_map = -1
	session.sector.set_construction(Expedition.empty_stages())
	lab_snapshot.clear()
	preview_tools_available = false
	station_pending = false
	station_action = ""
	station_message = ""
	wallet_sequence = -1
	ammo_sequence = -1
	boost_sequence = -1
	if not solo.is_empty():
		session.sector.credits = solo["credits"]
		session.sector.kills = solo["kills"]
		session.sector.objective_stage = solo["stage"]
		session.sector.cargo = solo["cargo"]
		if not session.sector.dedicated_server:
			session.sector.player.ammo = solo["ammo"]
			session.sector.player.ammo_type = solo["ammo_type"]
			session.sector.player.ammo_debit = Callable()
	solo.clear()
	records.clear()
	for alien: Alien in session.sector.world_aliens.values():
		alien.contributors.clear()
		alien.clear_snapshots()
		alien.simulation_authority = true
	if not session.sector.dedicated_server:
		session.sector.player.simulation_authority = true
		session.sector.player.resource_boosts.clear()
		Equipment.apply_stats(session.sector.player, Equipment.stats(Equipment.starter()))


# `reviewed` holds the token and version the pilot reviewed; it defaults to
# the latest state received.
func request_trade(action: String, payload: Dictionary = {}, reviewed: Dictionary = {}) -> void:
	if not session.active or multiplayer.is_server() or inventory.is_empty() or trade_pending:
		return
	if reviewed.is_empty(): reviewed = trade_state
	trade_pending = true
	trade_message = "Waiting for server..."
	if action == "invite":
		outgoing_invite_id = Crypto.new().generate_random_bytes(16).hex_encode()
		payload = payload.duplicate()
		payload["invite_id"] = outgoing_invite_id
	trade_request.rpc_id(1, action, reviewed.get("token", ""), int(reviewed.get("version", -1)), payload, int(session.sector.player.get_meta("life", 0)))


func close_trade() -> void:
	if not session.active: return
	var life := int(session.sector.player.get_meta("life", 0))
	if not trade_state.is_empty():
		trade_request.rpc_id(1, "cancel", trade_state["token"], trade_state["version"], {}, life)
	if not outgoing_invite_id.is_empty():
		# Same reliable channel as invite. Only withdraw the invitation we sent.
		withdraw_trade_invite.rpc_id(1, outgoing_invite_id)
		outgoing_invite_id = ""


@rpc("any_peer", "call_remote", "reliable")
func withdraw_trade_invite(invite_id: String) -> void:
	if not session.active or not multiplayer.is_server() or not session.sector.dedicated_server: return
	var id := multiplayer.get_remote_sender_id()
	var outgoing: Dictionary = trading.trades.get(id, {})
	if not invite_id.is_empty() and outgoing.get("invite_id") == invite_id and outgoing["peers"][0] == id:
		trading.cancel(id)


@rpc("any_peer", "call_remote", "reliable")
func trade_request(action: String, token: String, version: int, payload: Dictionary, life: int) -> void:
	if not session.active or not multiplayer.is_server() or not session.sector.dedicated_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if records.has(id) and session.pilot_ids.has(id):
		if not budget.allow(id):
			trading.publish(id, RequestBudget.BUSY) # Clears the client's pending trade.
			return
		trading.request(id, action, token, version, payload, life)


@rpc("authority", "call_remote", "reliable")
func trade_result(state: Dictionary, candidates: Array, result: String) -> void:
	if not session.active: return
	# A reopened menu can receive the invite acknowledgement while its
	# withdrawal is still in flight. Never present that trade for editing.
	if state.get("inviter", false) and state.get("token") != trade_state.get("token"):
		if state.get("invite_id", "") != outgoing_invite_id: return
		outgoing_invite_id = ""
	trade_state = state
	trade_candidates = candidates
	trade_message = result
	trade_pending = false


## A request slow enough that menus lock their controls and say so.
func station_waiting() -> bool:
	return station_pending and Time.get_ticks_msec() - station_sent >= WAIT_NOTICE


func request_station(action: String, subject: String, ship: String = "", slot: String = "") -> void:
	if station_pending or inventory.is_empty() or not session.active:
		return
	station_pending = true
	station_action = action
	station_request.rpc_id(1, int(inventory["revision"]) + 1, action, subject, ship, slot, int(session.sector.player.get_meta("life", 0)))


@rpc("any_peer", "call_remote", "reliable")
func station_request(sequence: int, action: String, subject: String, ship: String, slot: String, life: int) -> void:
	if not session.active or not multiplayer.is_server() or not session.sector.dedicated_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not records.has(id) or not session.pilot_ids.has(id):
		return
	# Over budget, reply without touching the store, so no sequence is consumed.
	if not budget.allow(id):
		station_busy.rpc_id(id)
		return
	desk.station_request(id, sequence, action, subject, ship, slot, life)


func publish_inventory(id: int, result: String = "") -> void:
	desk.publish_inventory(id, result)


# Rejection makes no change to the ledger. Sending the full fitting, chart and
# Foundry snapshot for each refused request can bury the next valid purchase.
@rpc("authority", "call_remote", "reliable")
func station_busy() -> void:
	if session.active:
		finish_station_request(RequestBudget.BUSY)


func finish_station_request(result: String) -> void:
	if station_action == "configure_extra":
		session.sector.notify(result)
	station_action = ""
	station_pending = false
	station_message = result


@rpc("authority", "call_remote", "reliable")
func station_result(data: Dictionary, result: String, test_credits_allowed: bool = false, holds: Dictionary = {}, credits: int = -1, ammo: Dictionary = {}, sequence: int = -1, boosts: Dictionary = {}, lab: Dictionary = {}) -> void:
	if session.active:
		var new_revision := int(data["revision"]) > int(inventory.get("revision", -1))
		var changed_contacts: bool = data.get("expedition") != inventory.get("expedition") or data.get("side_quests") != inventory.get("side_quests")
		if changed_contacts and is_instance_valid(session.sector.hud):
			session.sector.hud.navigation.contact_cache_map = -1
		inventory = data
		if new_revision or sequence >= boost_sequence:
			session.sector.player.resource_boosts = boosts.duplicate(true)
			boost_sequence = maxi(boost_sequence, sequence)
		session.sector.player.laser_count = Equipment.stats(data)["laser_count"]
		if not ammo.is_empty():
			# A delayed purchase reply must not restore ammunition spent afterward.
			if sequence >= ammo_sequence:
				session.sector.player.ammo = ammo.duplicate()
				ammo_sequence = sequence
		if not holds.is_empty():
			session.sector.cargo = holds[data["active_ship"]].duplicate()
			session.sector.cargo_capacity = CargoResources.capacity(data)
		# A reply can include a transaction after the snapshot at this same tick.
		if credits >= 0 and sequence >= wallet_sequence:
			session.sector.credits = credits
			wallet_sequence = sequence
		preview_tools_available = test_credits_allowed
		# Loot, rewards and Skylab ticks can publish inventory while the station
		# is still processing an action. A station action always has a reply message.
		# A solicited Skylab snapshot can still complete with an empty message.
		if not result.is_empty() or (station_pending and station_action.is_empty()):
			# Purchases have a separate reliable receipt. For fitting and gate
			# actions, require a solicited reply with a committed revision.
			if station_pending and new_revision and station_action in ["fit", "switch_ship", "configure_extra", "gate_assemble", "gate_signal", "side_quest"] and session.sector.audio != null:
				session.sector.audio.play_ui("ui_confirm")
			finish_station_request(result)
		if not lab.is_empty():
			lab_snapshot = lab
			if is_instance_valid(session.sector.skylab_menu):
				session.sector.skylab_menu.received()


func request_lab(action: String = "snapshot", payload: Dictionary = {}) -> void:
	if not session.active or session.sector.dedicated_server or multiplayer.is_server() or inventory.is_empty() or station_pending:
		return
	station_pending = true
	station_action = ""
	skylab_request.rpc_id(1, int(inventory["revision"]) + 1, action, payload)


@rpc("any_peer", "call_remote", "reliable")
func skylab_request(sequence: int, action: String, payload: Dictionary) -> void:
	if not session.active or not multiplayer.is_server() or not session.sector.dedicated_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not records.has(id) or not session.pilot_ids.has(id):
		return
	if not budget.allow(id):
		station_busy.rpc_id(id)
		return
	desk.skylab_request(id, sequence, action, payload)


func sync_lab_accounts() -> void:
	desk.sync_lab_accounts()


func advance_labs() -> void:
	desk.advance_labs()


func boost_state(data: Dictionary, sequence: int, revision: int) -> void:
	# Owner world snapshots carry boosts. Reliable station replies supersede
	# older snapshots, including those from another hull.
	if session.active and sequence > boost_sequence and revision == int(inventory.get("revision", -1)):
		boost_sequence = sequence
		session.sector.player.resource_boosts = data.duplicate(true)

func collect_loot() -> void:
	if not multiplayer.is_server():
		return
	var next := cargo_holds.duplicate(true)
	var changed: Dictionary[int, Dictionary] = {}
	var notices: Dictionary[int, Dictionary] = {}
	var saved: Dictionary = {}
	# Parts collected per pilot, keyed by gate ID, and those recovered on each
	# gate's operation map, which advance its operation.
	var parts: Dictionary[int, Dictionary] = {}
	var qualifying: Dictionary[int, Dictionary] = {}
	for drop_id: int in session.sector.loot.drops:
		var drop: Dictionary = session.sector.loot.drops[drop_id].duplicate(true)
		# Gate parts need no cargo space. Each gate's collectors take what their
		# stock can hold, counting parts already assigned in this pass; any
		# remainder stays in the box rather than being clamped away.
		var boxed: Dictionary = drop.get("parts", {})
		var left := {}
		var taken_any := false
		for gate_id: String in boxed:
			var remaining := int(boxed[gate_id])
			var qualifies := int(drop.get("map", 0)) == int(GalaxyGates.info(gate_id)["signal"]["map"])
			for carrier: int in part_collectors(drop, gate_id):
				var held := int(parts[carrier].get(gate_id, 0)) if parts.has(carrier) else 0
				var room: int = GalaxyGates.MAX_PARTS - int(GalaxyGates.state(session.store.pilots[session.pilot_ids[carrier]]["equipment"], gate_id)["parts"]) - held
				var take: int = mini(remaining, room)
				if take <= 0:
					continue
				if not parts.has(carrier):
					parts[carrier] = {}
					qualifying[carrier] = {}
				parts[carrier][gate_id] = held + take
				if qualifies:
					qualifying[carrier][gate_id] = int(qualifying[carrier].get(gate_id, 0)) + take
				remaining -= take
				taken_any = true
				if remaining == 0:
					break
			if remaining > 0:
				left[gate_id] = remaining
		if taken_any:
			if left.is_empty():
				drop.erase("parts")
			else:
				drop["parts"] = left
			changed[drop_id] = {} if drop["resources"].is_empty() and left.is_empty() else drop
		var candidates: Array[int] = []
		for id: int in records:
			var ship := session.ships[id]
			var equipment := session.store.pilots[session.pilot_ids[id]]["equipment"] as Dictionary if session.sector.dedicated_server else Equipment.starter()
			if ship.map_id == int(drop.get("map", 0)) and not ship.get_meta("docked", false) and ship.alive and ship.position.distance_to(drop["position"]) <= ResourceLoot.PICKUP_RADIUS and CargoResources.units(next[id][equipment["active_ship"]]) < CargoResources.capacity(equipment):
				candidates.append(id)
		candidates.sort_custom(func(a: int, b: int) -> bool:
			var da := session.ships[a].position.distance_squared_to(drop["position"])
			var db := session.ships[b].position.distance_squared_to(drop["position"])
			return a < b if is_equal_approx(da, db) else da < db)
		for id: int in candidates:
			var equipment := session.store.pilots[session.pilot_ids[id]]["equipment"] as Dictionary if session.sector.dedicated_server else Equipment.starter()
			var taken := CargoResources.collect(next[id][equipment["active_ship"]], drop["resources"], CargoResources.capacity(equipment))
			if taken.is_empty():
				continue
			changed[drop_id] = {} if drop["resources"].is_empty() and not drop.has("parts") else drop
			var extra := CargoResources.collect_bonus(next[id][equipment["active_ship"]], taken, Research.bonus(equipment, "loot"), CargoResources.capacity(equipment))
			for resource: String in extra:
				taken[resource] += extra[resource]
			if not notices.has(id):
				notices[id] = {}
			for resource: String in taken:
				notices[id][resource] = int(notices[id].get(resource, 0)) + taken[resource]
			if session.sector.dedicated_server:
				saved[session.pilot_ids[id]] = next[id]
	if notices.is_empty() and parts.is_empty():
		return
	var gates := {}
	var balances := {}
	var research := {}
	# results[pilot][gate] holds each gate's collection result.
	var results: Dictionary[int, Dictionary] = {}
	for id: int in parts:
		var pilot_id: String = session.pilot_ids[id]
		var equipment: Dictionary = session.store.pilots[pilot_id]["equipment"]
		var next_gates := GalaxyGates.states(equipment).duplicate(true)
		var credits := int(records[id]["credits"])
		var earned := 0
		results[id] = {}
		for gate_id: String in parts[id]:
			var result := GalaxyGates.collect(GalaxyGates.state(equipment, gate_id), gate_id, parts[id][gate_id], int(qualifying[id].get(gate_id, 0)))
			results[id][gate_id] = result
			next_gates[gate_id] = result["gates"]
			credits = mini(PilotStore.MAX_CREDITS, credits + int(result["credits"]))
			earned += int(result["research"])
		gates[pilot_id] = next_gates
		if credits != int(records[id]["credits"]):
			balances[pilot_id] = credits
		if earned > 0:
			research[pilot_id] = earned
	# All nearby pickups commit once, before removing a single unit or part from space.
	if session.sector.dedicated_server and not session.store.commit(balances, {}, saved, {}, {}, research, {}, gates):
		session.stop_for_save_failure()
		return
	cargo_holds = next
	for drop_id: int in changed:
		session.sector.loot.change(drop_id, changed[drop_id])
	for id: int in results:
		if balances.has(session.pilot_ids[id]):
			records[id]["credits"] = balances[session.pilot_ids[id]]
		# Use the ore notice below when the same pilot also collected resources.
		var cue := "" if notices.has(id) else "cargo"
		for gate_id: String in results[id]:
			var result: Dictionary = results[id][gate_id]
			var definition := GalaxyGates.info(gate_id)
			var count: int = parts[id][gate_id]
			message(id, "Collected %d %s part%s. %d / %d toward the gate." % [count, definition["faction"] + " gate", "" if count == 1 else "s", int(result["gates"]["parts"]), definition["parts_required"]], cue)
			cue = ""
			if result["completed"]:
				var operation: Dictionary = definition["signal"]
				message(id, "%s: %s %s and +%d gate parts." % [Story.CONTACTS[operation["contact"]]["call"], operation["done"], Story.reward_text(result["credits"], result["research"]), int(operation["parts"])])
		publish_inventory(id)
	for id: int in notices:
		message(id, "Collected " + CargoResources.describe(notices[id]), "cargo")
		if session.sector.dedicated_server and not advance_story(id, "collect", CargoResources.units(notices[id])):
			return
		if session.sector.dedicated_server:
			var equipment: Dictionary = session.store.pilots[session.pilot_ids[id]]["equipment"]
			cargo_result.rpc_id(id, next[id][equipment["active_ship"]], CargoResources.capacity(equipment))
		elif id == 1:
			session.sector.cargo = next[id]["starter"].duplicate()
		else:
			cargo_result.rpc_id(id, next[id]["starter"])


# Living pilots within pickup range who may take one gate's parts from a box,
# in priority order. Pilots running that gate's operation come first when the
# box lies on its operation map, so its guaranteed parts reach them even in a
# box shared with other gates' parts; otherwise nearer pilots win, with ties in
# peer-ID order.
func part_collectors(drop: Dictionary, gate_id: String) -> Array[int]:
	var result: Array[int] = []
	if int(drop.get("parts", {}).get(gate_id, 0)) <= 0 or not session.sector.dedicated_server:
		return result
	var operation_map := int(drop.get("map", 0)) == int(GalaxyGates.info(gate_id)["signal"]["map"])
	var ranks: Dictionary[int, Vector2] = {}
	for id: int in records:
		var ship := session.ships[id]
		if ship.map_id != int(drop.get("map", 0)) or ship.get_meta("docked", false) or not ship.alive:
			continue
		var distance := ship.position.distance_to(drop["position"])
		if distance > ResourceLoot.PICKUP_RADIUS:
			continue
		var running := operation_map and GalaxyGates.signal_active(GalaxyGates.state(session.store.pilots[session.pilot_ids[id]]["equipment"], gate_id))
		ranks[id] = Vector2(0.0 if running else 1.0, distance)
		result.append(id)
	result.sort_custom(func(a: int, b: int) -> bool:
		return a < b if ranks[a].is_equal_approx(ranks[b]) else ranks[a] < ranks[b])
	return result


# Parts carried by a destroyed alien, per gate. A gate's operation guarantees one
# on its map when any contributing pilot has that operation active.
func roll_gate_parts(alien: Alien) -> Dictionary:
	if not session.sector.dedicated_server:
		return {}
	var guaranteed := []
	for gate_id: String in GalaxyGates.ORDER:
		if alien.map_id != int(GalaxyGates.info(gate_id)["signal"]["map"]):
			continue
		for id: int in alien.contributors:
			if GalaxyGates.signal_active(GalaxyGates.state(session.store.pilots[session.pilot_ids[id]]["equipment"], gate_id)):
				guaranteed.append(gate_id)
				break
	return GalaxyGates.roll_parts(alien.kind, part_rng, guaranteed)


@rpc("authority", "call_remote", "reliable")
func gate_state(data: Dictionary) -> void:
	gate_summary = data
	gate_summary["received"] = Time.get_ticks_msec()
	if not multiplayer.is_server():
		session.sector.open_rift = int(data.get("map", -1)) if data.get("open", false) else -1
	if not session.sector.dedicated_server:
		session.sector.refresh_rift()

@rpc("authority", "call_remote", "reliable")
func assault_state(data: Dictionary) -> void:
	if not session.active or session.sector.dedicated_server:
		return
	data["received"] = Time.get_ticks_msec()
	assault_summary = data
	if not data["active"]:
		StationAssault.clear_slots(session.sector)
	scale_flagship()
	if is_instance_valid(session.sector.assault_view):
		session.sector.assault_view.observe(data)


## The command ship's health depends on the pilots its wave was sized for.
func scale_flagship() -> void:
	var boss: Dictionary = assault_summary.get("boss", {})
	var alien: Alien = session.sector.world_aliens.get(StationAssault.FIRST_SLOT)
	if alien != null and not boss.is_empty():
		alien.max_hull = boss["hull"]
		alien.max_shield = boss["shield"]


@rpc("authority", "call_remote", "reliable")
func cargo_result(hold: Dictionary, capacity: int = 400) -> void:
	if session.active:
		session.sector.cargo = hold
		session.sector.cargo_capacity = capacity

@rpc("authority", "call_remote", "reliable")
func loot_changed(id: int, data: Dictionary, visit: int = -1) -> void:
	if session.active and session.receives_map(visit):
		session.sector.loot.apply_drop(id, data)

@rpc("authority", "call_remote", "reliable")
func loot_state(drops: Dictionary, visit: int = -1) -> void:
	if session.active and session.receives_map(visit):
		session.sector.loot.clear()
		for id: int in drops:
			if int(drops[id].get("map", 0)) == session.sector.map_id:
				session.sector.loot.apply_drop(id, drops[id])
