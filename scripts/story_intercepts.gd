extends RefCounted
## Two reinforcement slots per connected sector. They join the normal world
## snapshots on first use and keep their identities until the session ends.

const KINDS := [
	["Scout", "Sentinel"], ["Skirmisher", "Raider"],
	["Raider", "Skirmisher"], ["Raider", "Raider"],
]
const FIRST_SLOT := 5
const APPROACH := 150.0
const OFFSETS := [
	Vector3(0, 0, -160), Vector3(0, 0, 160),
	Vector3(160, 0, 0), Vector3(-160, 0, 0), Vector3(0, 160, 0), Vector3(0, -160, 0),
	Vector3(60, 0, -120), Vector3(-60, 0, 120), Vector3(0, 60, 120), Vector3(0, -60, -120),
]

# Key by account, not connection or ship life. A lost lock or a reconnect
# cannot repeatedly generate bounty and loot for the same unfinished step.
var responded: Dictionary[String, String] = {}
var assignments: Dictionary[int, String] = {}


func slot(sector: Sector, map: int, id: int, kind: String) -> Alien:
	var index := id - map * 100 - FIRST_SLOT
	if map < 0 or map >= KINDS.size() or index < 0 or index >= KINDS[map].size() or kind != KINDS[map][index]:
		return null
	var enemy := sector.create_alien(map, id, kind)
	enemy.interceptor = true
	enemy.simulation_authority = sector.dedicated_server
	enemy.damaged.connect(sector.session.combat.record_damage)
	GateRun.dormant(enemy)
	return enemy


func approach(session: FlightSession, peer: int, site: Dictionary) -> void:
	var pilot := session.pilot_ids[peer]
	var ship := session.ships[peer]
	var mission: String = site["id"]
	if responded.get(pilot) == mission or not ship.alive or ship.get_meta("docked", false) or SectorMaps.protected(ship):
		return
	var point := Story.site_position(site)
	if ship.position.distance_to(point) > APPROACH:
		return
	var sector := session.sector
	var map := ship.map_id
	# Pilots arriving together fight the same group, even after its first loss.
	for id: int in assignments:
		if assignments[id] == mission and sector.world_aliens[id].alive:
			responded[pilot] = mission
			session.combat.message(peer, site["warning"])
			return
	var sent := 0
	for index: int in KINDS[map].size():
		var id := map * 100 + FIRST_SLOT + index
		var enemy: Alien = sector.world_aliens.get(id)
		if enemy == null:
			enemy = slot(sector, map, id, KINDS[map][index])
		if enemy.alive:
			continue
		var location := arrival(session, ship, enemy, point)
		if not location.is_finite():
			continue
		enemy.home_position = location
		enemy.position = location
		enemy.returning = false
		enemy.reset_encounter()
		enemy.engaged = true
		enemy.shot_cooldown = 1.5 + sent
		assignments[id] = mission
		sent += 1
		if sent == site["intercept"]:
			break
	if sent > 0:
		responded[pilot] = mission
		session.combat.message(peer, site["warning"])


func arrival(session: FlightSession, ship: Pilot, enemy: Alien, center: Vector3) -> Vector3:
	# Favor the clear longitudinal bore at industrial sites. Stay in sensor
	# range of the approaching ship and clear of traffic and solid scenery.
	for offset: Vector3 in OFFSETS:
		var point := center + offset
		var distance := point.distance_to(ship.position)
		if distance < 75.0 or distance > float(enemy.tuning()["detection"]) - 10.0:
			continue
		if session.ships.values().any(func(other: Pilot): return other.position.distance_to(point) < 40.0):
			continue
		if session.sector.alien_home_clear(point, enemy):
			return point
	return Vector3.INF


func finish(sector: Sector) -> void:
	responded.clear()
	assignments.clear()
	for enemy: Alien in sector.world_aliens.values():
		if enemy.interceptor:
			sector.world_aliens.erase(enemy.alien_id)
			sector.map_rosters[enemy.map_id].erase(enemy.alien_id)
			sector.aliens.erase(enemy.alien_id)
			GateRun.dormant(enemy)
			enemy.queue_free()
