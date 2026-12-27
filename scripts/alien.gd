class_name Alien
extends SpaceShip

## Every stage of a telegraphed attack, for presentation only.
signal attacked(event: Dictionary, target: Pilot)

const RETURN_TIMEOUT: float = 30.0
## A pilot that hits an alien is hunted past its leash, up to this multiple of it.
const CHASE_LEASH := 2.0
## Seconds a hunt outlasts the last hit once the pilot is beyond detection.
const CHASE_MEMORY := 5.0
## Share of its weapon range beyond which a hunting alien flies at pursuit speed.
const PURSUIT_RANGE := 0.9
const HULL_RESET_DELAY: float = 30.0
const ACCELERATION := 22.0
## An alien brakes this much harder while it lines up a telegraphed attack.
const AIM_BRAKING := 3.0
const Tactics := preload("res://scripts/alien_tactics.gd")
const Attacks := preload("res://scripts/alien_attacks.gd")
const OrchardModel := preload("res://scripts/orchard_model.gd")
# Baked asset diameters, before presentation scaling; independent of colliders.
const VISUAL_DIAMETERS := {
	"Scout": 7.547966,
	"Sentinel": 9.702295,
	"Heavy": 13.515700,
	"Skirmisher": 9.289846,
	"Raider": 10.575819,
	"Marauder": 12.480946,
	"Warden": 13.199097,
	"Ravager": 14.993888,
	"Overlord": 17.013710,
	"Needle": 13.5,
	"Grafter": 15.0,
	"Custodian": 16.0,
	"Shardling": 9.5,
	"Spireguard": 9.5,
	"Mothership": 16.0,
	"Husk": 9.5,
	"Bulwark": 12.0,
	"Siegebreaker": 12.0,
	"Wisp": 10.5,
	"Veilcaster": 11.5,
	"Ascendant": 12.0,
	# Station assault ships reuse the Overlord and Skirmisher hulls.
	"Harbinger": 17.013710,
	"Shield Drone": 9.289846,
}
# Stronger encounters should remain easy to track among cooperating pilots.
const VISUAL_SCALE := {
	"Scout": 1.0,
	"Sentinel": 1.15,
	"Heavy": 1.5,
	"Skirmisher": 1.0,
	"Raider": 1.4,
	"Marauder": 2.0,
	"Warden": 2.4,
	"Ravager": 3.2,
	"Overlord": 3.5,
	"Needle": 4.0,
	"Grafter": 4.5,
	"Custodian": 6.0,
	"Shardling": 1.0,
	"Spireguard": 2.0,
	"Mothership": 4.0,
	"Husk": 1.3,
	"Bulwark": 2.4,
	"Siegebreaker": 9.0,
	"Wisp": 1.1,
	"Veilcaster": 2.6,
	"Ascendant": 11.0,
	"Harbinger": 5.5,
	"Shield Drone": 0.9,
}
# Sylith gun mouths in model space, before VISUAL_SCALE. Presentation only: shots still
# start and hit where the server says. The build writes them beside the exported model.
const MUZZLES := {
	"Wisp": [Vector3(0, -0.2470, -2.9808)],
	"Veilcaster": [Vector3(-1.2698, 0.1008, -1.4864), Vector3(1.2698, 0.1008, -1.4864)],
	"Ascendant": [Vector3(0, 0.1926, -1.0925)],
}
# Open hoops and tall blades leave most of a bounding box empty. These ellipsoids, in the
# same units, place hull sparks on the solid body.
const HULL_RADII := {
	"Wisp": Vector3(1.3, 0.8, 3.0),
	"Veilcaster": Vector3(1.6, 4.9, 1.7),
	"Ascendant": Vector3(1.75, 5.1, 1.05),
}
# Half axes of the drawn shield in hull space, before VISUAL_SCALE. Each closes around
# every vertex of the hull with about 5% to spare, so no wing or barrel pokes out.
# Presentation only; alien_assets_test fails when a new hull outgrows its shield.
const SHIELD_RADII := {
	"Scout": Vector3(3.36, 2.52, 3.0),
	"Sentinel": Vector3(5.08, 3.39, 3.81),
	"Heavy": Vector3(5.22, 3.1, 6.21),
	"Skirmisher": Vector3(3.23, 2.16, 4.32),
	"Raider": Vector3(4.64, 2.76, 5.52),
	"Marauder": Vector3(3.99, 3.16, 6.33),
	"Warden": Vector3(4.61, 3.08, 6.16),
	"Ravager": Vector3(6.53, 3.46, 6.92),
	"Overlord": Vector3(5.75, 4.84, 9.68),
	"Harbinger": Vector3(5.75, 4.84, 9.68), # The Overlord hull at a larger scale.
	"Shield Drone": Vector3(3.23, 2.16, 4.32), # The Skirmisher hull at a smaller scale.
	# Orchard cutters sweep around the flight axis as their hinges open.
	"Needle": Vector3(7.01, 7.01, 6.28),
	"Grafter": Vector3(5.86, 5.86, 4.57),
	"Custodian": Vector3(5.19, 5.19, 4.11),
	"Shardling": Vector3(4.92, 4.38, 4.65),
	"Spireguard": Vector3(3.25, 2.17, 3.65),
	"Mothership": Vector3(5.96, 2.98, 5.96),
	"Husk": Vector3(3.72, 2.21, 4.43),
	"Bulwark": Vector3(4.73, 3.34, 6.68),
	"Siegebreaker": Vector3(4.66, 3.11, 6.22),
	"Wisp": Vector3(3.26, 2.9, 5.81),
	"Veilcaster": Vector3(3.48, 6.27, 3.48),
	"Ascendant": Vector3(2.35, 5.75, 2.35),
}
const TYPES := {
	"Scout": {"hull": 1000.0, "shield": 500.0, "damage": 1500.0, "interval": 0.85, "range": 205.0, "speed": 38.0, "pursuit": 60.0, "detection": 230.0, "leash": 315.0, "reward": 300, "respawn": 10.0, "scale": Vector3(0.7, 0.7, 0.85), "color": Color("ffc875")},
	"Sentinel": {"hull": 4000.0, "shield": 2000.0, "damage": 5000.0, "interval": 0.75, "range": 235.0, "speed": 24.0, "pursuit": 38.0, "detection": 250.0, "leash": 345.0, "reward": 1500, "respawn": 12.0, "scale": Vector3.ONE, "color": Color("ff8176")},
	"Heavy": {"hull": 10000.0, "shield": 5000.0, "damage": 12000.0, "interval": 0.9, "range": 245.0, "speed": 16.0, "pursuit": 32.0, "detection": 285.0, "leash": 315.0, "reward": 10000, "respawn": 18.0, "scale": Vector3(1.5, 1.6, 1.25), "color": Color("d2a0ff")},
	"Skirmisher": {"hull": 2500.0, "shield": 1200.0, "damage": 2500.0, "interval": 0.9, "range": 210.0, "speed": 38.0, "pursuit": 62.0, "detection": 240.0, "leash": 340.0, "reward": 900, "respawn": 12.0, "scale": Vector3(0.8, 0.8, 1.1), "color": Color("74e6b2")},
	"Raider": {"hull": 6500.0, "shield": 3200.0, "damage": 6500.0, "interval": 0.85, "range": 235.0, "speed": 30.0, "pursuit": 46.0, "detection": 260.0, "leash": 360.0, "reward": 3500, "respawn": 15.0, "scale": Vector3(1.2, 0.85, 1.0), "color": Color("37bdb8")},
	"Marauder": {"hull": 14000.0, "shield": 7000.0, "damage": 14000.0, "interval": 0.85, "range": 245.0, "speed": 32.0, "pursuit": 50.0, "detection": 275.0, "leash": 375.0, "reward": 14000, "respawn": 17.0, "scale": Vector3(1.3, 1.0, 1.3), "color": Color("ffc36e")},
	"Warden": {"hull": 24000.0, "shield": 12000.0, "damage": 18000.0, "interval": 0.8, "range": 255.0, "speed": 22.0, "pursuit": 40.0, "detection": 285.0, "leash": 390.0, "reward": 22000, "respawn": 20.0, "scale": Vector3(1.6, 1.4, 1.1), "color": Color("ee7954")},
	"Ravager": {"hull": 36000.0, "shield": 18000.0, "damage": 24000.0, "interval": 0.8, "range": 260.0, "speed": 30.0, "pursuit": 48.0, "detection": 295.0, "leash": 400.0, "reward": 32000, "respawn": 22.0, "scale": Vector3(1.4, 1.2, 1.7), "color": Color("b788fa")},
	"Overlord": {"hull": 60000.0, "shield": 30000.0, "damage": 32000.0, "interval": 0.75, "range": 270.0, "speed": 18.0, "pursuit": 28.0, "detection": 310.0, "leash": 415.0, "reward": 50000, "respawn": 26.0, "scale": Vector3(2.0, 1.8, 1.5), "color": Color("ed70c1")},
	# Orchard defence machines. The Custodian's interval applies within a three-shot burst.
	"Needle": {"hull": 40000.0, "shield": 20000.0, "damage": 20000.0, "interval": 0.8, "range": 260.0, "speed": 43.0, "pursuit": 64.0, "detection": 300.0, "leash": 430.0, "reward": 36000, "respawn": 24.0, "scale": Vector3.ONE, "color": Color("86e689")},
	"Grafter": {"hull": 66000.0, "shield": 42000.0, "damage": 32000.0, "interval": 0.8, "range": 265.0, "speed": 16.0, "pursuit": 32.0, "detection": 310.0, "leash": 420.0, "reward": 58000, "respawn": 30.0, "scale": Vector3.ONE, "color": Color("ffc352")},
	"Custodian": {"hull": 140000.0, "shield": 70000.0, "damage": 38000.0, "interval": 0.4, "range": 270.0, "speed": 11.0, "pursuit": 24.0, "detection": 310.0, "leash": 415.0, "reward": 120000, "respawn": 60.0, "scale": Vector3.ONE, "color": Color("e6eba3")},
	# Vashar Gate arena only. The run director spawns them; detection covers the arena and they never leash.
	"Shardling": {"hull": 4000.0, "shield": 2000.0, "damage": 2200.0, "interval": 0.85, "range": 220.0, "speed": 30.0, "detection": 2400.0, "leash": 5000.0, "reward": 1500, "respawn": 0.0, "scale": Vector3.ONE, "color": Color("c86bff")},
	"Spireguard": {"hull": 16000.0, "shield": 8000.0, "damage": 7500.0, "interval": 0.8, "range": 250.0, "speed": 17.0, "detection": 2400.0, "leash": 5000.0, "reward": 7000, "respawn": 0.0, "scale": Vector3.ONE, "color": Color("ff5fa8")},
	"Mothership": {"hull": 200000.0, "shield": 100000.0, "damage": 18000.0, "interval": 0.55, "range": 270.0, "speed": 5.0, "detection": 2400.0, "leash": 5000.0, "reward": 120000, "respawn": 0.0, "scale": Vector3.ONE, "color": Color("9b5cff"), "radius": 16.0},
	# Korrath Gate arena only; authored siege-engineer hulls use orange furnace cores.
	"Husk": {"hull": 8000.0, "shield": 4000.0, "damage": 4000.0, "interval": 0.8, "range": 230.0, "speed": 34.0, "detection": 2400.0, "leash": 5000.0, "reward": 3000, "respawn": 0.0, "scale": Vector3(0.9, 0.7, 1.2), "color": Color("ff8a3d")},
	"Bulwark": {"hull": 36000.0, "shield": 18000.0, "damage": 14000.0, "interval": 0.85, "range": 260.0, "speed": 15.0, "detection": 2400.0, "leash": 5000.0, "reward": 15000, "respawn": 0.0, "scale": Vector3(1.4, 1.2, 1.3), "color": Color("d0562a")},
	"Siegebreaker": {"hull": 500000.0, "shield": 250000.0, "damage": 30000.0, "interval": 0.5, "range": 270.0, "speed": 3.0, "detection": 2400.0, "leash": 5000.0, "reward": 300000, "respawn": 0.0, "scale": Vector3(1.6, 0.8, 1.6), "color": Color("ffb35c"), "radius": 22.0},
	# Sylith Gate arena only; authored ceramic hulls. Their "scale" is unused: the models are sized uniformly.
	"Wisp": {"hull": 14000.0, "shield": 9000.0, "damage": 7000.0, "interval": 0.7, "range": 240.0, "speed": 40.0, "detection": 2400.0, "leash": 5000.0, "reward": 6000, "respawn": 0.0, "scale": Vector3(0.8, 0.5, 1.3), "color": Color("4fe3d2")},
	"Veilcaster": {"hull": 70000.0, "shield": 40000.0, "damage": 24000.0, "interval": 0.85, "range": 270.0, "speed": 14.0, "detection": 2400.0, "leash": 5000.0, "reward": 30000, "respawn": 0.0, "scale": Vector3(1.1, 1.6, 1.1), "color": Color("2fa8c9")},
	"Ascendant": {"hull": 1000000.0, "shield": 500000.0, "damage": 50000.0, "interval": 0.5, "range": 270.0, "speed": 2.0, "detection": 2400.0, "leash": 5000.0, "reward": 600000, "respawn": 0.0, "scale": Vector3(1.0, 1.8, 1.0), "color": Color("a6fff2"), "radius": 26.0},
	# Station assault only; see StationAssault, which moves their homes and scales the Harbinger.
	"Harbinger": {"hull": 70000.0, "shield": 30000.0, "damage": 4500.0, "interval": 0.9, "range": 280.0, "speed": 13.0, "detection": 320.0, "leash": 5000.0, "reward": 10000, "respawn": 0.0, "scale": Vector3(2.4, 2.0, 1.8), "color": Color("ff4d5e"), "radius": 18.0, "model": "Overlord"},
	"Shield Drone": {"hull": 1500.0, "shield": 750.0, "damage": 1200.0, "interval": 1.1, "range": 200.0, "speed": 34.0, "detection": 220.0, "leash": 5000.0, "reward": 400, "respawn": 0.0, "scale": Vector3(0.6, 0.6, 0.8), "color": Color("ff9fd0"), "model": "Skirmisher"},
}

var alien_id: int = 0
## Interceptors are dispatched by the campaign and never randomly respawn.
var interceptor := false
var kind: String = "Sentinel"
var _motion: AlienMotion
var _drive: AlienDrive
var _rest := Basis.IDENTITY
var lean := Basis.IDENTITY # Drawn attitude relative to the body; the shield follows it.
var _scout_lean := 0.0
var home_position := Vector3(0.0, 8.0, -440.0)
var patrol_time: float = 0.0
var engaged: bool = false
var blooming := false # Replicated from the start of the warning through the last shot.
var returning: bool = false
var return_time: float = 0.0
var recovery_time: float = 0.0
var life: int = 0
var respawn: float = 0.0
var contributors: Array[int] = []
# Weapons outrange detection; whoever damaged this life stays a target while eligible.
var last_attacker: Pilot = null
var tactics := Tactics.new()
var attack := new_attack()
var snapshot_goal: Dictionary = {}
## Client: buffered snapshot transforms drawn by SessionCombat.interpolate().
var snapshot_buffer := SnapshotBuffer.new()
static var _rocket_reach := -1.0


## Client: forgets replicated state at a discontinuity (session start or end,
## or a map change); the next snapshot snaps to the server's state.
func clear_snapshots() -> void:
	snapshot_goal.clear()
	snapshot_buffer.clear()


func tuning() -> Dictionary:
	return TYPES[kind]


## The type whose authored hull this type flies.
static func model_kind(alien_kind: String) -> String:
	return TYPES[alien_kind].get("model", alien_kind)


static func model_scene(alien_kind: String) -> Node3D:
	if OrchardModel.PETALS.has(alien_kind):
		var orchard := OrchardModel.new(alien_kind, VISUAL_DIAMETERS[alien_kind])
		orchard.scale *= float(VISUAL_SCALE[alien_kind])
		AlienDrive.attach(orchard, alien_kind)
		return orchard
	if not VISUAL_DIAMETERS.has(alien_kind):
		var root := SectorVisuals.ship_model(true)
		root.scale = TYPES[alien_kind]["scale"] * float(VISUAL_SCALE[alien_kind])
		var surface := SectorVisuals.material(TYPES[alien_kind]["color"])
		for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			if part.mesh is BoxMesh:
				part.material_override = surface
		return root
	var scene: PackedScene = load("res://assets/aliens/%s.glb" % model_kind(alien_kind).to_lower())
	var instance := scene.instantiate() as Node3D
	instance.scale *= float(VISUAL_SCALE[alien_kind])
	# The Sylith hulls carry their own baked finish.
	if not MUZZLES.has(alien_kind):
		AlienFinish.apply(instance, alien_kind)
	AlienDrive.attach(instance, model_kind(alien_kind))
	return instance


func _ready() -> void:
	var stats := tuning()
	max_hull = stats["hull"]
	max_shield = stats["shield"]
	shield_absorption = 0.8
	laser_damage = stats["damage"]
	laser_interval = stats["interval"]
	laser_range = stats["range"]
	super._ready()
	if stats.has("radius"):
		for child in get_children():
			if child is CollisionShape3D:
				(child.shape as SphereShape3D).radius = stats["radius"]
	if render_enabled:
		remove_child(model)
		model.queue_free()
		model = model_scene(kind)
		add_child(model)
		_motion = AlienMotion.new(kind)
		_drive = model.get_node_or_null("Drive")
		_rest = model.basis
		SectorVisuals.configure_texture_filtering(model, SectorVisuals.texture_filtering_enabled(self))
	set_process(render_enabled)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_motion.reset()
		return
	# Only the artwork leans. AI, aim and collision stay with the body.
	var sector := SectorVisuals.sector_of(self)
	var reduced := sector != null and sector.settings.reduce_motion
	var attitude := _motion.advance(global_transform, reduced, delta)
	if kind == "Scout":
		attitude *= _scout_attitude(reduced, delta)
	elif kind == "Skirmisher":
		attitude *= _skirmisher_attitude()
	lean = attitude
	model.basis = attitude * _rest
	if model is OrchardModel:
		model.animate(delta, engaged, shield <= 0.0, blooming, reduced)
	if _drive != null:
		_drive.present(_motion.throttle, _motion.bend)


func _skirmisher_attitude() -> Basis:
	# A level head-on approach hides the swept wings against the tank tops.
	# Expose the upper plates at range without pitching the physics body.
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Basis.IDENTITY
	return Basis(Vector3.RIGHT, deg_to_rad(-12.0) * smoothstep(60.0, 110.0, global_position.distance_to(camera.global_position)))


func _scout_attitude(reduced: bool, delta: float) -> Basis:
	# Lean into the attack, further as the shield fails.
	var goal := 0.0
	if engaged and not returning:
		goal = 0.18 if reduced else 0.32 + 0.32 * (1.0 - shield / max_shield)
	_scout_lean = lerpf(_scout_lean, goal, 1.0 - exp(-delta * 5.2))
	return Basis(Vector3.FORWARD, _scout_lean) * Basis(Vector3.RIGHT, -0.32 * _scout_lean)


func available() -> bool:
	return alive and not returning


func new_attack() -> Attacks:
	var next := Attacks.new()
	next.reported.connect(attacked.emit)
	return next


func reset_encounter(restore_health: bool = true) -> void:
	life += 1
	contributors.clear()
	engaged = false
	last_attacker = null
	tactics = Tactics.new()
	attack = new_attack()
	collision_mask = 3
	blooming = false
	recovery_time = 0.0
	if restore_health:
		reset_health()


func tick_combat(delta: float) -> void:
	super.tick_combat(delta) # Alien shields use the same delay and rate as pilots.
	if not simulation_authority or not alive:
		return
	if engaged:
		recovery_time = 0.0
	else:
		recovery_time = minf(HULL_RESET_DELAY, recovery_time + delta)
		if recovery_time >= HULL_RESET_DELAY:
			hull = max_hull


# Falls back to the last attacker when no pilot is inside detection range.
func pursue_target(player: Pilot) -> Pilot:
	if is_instance_valid(player):
		return player
	if is_instance_valid(last_attacker) and last_attacker.alive and last_attacker.map_id == map_id and not last_attacker.get_meta("docked", false) and not SectorMaps.protected(last_attacker):
		return last_attacker
	last_attacker = null
	return null


# Check before pilot fire as well as movement, so a lethal shot cannot win a leash reset race.
func check_retreat(player: Pilot) -> void:
	if not available():
		return
	player = pursue_target(player)
	if position.distance_to(home_position) >= tether() or (engaged and not is_instance_valid(player)):
		returning = true
		return_time = 0.0
		# Invalidate stale fire and rewards without erasing the damage just dealt.
		reset_encounter(false)


func take_damage(amount: float, attacker: SpaceShip) -> void:
	if not available() or position.distance_to(home_position) >= tether():
		return
	# Protected pilots cannot farm enemies that are forbidden to retaliate.
	if attacker != null and attacker.map_id != map_id:
		return
	if attacker is Pilot and SectorMaps.protected(attacker):
		return
	if simulation_authority and amount > 0.0:
		engaged = true
		recovery_time = 0.0
		if attacker is Pilot:
			last_attacker = attacker as Pilot
	super.take_damage(amount, attacker)


func _init() -> void:
	hostile = true


## Whether the last attacker is still worth chasing: near enough to detect, or
## still landing hits from beyond this alien's own weapon range.
func hunting() -> bool:
	return is_instance_valid(last_attacker) and last_attacker.alive and last_attacker.map_id == map_id \
		and (time_since_hit < CHASE_MEMORY or position.distance_to(last_attacker.position) < float(tuning()["detection"]))


## How far from home this alien fights before it gives up and returns.
func tether() -> float:
	return float(tuning()["leash"]) * (CHASE_LEASH if hunting() else 1.0)


## An alien under fire from a pilot beyond its weapons sprints to close the gap,
## and one that gave up the hunt sprints back inside its leash.
func flight_speed(player: Pilot) -> float:
	var stats := tuning()
	if returning or (engaged and hunting() and position.distance_to(player.position) > laser_range * PURSUIT_RANGE):
		return float(stats.get("pursuit", stats["speed"]))
	return float(stats["speed"])


## Braking distance kept inside the leash, so maneuvers and a resumed fight
## do not carry the alien straight back across it.
func leash_margin() -> float:
	var speed := float(tuning()["speed"])
	return speed * speed / (2.0 * ACCELERATION) + 2.0


## The farthest a pilot can hit from: its lasers or the longest rocket.
static func weapon_reach(pilot: Pilot) -> float:
	if _rocket_reach < 0.0:
		for info: Dictionary in Ammunition.ROCKETS.values():
			_rocket_reach = maxf(_rocket_reach, float(info["range"]))
	return maxf(pilot.laser_range, _rocket_reach)


func fly(delta: float, player: Pilot, _station_position: Vector3) -> void:
	if not simulation_authority:
		return
	patrol_time += delta
	var homing := returning
	if returning:
		# The return ends once the alien is back inside its leash. From there it
		# flies home as an ordinary patrol that pilots can attack and re-engage.
		# A rock or ship can block direct flight. Never strand an invulnerable spawn slot.
		return_time += delta
		var inside := position.distance_to(home_position) <= float(tuning()["leash"]) - leash_margin()
		if inside or return_time >= RETURN_TIMEOUT:
			if not inside:
				position = home_position
				velocity = Vector3.ZERO
			returning = false
	check_retreat(player)
	player = pursue_target(player)
	engaged = is_instance_valid(player) and player.alive
	engaged = engaged and player.map_id == map_id and not player.get_meta("docked", false) and not SectorMaps.protected(player)
	engaged = engaged and (player == last_attacker or global_position.distance_to(player.global_position) < float(tuning()["detection"]))
	engaged = engaged and not returning
	if engaged:
		recovery_time = 0.0
	var destination := home_position + Vector3(sin(patrol_time * 0.22) * 18.0, sin(patrol_time * 0.35) * 8.0, 0.0)
	if returning or homing:
		destination = home_position
	if engaged:
		var course := tactics.steer(self, player, delta)
		attack.tick(self, player, delta)
		destination = position if attack.aiming() else position + course
		# Close on a pilot that shoots from out of range, even past the leash.
		# Otherwise hold there, with room to brake, while the pilot could still
		# hit or detect us. One that leaves that reach ends the encounter.
		# A Custodian with its petals open and an aiming attacker brake where they are.
		var leash := float(tuning()["leash"])
		if not blooming and not attack.aiming() and not hunting() and player.position.distance_to(home_position) < leash + maxf(weapon_reach(player), float(tuning()["detection"])):
			destination = home_position + (destination - home_position).limit_length(leash - leash_margin())
	else:
		attack.idle(self, delta)
	var offset := destination - global_position
	if not attack.charging():
		# Brake hard to aim, so a pursuer stops near the line it shows.
		var rate := ACCELERATION * (AIM_BRAKING if engaged and attack.aiming() else 1.0)
		velocity = velocity.move_toward(offset.limit_length(1.0) * minf(flight_speed(player) * (tactics.pace if engaged else 1.0), offset.length()), delta * rate)
	var direction := offset if not engaged else attack.aim if attack.aiming() or attack.charging() else tactics.aim
	if direction.length_squared() > 0.1:
		var unit := direction.normalized()
		var look_up := Vector3.UP
		if absf(unit.dot(look_up)) > 0.98:
			# Near a vertical heading, carry the current roll through the pole.
			look_up = global_basis.y
			if absf(unit.dot(look_up)) > 0.98:
				look_up = global_basis.z
		# Compare a local direction; approximate point equality grows with map origins.
		var desired := Basis.looking_at(direction, look_up)
		global_basis = global_basis.slerp(desired, minf(1.0, delta * 3.0)).orthonormalized()
	move_and_slide()
	attack.moved(self)
	if kind == "Custodian":
		blooming = engaged and tactics.burst(self, player)
	elif engaged and not attack.busy() and tactics.can_fire and shot_cooldown <= 0.0:
		if try_fire(player):
			shot_cooldown /= tactics.pace
		elif tactics.sidestep <= 0.0 and tactics.phase == 0:
			# An eligible, in-arc target in range was occluded by terrain
			# or a wingmate. Keep moving to the same side for a full turn.
			var line := player.position - position
			if line.length() <= laser_range and -basis.z.dot(line.normalized()) >= firing_arc_cosine:
				tactics.sidestep = 1.5
