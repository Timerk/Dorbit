class_name OfflineWingman
extends Node
## Offline-only AI wingman. Offline mode connects the game to an in-process
## server (OfflineAuthority), so the wingman lives there: on that server this
## node owns an NPC Pilot that WingmanBrain flies beside the offline pilot, using
## the server's normal flight, weapon and damage code. Aliens target it like a
## pilot, but it never joins the session's pilot roster, authentication, ledger
## or reward split, so the player earns only from aliens they damage themselves.
##
## On the offline client the same node draws that ship from an explicit state
## stream and labels it as a bot. allowed() keeps the server half off every real
## dedicated server, and the client half reacts only to its own local authority.

const CALLSIGN := "WINGMAN-BOT"
const LABEL := "WINGMAN-BOT / AI"
const RADAR_NAME := "Wingman-bot (AI)"
## Violet-blue, apart from human pilots' cyan and the alien hull colours.
const COLOR := Color("9d8cff")
const NOTICE := "Wingman bot on your six. Other pilots are on the multiplayer channel."
const NOTICE_DELAY := 5.0
const NOTICE_SECONDS := 10.0
const RELAUNCH_DELAY := 8.0
## The starter Waymark cruises at 41 m/s, the same as the player's. A little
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
## Where the docked ship waits on the server, inside the outpost's hangar.
const DOCKED := Sector.SPAWN_POSITION
## While the browser warms the flight view, the client's ship waits here in the
## player camera's frame, near the centre of view at any aspect ratio, so its
## materials compile before the first launch.
const WARM_UP_VIEW := Vector3(6.0, 0.0, -40.0)
## Placement checks use a sphere a little larger than the 2.2 m ship collider.
const CLEARANCE := 4.0
## Launch, gate-arrival and regroup slots around the player, in the player's
## frame: the formation slot first, then the mirrored wing, behind, above, below
## and wide.
const ARRIVAL_SLOTS: Array[Vector3] = [FORMATION, Vector3(-35.0, 3.0, -25.0), Vector3(0.0, 4.0, 45.0), Vector3(0.0, 30.0, 0.0), Vector3(0.0, -30.0, 0.0), Vector3(60.0, 0.0, 30.0), Vector3(-60.0, 0.0, 30.0)]
## Server state stream to the offline client, like the world snapshot rate.
const SEND_INTERVAL := 0.05

## Whether this game run already showed NOTICE.
static var notice_shown := false

var sector: Sector
var ship: Pilot

# Server half.
var brain := WingmanBrain.new()
## The offline pilot's peer while it asks for a wingman; 0 while none is wanted.
var leader_id: int = 0
var flying: bool = false
var relaunch: float = 0.0
var stuck_time: float = 0.0
var escape_time: float = 0.0
var behind_time: float = 0.0
var send_clock: float = 0.0

# Client half.
var buffer := SnapshotBuffer.new()
## Newest server state; empty until the offline server sends one.
var remote: Dictionary = {}
## The switch value the offline server last heard, or null before it heard one.
var requested: Variant = null
## Seconds the HUD still shows NOTICE.
var notice_time: float = 0.0
var notice_delay: float = 0.0


## Whether this sector may run the wingman's server half: only the offline
## mode's in-process server, never a dedicated server reachable over ENet.
static func allowed(on: Sector) -> bool:
	return on.dedicated_server and on.local_peer is LoopbackPeer


## Whether the client half belongs in this sector: an offline game client.
static func wanted(on: Sector) -> bool:
	return on.offline and not on.dedicated_server


func server() -> bool:
	return sector.dedicated_server


func _ready() -> void:
	if server() and not allowed(sector):
		push_warning("The AI wingman exists only on the offline mode's in-process server.")
		queue_free()
		return
	brain.wing_offset = FORMATION
	brain.boost_distance = 80.0
	brain.arrive = true
	ship = Pilot.new()
	ship.name = "WingmanBot"
	ship.cruise_speed = ESCORT_CRUISE
	ship.set_meta("bot", true)
	ship.render_enabled = not server()
	ship.position = DOCKED
	ship.collision_mask = 1 # Like pilots: it cannot push other ships.
	sector.add_child(ship)
	if is_instance_valid(ship.camera):
		# Pilot cameras start current; the player's view stays in charge.
		ship.camera.current = false
		sector.player.camera.make_current()
	if server():
		ship.destroyed.connect(sector.on_destroyed)
		ship.fired.connect(sector.on_laser.bind(ship))
		ship.ammo = Ammunition.starter()
		dock()
	else:
		ship.simulation_authority = false
		ship.visible = false
		ship.collision_layer = 0


# --- Server half -------------------------------------------------------------

## The offline client switches the wingman on or off. Only the authenticated
## offline pilot may ask, and only for itself.
@rpc("any_peer", "call_remote", "reliable")
func request(on: bool) -> void:
	if not server() or not sector.session.active or not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not sector.session.ships.has(id) or not sector.session.pilot_ids.has(id):
		return
	if on:
		leader_id = id
	elif leader_id == id:
		leader_id = 0
		stand_down()


func leader() -> Pilot:
	return sector.session.ships.get(leader_id) as Pilot if leader_id != 0 else null


## True while aliens may target or hit it.
func targetable() -> bool:
	return flying and ship.alive


## Returns the wingman to the outpost and out of the fight: aliens forget it as
## an attacker. Keeps a destroyed ship's relaunch countdown.
func dock() -> void:
	withdraw()
	if ship.map_id != 0:
		ship.map_id = 0
		ship.map_visit += 1
	ship.position = DOCKED
	ship.rotation = Vector3.ZERO
	ship.velocity = Vector3.ZERO
	ship.radiation_exposure = 0.0


## Takes the ship out of the fight where it is, keeping its health and ammo:
## hidden from aliens, out of collisions, its leader and target forgotten.
func withdraw() -> void:
	flying = false
	ship.set_meta("docked", true)
	ship.collision_layer = 0
	ship.velocity = Vector3.ZERO
	brain.forget()
	stuck_time = 0.0
	escape_time = 0.0
	behind_time = 0.0
	for enemy: Alien in sector.world_aliens.values():
		if enemy.last_attacker == ship:
			enemy.last_attacker = null


## Repairs and rearms the ship. reset_health() restores collision, so dock() follows.
## Ends the wingman's flight when its pilot leaves, switches it off or the
## offline server stops. A later launch starts repaired and rearmed.
func stand_down() -> void:
	refit()
	dock()
	relaunch = 0.0


func refit() -> void:
	# See stand_down(): callers dock afterwards.
	ship.reset_health()
	ship.energy = 100.0
	ship.ammo = Ammunition.starter()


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


## The first clear arrival slot around `player`, or Vector3.INF if all are blocked.
func arrival_point(player: Pilot) -> Vector3:
	for offset: Vector3 in ARRIVAL_SLOTS:
		var point := WingmanBrain.wing_position(player.position, player.rotation.y, offset)
		if slot_clear(point):
			return point
	return Vector3.INF


## Launches beside the player, follows them through a gate, or regroups: puts
## the ship at the first clear slot near the player. Returns false, leaving it
## where it is to try again later, when every slot is blocked.
func join(player: Pilot) -> bool:
	var point := arrival_point(player)
	if point == Vector3.INF:
		return false
	# Every teleport starts a new visit, so the client never blends across it.
	ship.map_visit += 1
	ship.map_id = player.map_id
	ship.position = point
	ship.rotation = Vector3(0.0, player.rotation.y, 0.0)
	ship.sim_rotation = ship.rotation
	ship.velocity = Vector3.ZERO
	ship.radiation_exposure = 0.0
	brain.enemy = null
	behind_time = 0.0
	if not flying:
		flying = true
		ship.set_meta("docked", false)
	ship.collision_layer = 2
	return true


## Whether the wingman flies with `player` now. It stays docked while the
## player is docked and does not enter galaxy gate arenas, whose waves are
## balanced per pilot.
static func escorts(player: Pilot) -> bool:
	return player != null and not player.get_meta("docked", false) and not GalaxyGates.is_arena(player.map_id)


## One server tick, after the pilots fly and before combat. Aliens then see
## the wingman in SessionCombat.choose_target().
func tick(delta: float) -> void:
	var player := leader()
	if player == null:
		if flying or leader_id != 0:
			leader_id = 0
			stand_down()
		send_clock = 0.0
		return
	if not ship.alive:
		relaunch -= delta
		if relaunch <= 0.0:
			# Repaired at the outpost; it launches again once the player flies.
			refit()
			dock()
	elif not escorts(player):
		if flying:
			dock()
	elif not flying or ship.map_id != player.map_id:
		# Launching or following through a gate waits for a clear slot, and for
		# the player's rescue, which returns them to the outpost first. A ship
		# left behind on another map waits in transit, out of the fight.
		if (not player.alive or not join(player)) and flying:
			withdraw()
	else:
		fly(player, delta)
	send_clock += delta
	if send_clock >= SEND_INTERVAL:
		send_clock = 0.0
		state.rpc_id(leader_id, pack())


func fly(player: Pilot, delta: float) -> void:
	ship.tick_combat(delta)
	var actions := brain.think(ship, [player], sector.map_rosters[ship.map_id].values(), delta, brain.enemy)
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
	var straggling := player.alive and brain.leader != null and brain.enemy == null and ship.position.distance_to(player.position) > REGROUP_DISTANCE
	behind_time = behind_time + delta if straggling else 0.0
	if behind_time >= REGROUP_SECONDS and not join(player):
		behind_time = REGROUP_SECONDS - 1.0 # Every slot blocked: retry in a second.
	sector.tick_radiation(ship, delta)
	if ship.alive and is_instance_valid(brain.enemy) and brain.enemy.available():
		ship.try_fire(brain.enemy)


## Called from SessionCombat.destroyed() when aliens or radiation destroy it.
func lost() -> void:
	relaunch = RELAUNCH_DELAY
	flying = false
	ship.collision_layer = 0
	brain.forget()
	for enemy: Alien in sector.world_aliens.values():
		if enemy.last_attacker == ship:
			enemy.last_attacker = null
	if leader_id != 0:
		sector.session.combat.message(leader_id, "AI wingman destroyed. The bot relaunches from Outpost 01 in %d s." % RELAUNCH_DELAY)


## The public state the offline client draws. It carries no pilot progress.
func pack() -> Dictionary:
	return {"tick": sector.session.server_tick, "flying": targetable(), "map": ship.map_id, "visit": ship.map_visit,
		"position": ship.position, "rotation": ship.rotation, "hull": ship.hull, "max_hull": ship.max_hull,
		"shield": ship.shield, "max_shield": ship.max_shield, "relaunch": maxf(relaunch, 0.0) if not ship.alive else 0.0}


# --- Client half -------------------------------------------------------------

## True while the offline client plays against its own in-process server.
## The first snapshot shows the server has finished connecting this client,
## so RPCs sent from then on are never dropped as from an unknown peer.
func available() -> bool:
	return not server() and sector.session.local and sector.session.active and sector.session.received_snapshot


@rpc("authority", "call_remote", "unreliable_ordered")
func state(data: Dictionary) -> void:
	if server() or not available():
		return
	var fresh := remote.is_empty() or int(data["visit"]) != int(remote["visit"]) or bool(data["flying"]) != bool(remote["flying"])
	remote = data
	ship.map_id = data["map"]
	ship.hull = data["hull"]
	ship.max_hull = data["max_hull"]
	ship.shield = data["shield"]
	ship.max_shield = data["max_shield"]
	if fresh:
		buffer.clear()
		ship.position = data["position"]
		ship.rotation = data["rotation"]
	buffer.push(int(data["tick"]), data["position"], data["rotation"], fresh)
	if bool(data["flying"]) and not notice_shown:
		notice_shown = true
		notice_time = NOTICE_SECONDS
		notice_delay = NOTICE_DELAY


## Whether the client draws the wingman now.
func shown() -> bool:
	return available() and sector.settings.offline_wingman and not remote.is_empty() and bool(remote["flying"]) and int(remote["map"]) == sector.map_id


## Draws the ship at the client's render time, like remote pilots.
func render(render_tick: float) -> void:
	if shown():
		FlightSession.draw_sample(ship, buffer, render_tick, PackedInt32Array([0, 0, 0, 0]), false)


func notice_visible() -> bool:
	return notice_time > 0.0 and notice_delay <= 0.0 and not (
		is_instance_valid(sector.story_sites) and sector.story_sites.comm_time > 0.0)


func _process(delta: float) -> void:
	if server():
		return
	# Give the opening transmission the first few seconds. Paused and docked
	# time must not consume the pilot's chance to read the disclosure.
	if not sector.paused and not sector.preflight:
		if notice_delay > 0.0:
			notice_delay = maxf(0.0, notice_delay - delta)
		elif notice_visible():
			notice_time = maxf(0.0, notice_time - delta)
	if not available():
		requested = null
		remote = {}
	elif requested != sector.settings.offline_wingman:
		requested = sector.settings.offline_wingman
		request.rpc_id(1, requested)
	var warming := sector.warming_flight_view
	if warming and not shown():
		# Every frame: the first state update moves the ship to its dock.
		ship.global_position = sector.player.camera.global_transform * WARM_UP_VIEW
	var visible_now := shown() or warming
	if ship.visible != visible_now:
		ship.visible = visible_now
	var layer := 2 if shown() else 0
	if ship.collision_layer != layer:
		ship.collision_layer = layer
