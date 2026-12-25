extends RefCounted
## Two reinforcement slots per connected sector. They join the normal world
## snapshots on first use and keep their identities until the session ends.

const KINDS := {
	0: ["Scout", "Sentinel"], 1: ["Skirmisher", "Raider"],
	2: ["Raider", "Skirmisher"], 3: ["Raider", "Raider"],
	SectorMaps.LAST_LIGHT: ["Needle", "Grafter"],
}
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
var scout_delay := 0.0
var scout_pilot := ""
var retry_after: Dictionary[String, int] = {}


func slot(sector: Sector, map: int, id: int, kind: String) -> Alien:
	var index := id - map * 100 - FIRST_SLOT
	if not KINDS.has(map) or index < 0 or index >= KINDS[map].size() or kind != KINDS[map][index]:
		return null
	var enemy := sector.create_alien(map, id, kind)
	enemy.interceptor = true
	enemy.simulation_authority = sector.dedicated_server
	enemy.damaged.connect(sector.session.combat.record_damage)
	GateRun.dormant(enemy)
	return enemy


## One Scout at a time for the introductory hunts. Share M1's normal
## reinforcement slot with later missions and never relocate a live patrol.
func hunt(session: FlightSession, peer: int, step: Dictionary, progress: int) -> void:
	var ship := session.ships[peer]
	if ship.map_id != 0 or scout_delay > 0.0 or SectorMaps.protected(ship) or ship.cruising:
		return
	var pilot := session.pilot_ids[peer]
	var wave := "%s/%d" % [step["id"], progress]
	if responded.get(pilot) == wave or session.server_tick < retry_after.get(pilot, 0):
		return
	var sector := session.sector
	var enemy: Alien = sector.world_aliens.get(FIRST_SLOT)
	if enemy == null:
		enemy = slot(sector, 0, FIRST_SLOT, "Scout")
	if enemy.alive:
		return
	# Prefer the pilot's field of view, then try the flanks and the clear
	# side of the outpost. A blocked launch can wait until the pilot moves.
	var forward := -ship.basis.z
	var outward := Sector.STATION_POSITION.direction_to(ship.position)
	var headings := [forward, forward + ship.basis.x * 0.42, forward - ship.basis.x * 0.42,
		forward + ship.basis.y * 0.5, forward - ship.basis.y * 0.5, outward]
	# All three arena portals have exclusion zones around the outpost.
	# Sample a cone around the outbound course to find a gap between them.
	var across := outward.cross(Vector3.UP if absf(outward.y) < 0.95 else Vector3.RIGHT).normalized()
	for i in 8:
		headings.append(outward + across.rotated(outward, i * TAU / 8.0))
	headings.append_array([ship.basis.x, -ship.basis.x, -forward])
	for direction: Vector3 in headings:
		var heading := direction.normalized()
		var point := ship.position + heading * 195.0
		if not clear(session, enemy, point):
			continue
		var ray := PhysicsRayQueryParameters3D.create(ship.position, point, 1)
		if not ship.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		deploy(enemy, point, wave, 4.0)
		enemy.look_at(ship.global_position, ship.basis.y if absf(heading.dot(ship.basis.y)) < 0.99 else ship.basis.x)
		responded[pilot] = wave
		scout_pilot = pilot
		return
	# A blocked pilot must not delay a clear approach to another pilot.
	retry_after[pilot] = session.server_tick + Engine.physics_ticks_per_second / 2


func scout_lost(enemy: Alien, paid: bool) -> void:
	if enemy.alien_id != FIRST_SLOT or scout_pilot.is_empty():
		return
	# Retreats and wingman-only kills give no rewards or progress.
	if not paid and responded.get(scout_pilot) == assignments[FIRST_SLOT]:
		responded.erase(scout_pilot)
	scout_pilot = ""
	scout_delay = 3.0


func deploy(enemy: Alien, location: Vector3, mission: String, grace: float) -> void:
	enemy.home_position = location
	enemy.position = location
	enemy.returning = false
	enemy.respawn = 0.0
	enemy.reset_encounter()
	enemy.engaged = true
	enemy.shot_cooldown = grace
	assignments[enemy.alien_id] = mission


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
		deploy(enemy, location, mission, 1.5 + sent)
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
		if clear(session, enemy, point):
			return point
	return Vector3.INF


func clear(session: FlightSession, enemy: Alien, point: Vector3) -> bool:
	for other: Pilot in session.ships.values():
		if other.position.distance_to(point) < 40.0:
			return false
	return session.sector.alien_home_clear(point, enemy)


func finish(sector: Sector) -> void:
	scout_delay = 0.0
	scout_pilot = ""
	retry_after.clear()
	responded.clear()
	assignments.clear()
	for enemy: Alien in sector.world_aliens.values():
		if enemy.interceptor:
			sector.world_aliens.erase(enemy.alien_id)
			sector.map_rosters[enemy.map_id].erase(enemy.alien_id)
			sector.aliens.erase(enemy.alien_id)
			GateRun.dormant(enemy)
			enemy.queue_free()
