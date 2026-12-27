extends "res://tests/hunting_contracts_test.gd"
## The recurring station assault: scaling, warning, waves, boss phases, shared
## rewards, defeat and recovery, absence, reconnects, restart, preview access,
## recruits and the offline mode.

const ALPHA := 0


func run_rules() -> void:
	check(Story.chapter_start(2) == 16, "Defense opens after the introductory chapters")
	for index in StationAssault.WAVES.size():
		for count in [1, 2, 3, 5, 10]:
			var counts := StationAssault.wave_counts(index, count)
			for kind: String in counts:
				check(int(counts[kind]) >= int(StationAssault.WAVES[index]["units"][kind]) and int(counts[kind]) <= int(StationAssault.POOL[kind]), "Wave %d fits its %s slots for %d pilots" % [index + 1, kind, count])
		check(StationAssault.wave_counts(index, 5) == StationAssault.wave_counts(index, 10), "Wave size stops growing at five pilots")
	check(StationAssault.wave_counts(0, 1) == {"Scout": 3} and StationAssault.wave_counts(0, 3) == {"Scout": 6}, "The opening wave doubles for three pilots")
	check(StationAssault.boss_scale(1) == 1.0 and StationAssault.boss_scale(5) == 4.0 and StationAssault.boss_scale(10) == 4.0, "Boss durability is capped at five pilots")
	check(StationAssault.drone_count(5) <= StationAssault.POOL[StationAssault.DRONE], "Shield drones fit their slots")
	check(is_equal_approx(StationAssault.WAVES.reduce(func(sum: float, wave: Dictionary) -> float: return sum + wave["weight"], 0.0), 1.0), "Wave credit adds up to a full reward")
	check(StationAssault.reward_for(1.0, true)["credits"] == 60000 and StationAssault.reward_for(1.0, false) == {"credits": 15000, "research": 0, "x4": 0, "item": ""}
		and StationAssault.reward_for(0.0, true).is_empty(), "Rewards follow contribution and outcome")
	var seen := {}
	for kind: String in StationAssault.POOL:
		check(kind in [StationAssault.BOSS, StationAssault.DRONE, "Scout", "Sentinel", "Heavy"] and CargoResources.LOOT.has(kind), "%s is a normal-map attacker with loot" % kind)
		for id in StationAssault.slots(kind):
			check(not seen.has(id) and StationAssault.slot_kind(id) == kind, "Slot %d has one kind" % id)
			seen[id] = true
	check(StationAssault.slot_kind(19).is_empty() and StationAssault.slot_kind(20 + seen.size()).is_empty(), "Only assault identities map to attackers")
	for spec in StationAssault.EMITTERS:
		var distance: float = (spec["position"] as Vector3).distance_to(Sector.STATION_POSITION)
		check(distance > SectorMaps.PROTECTION_RADIUS + StationAssault.REPAIR_RADIUS, "Emitter %s lies outside the protected zone" % spec["name"])


func seed_step(server: Sector, client: Sector, step: int) -> void:
	var next := server.session.store.pilots.duplicate(true)
	next[pilot_key(server, client)]["equipment"]["story"] = {"step": step, "progress": 0}
	check(server.session.store.persist(next), "Seed story step %d" % step)


func pilot_key(server: Sector, client: Sector) -> String:
	return server.session.pilot_ids[client.multiplayer.get_unique_id()]


func ship_of(server: Sector, client: Sector) -> Pilot:
	return server.session.ships[client.multiplayer.get_unique_id()]


## Parks a pilot by an emitter, outside the protected zone.
func defend(server: Sector, client: Sector) -> void:
	var ship := ship_of(server, client)
	ship.position = StationAssault.EMITTERS[ALPHA]["position"] + Vector3(0, 30, -20)
	ship.velocity = Vector3.ZERO


func slay(alien: Alien, ship: Pilot, share: float = 1.0) -> void:
	alien.take_damage((alien.max_hull + alien.max_shield) * share + (1.0 if share >= 1.0 else 0.0), ship)


func units(assault: StationAssault, role: String = "") -> Array:
	return assault.units.values().filter(func(unit: Dictionary) -> bool: return unit["alien"].alive and (role.is_empty() or unit["role"] == role)).map(func(unit: Dictionary) -> Alien: return unit["alien"])


## Destroys the whole current wave through the boss's phases with one pilot.
func clear(server: Sector, client: Sector) -> void:
	var assault := server.session.combat.assault
	var ship := ship_of(server, client)
	for alien: Alien in units(assault):
		if alien.kind != StationAssault.BOSS:
			slay(alien, ship)
	var boss := assault.flagship()
	if boss != null:
		slay_flagship(assault, ship)
	assault.tick(0.1)


func slay_flagship(assault: StationAssault, ship: Pilot) -> void:
	var boss := assault.flagship()
	boss.take_damage(boss.shield, ship)
	assault.tick(0.01)
	for drone: Alien in units(assault, "drone"):
		slay(drone, ship)
	assault.tick(0.01)
	boss.take_damage(boss.hull + 1.0, ship)


func start_first(server: Sector) -> void:
	var assault := server.session.combat.assault
	assault.start()
	assault.tick(StationAssault.WARNING)
	assault.tick(0.01)


func summary(client: Sector) -> Dictionary:
	return client.session.combat.assault_summary


func run() -> void:
	run_rules()
	var server := make_sector("AssaultServer", true, CONTRACT_PORT)
	var pilot := make_sector("AssaultPilot")
	var partner := make_sector("AssaultPartner")
	var recruit := make_sector("AssaultRecruit")
	await connect_pilot(pilot, 0)
	await connect_pilot(recruit, 2)
	if server.session.ships.size() != 2:
		check(false, "Assault pilots authenticate")
		finish()
		return
	await recruits_checks(server, pilot, recruit)
	await victory_checks(server, pilot, partner, recruit)
	await defeat_checks(server, pilot, partner, recruit)
	await absence_checks(server, pilot, partner, recruit)
	await preview_checks(server, pilot, recruit)
	await restart_checks(server, pilot)
	for client: Sector in [pilot, partner, recruit]:
		if client.session.active:
			client.session.disconnect_session("Offline checks")
	await offline_checks()
	finish()


func recruits_checks(server: Sector, pilot: Sector, recruit: Sector) -> void:
	var assault := server.session.combat.assault
	assault.tick(StationAssault.FIRST_DELAY * 2.0)
	check(not assault.active(), "New pilots alone never bring an assault")
	# Chapter 2 ends by commissioning the Aegis hub, which brings the first assault.
	seed_step(server, pilot, 21)
	server.construction = Expedition.stages(server.session.store.pilots)
	assault.tick(StationAssault.FIRST_DELAY * 2.0)
	check(not assault.active() and assault.timer == StationAssault.FIRST_DELAY, "No assault begins before the outpost's hub is commissioned")
	seed_step(server, pilot, 22)
	server.construction = Expedition.stages(server.session.store.pilots)
	check(server.construction[0] >= 2, "Finishing Chapter 2 commissions the outpost")
	assault.tick(StationAssault.FIRST_DELAY - 1.0)
	check(not assault.active(), "The first assault leaves twenty minutes of eligible flying")
	server.session.combat.gate.active = true
	assault.tick(10.0)
	check(not assault.active(), "No assault begins while a galaxy gate run is open")
	server.session.combat.gate.active = false
	recruit.toast = ""
	assault.tick(1.1)
	check(assault.phase == "warning" and assault.clock == StationAssault.WARNING, "The assault opens with its warning")
	check(await wait_until(func(): return StationAssault.involved(summary(pilot)) and summary(recruit).get("active", false)), "Clients receive the warning")
	check(not StationAssault.involved(summary(recruit)) and StationAssault.notice(summary(recruit)).is_empty(), "A recruit gets no event interface")
	check(await wait_until(func(): return recruit.toast.contains("recruits alone")), "A recruit is told to carry on")
	check(StationAssault.notice(summary(pilot)).contains("under attack in") and StationAssault.countdown(summary(pilot)) > 170.0, "The station console counts down for defenders")
	check(AssaultHud.headline(summary(pilot)).begins_with("FIRST WAVE IN"), "The flight HUD counts down for defenders")
	check(AssaultHud.showing(pilot) and not AssaultHud.showing(recruit), "Only defenders get the assault plate")
	pilot.map_id = 1
	check(not AssaultHud.showing(pilot) and AssaultHud.away_notice(pilot).contains("ASSAULT IN"), "Defenders on other maps get one line instead")
	pilot.map_id = 0
	check(summary(pilot)["lanes"].size() == 1, "The warning marks the first attack direction")
	check(pilot.hud.navigation.build_contacts().filter(func(contact: Dictionary) -> bool: return str(contact["key"]).begins_with("emitter")).size() == 3
		and recruit.hud.navigation.build_contacts().all(func(contact: Dictionary) -> bool: return not str(contact["key"]).begins_with("emitter")), "Only defenders get emitter contacts")
	var page := pilot.hud.navigation.overview
	for contact in pilot.hud.navigation.build_contacts():
		if str(contact["key"]).begins_with("emitter"):
			page.describe(contact)
			check(HudPalette.contact_kind(contact) == "goal" and page.readout.kind == "goal" and AssaultHud.emitter_strength(pilot, contact["key"]) == "100%", "The map lists %s as an objective, not a gate" % contact["name"])
	check(pilot.assault_view.emitters.size() == 3 and server.assault_view == null, "Clients build the emitters; the server builds no visuals")
	defend(server, pilot)
	defend(server, recruit)
	assault.tick(StationAssault.WARNING)
	assault.tick(0.01)
	check(assault.phase == "fighting" and assault.pilots == 1, "A recruit nearby does not size the wave")
	var novice := ship_of(server, recruit)
	var hunter: Alien = units(assault, "hunter")[0]
	novice.position = hunter.position + Vector3(0, 0, 40)
	ship_of(server, pilot).position = Sector.SPAWN_POSITION
	check(server.session.combat.choose_target(hunter) == null, "Attackers ignore a recruit beside them")
	ship_of(server, pilot).position = hunter.position + Vector3(0, 0, 120)
	check(server.session.combat.choose_target(hunter) == ship_of(server, pilot), "Attackers engage a defender farther away")
	check(server.session.combat.choose_target(units(assault, "siege")[0]) == null, "Siege craft leave pilots alone until hit")
	check(hunter.attack.pilots(hunter) == [ship_of(server, pilot)], "A telegraphed attack aimed at a defender passes a recruit in its way")
	hunter.last_attacker = novice
	check(novice in hunter.attack.pilots(hunter), "A recruit who shoots first can be hit back")
	hunter.last_attacker = null
	ship_of(server, pilot).position = Sector.SPAWN_POSITION
	check(SectorMaps.protected(ship_of(server, pilot)) and server.session.combat.choose_target(hunter) == null, "Protected pilots stay safe")
	assault.finish_event("withdrawn")
	assault.close()
	check(assault.timer == StationAssault.RECURRENCE and assault.setback == 0.0 and not assault.active(), "A finished event schedules the next one")


func victory_checks(server: Sector, pilot: Sector, partner: Sector, recruit: Sector) -> void:
	var session := server.session
	var assault := session.combat.assault
	defend(server, pilot)
	start_first(server)
	check(assault.phase == "fighting" and assault.remaining() == 3, "The first wave arrives for one pilot")
	for alien: Alien in units(assault):
		check(alien.position.distance_to(Sector.STATION_POSITION) > StationAssault.STATION_CLEARANCE, "Attackers enter outside the protected zone")
	# Joining late neither grows the current wave nor misses its state.
	await connect_pilot(partner, 1)
	seed_step(server, partner, 18)
	assault.publish()
	check(await wait_until(func(): return StationAssault.involved(summary(partner)) and summary(partner)["phase"] == "fighting"), "A late pilot receives the running wave")
	defend(server, partner)
	assault.tick(0.01)
	check(assault.pilots == 1 and assault.remaining() == 3, "A wave keeps its size when a pilot joins")
	await replicate(server)
	check(partner.world_aliens.has(StationAssault.slots("Scout")[0]) and partner.world_aliens[StationAssault.slots("Scout")[0]].visible, "The late pilot sees the attackers")
	var credits := {}
	for client: Sector in [pilot, partner, recruit]:
		credits[client] = session.store.pilots[pilot_key(server, client)]["credits"]
	clear(server, pilot)
	check(assault.phase == "interval" and assault.credited == {pilot_key(server, pilot): [0]}, "Only the pilot who fought is credited")
	assault.tick(StationAssault.INTERVAL)
	check(assault.wave == 1 and assault.pilots == 2 and assault.lanes.size() == 2, "The next wave counts both pilots and splits its approach")
	# A token hit does not count as contribution.
	var novice := ship_of(server, recruit)
	defend(server, recruit)
	units(assault)[1].take_damage(3000.0, novice)
	check(not assault.dealt.has(pilot_key(server, recruit)), "A recruit's damage earns no event credit")
	var tag: Alien = units(assault)[0]
	tag.take_damage(1.0, ship_of(server, partner))
	clear(server, pilot)
	check(not assault.credited.has(pilot_key(server, partner)), "One stray hit earns no wave credit")
	assault.tick(StationAssault.INTERVAL)
	# Reconnecting keeps the identity's credit.
	await leave(pilot, "Reconnect during an assault")
	clear(server, partner)
	await connect_pilot(pilot, 0)
	check(await wait_until(func(): return StationAssault.involved(summary(pilot)) and int(summary(pilot)["credit"]) == 2), "Reconnecting resumes the pilot's contribution")
	defend(server, pilot)
	assault.tick(StationAssault.INTERVAL)
	var boss := assault.flagship()
	check(boss != null and boss.max_hull == Alien.TYPES["Harbinger"]["hull"] * 1.75 and assault.boss_stage == 1, "The command ship scales with two pilots")
	check(HudPalette.contact_kind({"key": "alien", "ship": boss}) == "heavy", "The command ship uses the heavy map icon")
	await replicate(server)
	check(await wait_until(func(): return partner.world_aliens.has(StationAssault.FIRST_SLOT) and partner.world_aliens[StationAssault.FIRST_SLOT].max_hull == boss.max_hull), "Clients learn the scaled hull")
	var hull := boss.hull
	boss.take_damage(boss.max_shield * 0.5, ship_of(server, pilot))
	assault.tick(30.0)
	check(boss.hull == hull and boss.shield <= boss.max_shield * 0.5 + 1.0, "Shield damage lasts between sorties and protects the hull")
	boss.take_damage(boss.shield, ship_of(server, pilot))
	assault.tick(0.01)
	check(assault.boss_stage == 2 and assault.drones_left() == StationAssault.drone_count(2) and boss.get_meta("barrier"), "Breaking the shield raises the barrier and its drones")
	check(not WingmanBrain.available_enemy(boss), "The AI wingman turns to the drones")
	var before: float = assault.dealt.get(pilot_key(server, pilot), 0.0)
	boss.take_damage(5000.0, ship_of(server, pilot))
	assault.tick(0.01)
	check(boss.hull == hull and boss.shield == boss.max_shield and assault.dealt[pilot_key(server, pilot)] == before, "The barrier absorbs everything and earns nothing")
	for drone: Alien in units(assault, "drone"):
		slay(drone, ship_of(server, partner))
	assault.tick(0.01)
	check(assault.boss_stage == 3 and boss.shield == 0.0 and WingmanBrain.available_enemy(boss), "Losing its drones exposes the command ship")
	await wait_until(func(): return int(summary(pilot).get("boss", {}).get("stage", 0)) == 3)
	check(AssaultHud.headline(summary(pilot)).contains("EXPOSED"), "The HUD names the exposed phase")
	boss.take_damage(boss.hull * 0.5, ship_of(server, pilot))
	boss.take_damage(boss.hull + 1.0, ship_of(server, partner))
	for alien: Alien in units(assault):
		slay(alien, ship_of(server, pilot))
	var paid := {}
	for client: Sector in [pilot, partner, recruit]:
		paid[client] = session.store.pilots[pilot_key(server, client)]["credits"]
	assault.tick(0.1)
	check(assault.phase == "victory" and assault.setback == 0.0, "Destroying the command wave wins")
	var earned := func(client: Sector) -> int: return session.store.pilots[pilot_key(server, client)]["credits"] - paid[client]
	check(earned.call(pilot) == 45000, "Waves 1, 2 and 4 pay three quarters: %d" % earned.call(pilot))
	check(earned.call(partner) == 39000, "Waves 3 and 4 pay 65%%: %d" % earned.call(partner))
	check(earned.call(recruit) == 0, "A recruit who stayed out is unaffected")
	assault.tick(0.1)
	check(earned.call(pilot) == 45000, "The reward is paid once")
	check(await wait_until(func(): return summary(pilot).get("phase", "") == "victory" and not summary(pilot)["reward"].is_empty() and pilot.credits == session.store.pilots[pilot_key(server, pilot)]["credits"]), "The pilot sees the payment")
	assault.tick(StationAssault.AFTERMATH)
	check(not assault.active() and not server.world_aliens.has(StationAssault.FIRST_SLOT), "The aftermath ends and frees the attackers")
	check(await wait_until(func(): return not summary(pilot)["active"] and not pilot.world_aliens.has(StationAssault.FIRST_SLOT)), "Clients free them too")


func defeat_checks(server: Sector, pilot: Sector, partner: Sector, recruit: Sector) -> void:
	var session := server.session
	var assault := session.combat.assault
	defend(server, pilot)
	defend(server, partner)
	start_first(server)
	clear(server, pilot)
	assault.tick(StationAssault.INTERVAL)
	var construction := server.construction.duplicate()
	var pilots := session.store.pilots.duplicate(true)
	# Attackers in position wear down their marked emitters.
	var raider: Alien = units(assault, "siege")[0]
	var unit: Dictionary = assault.units[raider.alien_id]
	raider.position = StationAssault.EMITTERS[unit["lane"]]["position"] + StationAssault.EMITTERS[unit["lane"]]["outward"] * StationAssault.HOLD_DISTANCE
	raider.home_position = raider.position
	for step in 40:
		assault.tick(0.1)
	check(assault.integrity[unit["lane"]] < StationAssault.INTEGRITY, "Siege craft damage their emitter")
	check(session.ships.values().all(func(ship: Pilot) -> bool: return ship.hull == ship.max_hull), "The siege harms no pilot")
	check(assault.pressure() == 1.0, "The siege keeps its pace for the first minutes of a wave")
	assault.wave_clock = StationAssault.PATIENCE + StationAssault.PRESSURE * 2.0
	check(assault.pressure() == 3.0, "A wave nobody fights presses harder")
	for lane in 3:
		assault.integrity[lane] = 0.0
	assault.tick(0.1)
	check(assault.phase == "defeat" and assault.remaining() == 0 and assault.setback == StationAssault.SETBACK, "Losing all three emitters loses the event")
	var id := pilot_key(server, pilot)
	check(session.store.pilots[id]["credits"] == int(pilots[id]["credits"]) + 2250, "Cleared waves still pay a quarter share")
	check(session.store.pilots[pilot_key(server, partner)] == pilots[pilot_key(server, partner)], "A pilot without contribution is unchanged")
	check(server.construction == construction, "Defeat leaves construction standing")
	assault.tick(StationAssault.AFTERMATH)
	check(not assault.active() and assault.setback > 0.0, "The setback outlasts the event")
	check(session.relay_jump(pilot.multiplayer.get_unique_id(), ship_of(server, pilot)).contains("jammed after the assault"), "The outpost relay is jammed")
	check(await wait_until(func(): return AssaultHud.recovering(summary(pilot)) and not AssaultHud.recovering(summary(recruit))), "Defenders see the repair task")
	for lane in 3:
		var ship := ship_of(server, pilot)
		ship.velocity = Vector3.ZERO
		ship.position = StationAssault.EMITTERS[lane]["position"] + Vector3(0, 40, 0)
		assault.tick(StationAssault.REPAIR_SECONDS * 0.5)
		check(assault.repaired[lane] > 0.4 and assault.repaired[lane] < 0.6, "Holding nearby repairs an emitter")
		assault.tick(StationAssault.REPAIR_SECONDS * 0.6)
	check(assault.setback == 0.0 and not session.relay_jump(pilot.multiplayer.get_unique_id(), ship_of(server, pilot)).contains("jammed after"), "Repairs end the setback early")
	check(await wait_until(func(): return not AssaultHud.recovering(summary(pilot))), "The repair task clears")
	assault.setback = 1.0
	assault.tick(1.1)
	check(assault.setback == 0.0, "The setback also ends by itself")


func absence_checks(server: Sector, pilot: Sector, partner: Sector, recruit: Sector) -> void:
	var session := server.session
	var assault := session.combat.assault
	# Nobody launches: the fleet passes without a setback.
	for client: Sector in [pilot, partner]:
		ship_of(server, client).set_meta("docked", true)
	start_first(server)
	check(assault.phase == "warning" and assault.held > 0.0, "The first wave waits for a pilot to launch")
	assault.tick(StationAssault.HOLD)
	check(assault.phase == "withdrawn" and assault.setback == 0.0, "An unattended assault passes without a setback")
	assault.close()
	for client: Sector in [pilot, partner]:
		ship_of(server, client).set_meta("docked", false)
	# Everyone leaves mid-event: nothing is damaged, and it resumes.
	defend(server, pilot)
	start_first(server)
	clear(server, pilot)
	assault.tick(StationAssault.INTERVAL)
	var key := pilot_key(server, pilot)
	var credits: int = session.store.pilots[key]["credits"]
	await leave(pilot, "Everyone leaves")
	await leave(partner, "Everyone leaves")
	var integrity := assault.integrity.duplicate()
	var left := assault.remaining()
	assault.tick(StationAssault.ABANDON * 0.5)
	check(assault.phase == "fighting" and assault.integrity == integrity and assault.remaining() == left, "With only a recruit online the assault stands still")
	await connect_pilot(pilot, 0)
	assault.tick(0.01)
	check(assault.empty_clock == 0.0 and assault.phase == "fighting" and assault.credited.has(key), "A returning pilot resumes the fight")
	await leave(pilot, "Everyone leaves for good")
	await leave(recruit, "Everyone leaves for good")
	assault.tick(1.0)
	assault.tick(StationAssault.ABANDON)
	check(assault.phase == "withdrawn" and assault.setback == 0.0 and assault.integrity == integrity, "An empty server calls the assault off without damage")
	check(session.store.pilots[key]["credits"] == credits + 2250, "Absent contributors are paid for cleared waves")
	assault.tick(StationAssault.AFTERMATH)
	assault.tick(StationAssault.RECURRENCE * 3.0)
	check(not assault.active(), "No assault begins while nobody is online")
	pilot.toast = ""
	await connect_pilot(pilot, 0)
	check(await wait_until(func(): return pilot.toast.contains("While you were away")), "The returning pilot is told about the payment")
	check(assault.absent.is_empty() and session.store.pilots[key]["credits"] == credits + 2250, "The notice pays nothing again")
	await connect_pilot(recruit, 2)


func preview_checks(server: Sector, pilot: Sector, recruit: Sector) -> void:
	var session := server.session
	var assault := session.combat.assault
	station(server, recruit)
	var ask := func(client: Sector) -> void:
		await replicate(server)
		client.session.combat.request_station("assault_preview", "")
		await station_settled(client)
	await ask.call(recruit)
	check(not assault.active() and recruit.session.combat.station_message.contains("unavailable"), "Ordinary pilots cannot start a preview assault")
	session.preview_tools_enabled = true
	session.preview_pilots = PackedStringArray([pilot_key(server, recruit)])
	await ask.call(recruit)
	check(assault.phase == "warning" and assault.clock <= StationAssault.PREVIEW_WARNING, "An allowlisted pilot starts one after a short warning")
	check(await wait_until(func(): return StationAssault.involved(summary(recruit))), "A preview pilot takes part whatever their story")
	await ask.call(recruit)
	check(recruit.session.combat.station_message.contains("already under way"), "Only one assault runs at a time")
	assault.finish_event("defeat")
	assault.close()
	check(assault.eligible(recruit.multiplayer.get_unique_id()), "A preview pilot can also repair the emitters")
	assault.setback = 0.0
	assault.stop()
	check(not assault.eligible(recruit.multiplayer.get_unique_id()), "Preview access ends with the event")
	session.preview_tools_enabled = false


func restart_checks(server: Sector, pilot: Sector) -> void:
	var assault := server.session.combat.assault
	defend(server, pilot)
	start_first(server)
	clear(server, pilot)
	var key := pilot_key(server, pilot)
	var saved: Dictionary = server.session.store.pilots[key].duplicate(true)
	server.session.disconnect_session("Restart")
	await wait_until(clients_inactive.bind(server))
	check(not pilot.assault_view.visible or not summary(pilot)["active"], "Disconnecting clears the event for the client")
	host_session(server, CONTRACT_PORT)
	await connect_pilot(pilot, 0)
	check(not assault.active() and assault.timer == StationAssault.FIRST_DELAY and assault.credited.is_empty(), "A restarted server has no assault")
	check(server.session.store.pilots[key]["credits"] == saved["credits"], "A restart pays nothing for the dropped event")
	check(not server.world_aliens.has(StationAssault.slots("Scout")[0]) and not summary(pilot)["active"], "No attackers remain")


func offline_checks() -> void:
	check(OfflineAuthority.discard_save().is_empty(), "Start from a new offline pilot")
	OfflineOwnership.remove_lock()
	var viewport := SubViewport.new()
	viewport.name = "AssaultOffline"
	viewport.own_world_3d = true
	root.add_child(viewport)
	worlds.append(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var client := instantiate_sector()
	client.offline = true
	viewport.add_child(client)
	var session := client.session
	check(await wait_until(func(): return session.active and session.local and session.received_snapshot and not session.combat.inventory.is_empty() and not session.combat.station_pending), "Offline mode docks its pilot")
	var server := session.local_authority.server
	var assault := server.session.combat.assault
	seed_offline(server)
	session.launch()
	check(await wait_until(func(): return not client.preflight and server.wingman.flying), "The offline pilot and the wingman launch")
	var id: int = server.session.ships.keys()[0]
	var ship: Pilot = server.session.ships[id]
	assault.timer = 0.01
	check(await wait_until(func(): return assault.phase == "warning"), "The same schedule runs offline")
	check(await wait_until(func(): return StationAssault.involved(client.session.combat.assault_summary)), "The offline client sees the event")
	assault.clock = 0.2
	var lane: Dictionary = StationAssault.EMITTERS[assault.wave_lanes(0)[0]]
	ship.position = lane["position"] + lane["outward"] * 60.0
	check(await wait_until(func(): return assault.phase == "fighting"), "The first wave arrives")
	check(assault.pilots == 1 and assault.remaining() == 3, "The wingman does not enlarge the wave")
	var shields := func() -> float: return units(assault).reduce(func(sum: float, alien: Alien) -> float: return sum + alien.hull + alien.shield, 0.0)
	var start: float = shields.call()
	ship.collision_mask = 0
	check(await wait_until(func():
		ship.hull = ship.max_hull
		return shields.call() < start, 30.0), "The wingman engages the attackers on its own")
	check(assault.dealt.is_empty(), "Wingman damage earns no contribution")
	check(await wait_until(func(): return client.world_aliens.values().any(func(alien: Alien) -> bool: return StationAssault.owns(alien) and alien.visible)), "The offline client draws the attackers")
	var pilot_id: String = server.session.pilot_ids[id]
	for wave in StationAssault.WAVES.size():
		if wave > 0:
			assault.clock = 0.0
			assault.tick(0.01)
		check(assault.wave == wave and assault.phase == "fighting", "Offline wave %d starts" % (wave + 1))
		for alien: Alien in units(assault):
			if alien.kind != StationAssault.BOSS:
				slay(alien, ship)
		if assault.flagship() != null:
			slay_flagship(assault, ship)
		var paid: int = server.session.store.pilots[pilot_id]["credits"]
		assault.tick(0.01)
		if wave == StationAssault.WAVES.size() - 1:
			check(assault.phase == "victory" and server.session.store.pilots[pilot_id]["credits"] == paid + roundi(60000 * credited_share(assault, pilot_id)) and credited_share(assault, pilot_id) > 0.8, "The offline pilot wins and is paid")
	check(await wait_until(func(): return client.session.combat.assault_summary["phase"] == "victory"), "The offline client shows the victory")
	session.disconnect_session("Offline assault done.", false)
	worlds.erase(viewport)
	viewport.queue_free()
	await settle(0.1)
	OfflineOwnership.remove_lock()


func credited_share(assault: StationAssault, pilot_id: String) -> float:
	var share := 0.0
	for index: int in assault.credited.get(pilot_id, []):
		share += StationAssault.WAVES[index]["weight"]
	return share


func seed_offline(server: Sector) -> void:
	var next := server.session.store.pilots.duplicate(true)
	next[next.keys()[0]]["equipment"]["story"] = {"step": 22, "progress": 0}
	check(server.session.store.persist(next), "Seed the offline story")
	server.construction = Expedition.stages(server.session.store.pilots)
