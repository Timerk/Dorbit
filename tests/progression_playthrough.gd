extends "res://tests/offline_economy_test.gd"
## Opt-in solo flight from a new offline save. The pilot sees client state only.
## Server state is read for evidence and assertions, never to fly or earn credits.

var pilot: Sector
var started: int
var start_frame: int
var limit := 2700
var trips := 0
var deaths := 0
var stage := "start"
var affordable := false
var elapsed := 0.0
var next_sample := 15.0
var reason := ""


func _initialize() -> void:
	# Keep production request budgets enabled, unlike the fast network fixtures.
	if not TestProfile.guard(self):
		return
	if FileAccess.file_exists(save_path()):
		printerr("Progression needs a fresh profile. Refusing to open an existing pilot.")
		quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			limit = int(arg.get_slice("=", 1))
	run.call_deferred()


func event(action: String, data: Dictionary = {}) -> void:
	if started and stage != "reload":
		elapsed = (Time.get_ticks_msec() - started) / 1000.0
	var row := {"event": action, "stage": stage, "seconds": snappedf(elapsed, 0.001),
		"trip": trips, "deaths": deaths, "credits": pilot.credits, "kills": pilot.kills,
		"cargo_cr": CargoResources.value(pilot.cargo), "hull": roundi(pilot.player.hull),
		"position": str(pilot.player.position)}
	row.merge(data)
	print("PROGRESSION ", JSON.stringify(row))


func run() -> void:
	pilot = make_offline("Progression")
	if not await wait_until(docked.bind(pilot), 15.0) or not pilot.session.local_authority.saving():
		reason = "Could not start a saving offline pilot"
	else:
		pilot.main_menu.set_wingman(false)
		var server := pilot.session.local_authority.server
		await wait_until(func(): return server.wingman.leader_id == 0)
		if (server.wingman.leader_id != 0 or not pilot.preflight or pilot.credits != 0
				or not pilot.cargo.is_empty() or not pilot.active_contracts.is_empty()
				or pilot.session.combat.inventory["items"] != Equipment.starter()["items"]):
			reason = "Expected a new solo pilot at Outpost 01"
		else:
			server.session.ships[pilot.multiplayer.get_unique_id()].fired.connect(on_shot)
			started = Time.get_ticks_msec()
			start_frame = Engine.get_physics_frames()
			event("ready", {"spawn_seed": str(server.spawn_rng.seed), "price": laser_price,
				"physics_hz": Engine.physics_ticks_per_second,
				"engine": Engine.get_version_info()["string"], "items": pilot.session.combat.inventory["items"]})
			await play()
	Input.action_release("forward")
	if not reason.is_empty():
		event("failed", {"reason": reason, "message": pilot.session.combat.station_message,
			"weapon": pilot.weapon_status, "autopilot": pilot.autopilot.status})
	check(reason.is_empty(), reason)
	await close_offline(pilot)
	finish()


func play() -> void:
	while reason.is_empty():
		stage = "outpost"
		if not pilot.cargo.is_empty():
			var proceeds := CargoResources.value(pilot.cargo)
			var balance := pilot.credits
			if not await station("sell", pilot.session.combat.request_station.bind("sell", "all")):
				return
			if not pilot.cargo.is_empty() or pilot.credits != balance + proceeds:
				reason = "Sale did not pay the cargo value exactly once"
				return
			event("sold", {"income": proceeds})
		if pilot.credits >= laser_price:
			await upgrade()
			return
		if pilot.player.hull < pilot.player.max_hull and not pilot.preflight:
			var cost := pilot.repair_cost()
			var balance := pilot.credits
			pilot.request_repair()
			if not await wait_until(func(): return pilot.player.hull == pilot.player.max_hull) or pilot.credits != balance - cost:
				reason = "Repair did not restore hull for the quoted price"
				return
			event("repaired", {"cost": cost})
		trips += 1
		if pilot.active_contracts.is_empty():
			pilot.session.combat.request_contract("accept", "scout")
			if not await wait_until(func(): return pilot.active_contracts.has("scout")):
				reason = "Scout contract was not accepted"
				return
			event("accepted")
		if pilot.preflight:
			pilot.session.launch()
			if not await wait_until(func(): return not pilot.preflight):
				reason = "Launch failed"
				return
			event("launched")
		await fly_trip()


func station(action: String, request: Callable) -> bool:
	var combat := pilot.session.combat
	var revision: int = combat.inventory["revision"]
	request.call()
	if not combat.station_pending:
		reason = "Client blocked " + action
		return false
	if not await wait_until(func(): return not combat.station_pending) or combat.inventory["revision"] != revision + 1:
		reason = action + " failed: " + combat.station_message
		return false
	return true


func observe_clock() -> void:
	elapsed = (Time.get_ticks_msec() - started) / 1000.0
	if elapsed >= limit:
		reason = "Time limit reached"
	elif not pilot.session.active or not pilot.session.local_authority.running():
		reason = "Offline session ended"
	if not affordable and pilot.credits >= laser_price:
		affordable = true
		event("affordable")
	if elapsed >= next_sample:
		next_sample += 15.0
		event("sample", {"weapon": pilot.weapon_status, "autopilot": pilot.autopilot.status})


func fly_trip() -> void:
	stage = "search"
	event("departed")
	var target: Alien
	var kills := pilot.kills
	var balance := pilot.credits
	var story_step: int = pilot.story_state()["step"]
	var contract: Dictionary = pilot.active_contracts["scout"]
	var cargo := CargoResources.units(pilot.cargo)
	var last_progress := elapsed
	while reason.is_empty():
		await physics_frame
		observe_clock()
		if not reason.is_empty():
			return
		if elapsed - last_progress > 120.0:
			reason = "No flight progress for two minutes"
			return
		# A route can cross a story site on the way to a Scout. Attribute only
		# a confirmed step's published reward, even if a kill shares the tick.
		var payout := {}
		var current_step: int = pilot.story_state()["step"]
		if current_step != story_step:
			if current_step != story_step + 1 or Story.state(ledger(pilot)["equipment"])["step"] != current_step:
				reason = "Unexpected story progress"
				return
			var step := Story.STEPS[story_step]
			payout = {"objective": step["id"], "story_cr": step["credits"], "income": step["credits"]}
			balance += int(step["credits"])
			story_step = current_step
		if not pilot.player.alive:
			Input.action_release("forward")
			deaths += 1
			var fee := mini(balance, Sector.RESPAWN_FEE)
			payout["cost"] = fee
			event("destroyed", payout)
			if not await wait_until(func(): return pilot.player.alive):
				reason = "Rescue failed"
			elif pilot.credits != balance - fee:
				reason = "Unexpected recovery fee"
			else:
				event("rescued")
			return
		if pilot.kills > kills:
			var completed: bool = contract["progress"] + 1 == contract["required"]
			var reward: int = Alien.TYPES["Scout"]["reward"] + (contract["reward"] if completed else 0)
			var next: Dictionary = pilot.active_contracts.get("scout", {})
			if (pilot.kills != kills + 1 or pilot.credits != balance + reward
					or completed != next.is_empty() or (not completed and next["progress"] != contract["progress"] + 1)):
				reason = "Unexpected Scout reward or contract progress"
				return
			contract = next
			balance = pilot.credits
			kills = pilot.kills
			payout["income"] = reward + int(payout.get("story_cr", 0))
			payout.merge({"scout": target.alien_id, "completed": completed})
			event("kill", payout)
			stage = "pickup"
			last_progress = elapsed
		elif not payout.is_empty():
			if pilot.credits != balance:
				reason = "Unexpected story reward"
				return
			event("story_reward", payout)
		if stage == "pickup":
			if CargoResources.units(pilot.cargo) > cargo:
				cargo = CargoResources.units(pilot.cargo)
				Input.action_release("forward")
				event("pickup", {"cargo": pilot.cargo})
				last_progress = elapsed
				if pilot.active_contracts.is_empty() or pilot.credits + CargoResources.value(pilot.cargo) >= laser_price:
					stage = "return"
					pilot.hud.navigation.choose_contact("station")
					pilot.autopilot.toggle()
					event("returning")
				else:
					stage = "search"
			elif not pilot.loot.drops.is_empty():
				# A box from before a rescue may still be visible.
				steer(pilot.loot.drops[pilot.loot.drops.keys().max()]["position"], true)
		elif stage == "return":
			# The predicted ship brakes before the server sees the final inputs.
			if pilot.repair_blocker().is_empty() and pilot.player.velocity.length() < 1.0:
				pilot.autopilot.cancel()
				await settle(0.25)
				event("returned")
				return
		elif stage == "search":
			target = nearest_scout()
			if target != null:
				pilot.select_target(target)
				pilot.auto_fire = true
				pilot.autopilot.toggle()
				stage = "approach"
				event("target", {"scout": target.alien_id, "location": str(target.position)})
		elif stage in ["approach", "combat"]:
			if not target.available():
				stage = "search"
			elif pilot.player.position.distance_to(target.position) < 160.0:
				pilot.autopilot.cancel()
				steer(target.position, false)
			elif not pilot.autopilot.enabled:
				pilot.autopilot.toggle()


func on_shot(_from: Vector3, _to: Vector3, _hostile: bool) -> void:
	if stage == "approach":
		stage = "combat"
		event("first_shot")


func nearest_scout() -> Alien:
	var best: Alien
	var distance := INF
	for enemy: Alien in pilot.aliens.values():
		if enemy.kind != "Scout" or not pilot.target_available(enemy):
			continue
		var candidate := pilot.player.position.distance_to(enemy.position)
		if candidate < distance:
			best = enemy
			distance = candidate
	return best


## Face the selected contact. Loot has no autopilot waypoint, so fly the last
## leg with ordinary thrust and brake inside the collection radius.
func steer(point: Vector3, collect: bool) -> void:
	var player := pilot.player
	var offset := point - player.position
	var direction := offset.normalized()
	player.turn_toward(Vector3(asin(direction.y), atan2(-direction.x, -direction.z), 0), 1.0 / Engine.physics_ticks_per_second)
	if collect and offset.length() > ResourceLoot.PICKUP_RADIUS * 0.6 and -player.global_basis.z.dot(direction) > 0.95:
		Input.action_press("forward", minf(1.0, offset.length() / 35.0))
	else:
		Input.action_release("forward")


func upgrade() -> void:
	observe_clock()
	if not reason.is_empty():
		return
	stage = "upgrade"
	var expected := progress()
	expected["credits"] -= laser_price
	if not await station("buy", pilot.shop.purchase.bind("laser")):
		return
	var inventory: Dictionary = pilot.session.combat.inventory["items"]
	var added := inventory.keys().filter(func(key): return not expected["items"].has(key))
	if added.size() != 1:
		reason = "Expected one new item"
		return
	var item: String = added[0]
	expected["items"][item] = {"model": "laser", "ship": "", "slot": ""}
	if not matches_progress(expected):
		reason = "Expected exactly one Tern I in storage and one debit"
		return
	event("bought", {"item": item, "cost": laser_price})
	if not await station("fit", pilot.equipment_menu.move_item.bind(item, "laser2")):
		return
	observe_clock()
	if not reason.is_empty():
		return
	expected["items"][item] = {"model": "laser", "ship": expected["ship"], "slot": "laser2"}
	if not matches_progress(expected):
		reason = "Fitting or ledger mismatch"
		return
	event("fitted", {"item": item, "progress": expected, "physics_frames": Engine.get_physics_frames() - start_frame})
	stage = "reload"
	await close_offline(pilot)
	pilot = make_offline("Reload")
	if (not await wait_until(docked.bind(pilot), 15.0)
			or not pilot.session.local_authority.saving() or not matches_progress(expected)):
		reason = "Progress changed after server restart"
		return
	event("verified", {"progress": progress()})


func progress() -> Dictionary:
	return {"credits": pilot.credits, "contracts": pilot.active_contracts, "cargo": pilot.cargo,
		"story": pilot.story_state(),
		"ship": pilot.session.combat.inventory["active_ship"],
		"items": pilot.session.combat.inventory["items"]}.duplicate(true)


func matches_progress(expected: Dictionary) -> bool:
	var record := ledger(pilot)
	var ship: String = record["equipment"]["active_ship"]
	var saved := {"credits": record["credits"], "contracts": record["contracts"],
		"story": Story.state(record["equipment"]),
		"cargo": record["cargo"][ship], "ship": ship, "items": record["equipment"]["items"]}
	var combat := pilot.session.local_authority.server.session.combat
	var live: Dictionary = combat.records[pilot.multiplayer.get_unique_id()]
	if (progress() != expected or saved != expected or live["credits"] != expected["credits"]
			or live["contracts"] != expected["contracts"]):
		event("mismatch", {"expected": expected, "client": progress(), "ledger": saved,
			"server_credits": live["credits"], "server_contracts": live["contracts"]})
		return false
	return true
