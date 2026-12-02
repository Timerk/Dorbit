class_name OfflineWingman
extends Node
## Offline-only AI wingman: a second local Pilot that WingmanBrain flies beside
## the player in the solo encounter. It moves, fires and takes damage through
## the same Pilot and SpaceShip code as the player's ship. The sector creates it
## only for offline play and hides it whenever a session is active, so it never
## reaches the dedicated server or online clients. HUD, radar and notices label
## it as a bot, because the full game's wingmen are other pilots.

const CALLSIGN := "WINGMAN-BOT"
const LABEL := "WINGMAN-BOT / AI"
const RADAR_NAME := "Wingman-bot (AI)"
## Violet-blue, apart from human pilots' cyan and the alien hull colours.
const COLOR := Color("9d8cff")
const NOTICE := "AI wingman launched. It is a bot: the full game is multiplayer, with other pilots on a dedicated server."
const NOTICE_SECONDS := 10.0
const RELAUNCH_DELAY := 8.0
## The starter Liberator cruises at 41 m/s, the same as the player's. A little
## more lets the escort win back formation behind a cruising leader.
const ESCORT_CRUISE := 47.0
## Commanding thrust but held below this speed for STUCK_SECONDS means a rock or
## the outpost blocks the way; it then climbs and backs away for ESCAPE_SECONDS.
const STUCK_SPEED := 4.0
const STUCK_SECONDS := 1.0
const ESCAPE_SECONDS := 1.5
## It has no path finding, so if, while escorting rather than fighting, it stays
## this far from the player for REGROUP_SECONDS (for example held up behind the
## outpost), it regroups at the player's wing, as after a gate jump.
const REGROUP_DISTANCE := 400.0
const REGROUP_SECONDS := 6.0
## Ahead of the player's right wing and a little above, so it stays in the
## chase camera's view while in formation.
const FORMATION := Vector3(35.0, 3.0, -25.0)
## Parked beside the outpost before START and after each relaunch.
const PARKED := Sector.SPAWN_POSITION + Vector3(28.0, 0.0, -14.0)
## While the browser warms the flight view, the ship waits here in the player
## camera's frame, near the centre of view at any aspect ratio, so its
## materials compile before START.
const WARM_UP_VIEW := Vector3(6.0, 0.0, -40.0)
## Placement checks use a sphere a little larger than the 2.2 m ship collider.
const CLEARANCE := 4.0
## Arrival and regroup slots around the player, in the player's frame: the
## formation slot first, then the mirrored wing, behind, above and below.
const ARRIVAL_SLOTS: Array[Vector3] = [FORMATION, Vector3(-35.0, 3.0, -25.0), Vector3(0.0, 4.0, 45.0), Vector3(0.0, 30.0, 0.0), Vector3(0.0, -30.0, 0.0), Vector3(60.0, 0.0, 30.0), Vector3(-60.0, 0.0, 30.0)]

## Whether this game run already showed NOTICE.
static var notice_shown := false

var sector: Sector
var ship: Pilot
var brain := WingmanBrain.new()
var relaunch: float = 0.0
## Seconds the HUD still shows NOTICE.
var notice_time: float = 0.0
var stuck_time: float = 0.0
var escape_time: float = 0.0
var behind_time: float = 0.0
## Assist records name an epoch, bumped whenever a session replaces the
## offline encounter, so damage from an earlier alien life never pays out.
var assist_epoch: int = 0
var warming: bool = false


func _ready() -> void:
	brain.wing_offset = FORMATION
	brain.boost_distance = 80.0
	brain.arrive = true
	ship = Pilot.new()
	ship.cruise_speed = ESCORT_CRUISE
	ship.name = "WingmanBot"
	ship.set_meta("bot", true)
	ship.position = PARKED
	sector.add_child(ship)
	# Pilot cameras start current; the player's view stays in charge.
	ship.camera.current = false
	sector.player.camera.make_current()
	ship.destroyed.connect(sector.on_destroyed)
	ship.fired.connect(sector.on_laser.bind(ship))
	for enemy: Alien in sector.world_aliens.values():
		enemy.damaged.connect(on_alien_damaged)
	refresh()


## True while the wingman takes part: enabled in the offline settings and
## no listen host or server session is running.
func enabled() -> bool:
	return sector.settings.offline_wingman and not sector.session.active and not sector.session.connecting


## Shows or hides the ship for the current setting, session and map.
func refresh() -> void:
	var shown := ship.alive and (enabled() and ship.map_id == sector.map_id or sector.warming_flight_view)
	if ship.visible != shown:
		ship.visible = shown
	var layer := 2 if ship.alive and enabled() and ship.map_id == sector.map_id else 0
	if ship.collision_layer != layer:
		ship.collision_layer = layer


func _process(_delta: float) -> void:
	if sector.warming_flight_view != warming:
		warming = sector.warming_flight_view
		if warming:
			ship.global_position = sector.player.camera.global_transform * WARM_UP_VIEW
		elif sector.preflight:
			ship.position = PARKED
	refresh()


## Takes the wingman out of play when a session replaces the offline encounter
## (listen hosting or joining a server) and again when it ends. Aliens forget
## it as an attacker, player assists from the old encounter lapse, and the
## ship is parked hidden, so sessions never see or target it.
func stand_down() -> void:
	assist_epoch += 1
	for enemy: Alien in sector.world_aliens.values():
		if enemy.last_attacker == ship:
			enemy.last_attacker = null
		enemy.remove_meta("player_hit_life")
	park()


## Parks the ship beside the outpost with full health, as at startup.
func park() -> void:
	ship.map_id = 0
	ship.map_visit += 1
	ship.position = PARKED
	ship.rotation = Vector3.ZERO
	ship.velocity = Vector3.ZERO
	ship.energy = 100.0
	ship.reset_health()
	ship.ammo = Ammunition.starter()
	brain.enemy = null
	relaunch = 0.0
	stuck_time = 0.0
	escape_time = 0.0
	behind_time = 0.0
	refresh()


## Whether the ship's collider, with some clearance, fits at `point` without
## touching the outpost, rocks or another ship.
func slot_clear(point: Vector3) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = CLEARANCE
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, point)
	query.collision_mask = 3
	query.exclude = [ship.get_rid()]
	return ship.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## The first clear arrival slot around the player, or Vector3.INF if all are blocked.
func arrival_point() -> Vector3:
	var player := sector.player
	for offset: Vector3 in ARRIVAL_SLOTS:
		var point := WingmanBrain.wing_position(player.position, player.rotation.y, offset)
		if slot_clear(point):
			return point
	return Vector3.INF


## One offline simulation tick, after the player's.
func tick(delta: float) -> void:
	if not enabled():
		return
	var player := sector.player
	if not ship.alive:
		relaunch -= delta
		if relaunch <= 0.0:
			# Relaunches from the outpost and catches up with the player.
			park()
		return
	notice_time = maxf(0.0, notice_time - delta)
	if not notice_shown:
		notice_shown = true
		notice_time = NOTICE_SECONDS
	if player.alive and ship.map_id != player.map_id and not join_player():
		return # Waits on the old map until an arrival slot is clear.
	ship.tick_combat(delta)
	var actions := brain.think(ship, [player], sector.aliens.values() if ship.map_id == sector.map_id else [], delta, brain.enemy)
	var movement := WingmanBrain.movement(actions)
	if escape_time > 0.0:
		escape_time -= delta
		movement = Vector3(0.0, 1.0, 1.0).normalized() # Up and back, in the ship's frame.
	elif movement.z < 0.0 and ship.velocity.length() < STUCK_SPEED:
		stuck_time += delta
		if stuck_time >= STUCK_SECONDS:
			stuck_time = 0.0
			escape_time = ESCAPE_SECONDS
	else:
		stuck_time = 0.0
	ship.fly_command(delta, movement, "boost" in actions and escape_time <= 0.0)
	var straggling := brain.leader != null and brain.enemy == null and ship.position.distance_to(player.position) > REGROUP_DISTANCE
	behind_time = behind_time + delta if straggling else 0.0
	if behind_time >= REGROUP_SECONDS and not join_player():
		behind_time = REGROUP_SECONDS - 1.0 # Every slot blocked: retry in a second.
	sector.tick_radiation(ship, delta)
	if is_instance_valid(brain.enemy):
		ship.try_fire(brain.enemy)


## Follows the player through a gate, or regroups: arrives at the first clear
## slot beside the player. Returns false, leaving the ship where it is to try
## again on a later tick, when every slot is blocked.
func join_player() -> bool:
	var player := sector.player
	var point := arrival_point()
	if point == Vector3.INF:
		return false
	ship.map_id = player.map_id
	ship.map_visit += 1
	ship.position = point
	ship.rotation = Vector3(0.0, player.rotation.y, 0.0)
	ship.velocity = Vector3.ZERO
	brain.enemy = null
	behind_time = 0.0
	refresh()
	return true


## Called from Sector.on_destroyed() when aliens destroy the wingman.
func lost() -> void:
	relaunch = RELAUNCH_DELAY
	brain.enemy = null
	sector.notify("AI wingman destroyed. The bot relaunches from Outpost 01 in %d s." % RELAUNCH_DELAY)


## Remembers which alien lives the player damaged in offline combat, for shared
## kill rewards. Session damage is the server's business and is not recorded.
func on_alien_damaged(enemy: SpaceShip, attacker: SpaceShip) -> void:
	if attacker == sector.player and enemy is Alien and not sector.session.active and not sector.session.connecting:
		enemy.set_meta("player_hit_life", Vector2i(assist_epoch, (enemy as Alien).life))


## Whether the player damaged this alien life in the current offline encounter.
## A wingman kill then pays the player in full and drops loot; kills by the bot
## alone pay nothing and drop nothing.
func player_assisted(enemy: Alien) -> bool:
	return enemy.get_meta("player_hit_life", Vector2i(-1, -1)) == Vector2i(assist_epoch, enemy.life)


## The nearer of the player and the wingman (null while disabled) that this
## alien detects, matching the dedicated server's nearest eligible pilot.
static func alien_target(enemy: Alien, player: Pilot, wingman: Pilot) -> Pilot:
	var chosen: Pilot = null
	var nearest: float = enemy.tuning()["detection"]
	for pilot: Pilot in [player, wingman]:
		if pilot == null or not pilot.alive or pilot.map_id != enemy.map_id or SectorMaps.protected(pilot):
			continue
		var distance := pilot.position.distance_to(enemy.position)
		if distance < nearest:
			chosen = pilot
			nearest = distance
	return chosen
