class_name AttackWarning
extends Node3D
## Draws one telegraphed alien attack from the authority's events: the gathering
## charge, the committed line and what travels along it. Cosmetic only.
##
## Warnings are information, so they stay at every effects level: Off keeps the
## lines and bolts and drops the decoration. They reuse the warmed glow material,
## count outside the transient effect budget and are bounded by the alien roster.

const WIND_COLOR := Color("ffb23e")
const LOCK_COLOR := Color("ff4a2c")
const FADE := 0.25

var sector: Sector
var key: String
var shooter: WeakRef
var life := 0
var kind := ""
var attack := ""
## The local pilot is the one being aimed at.
var on_me := false
var locked := false
var fading := -1.0
## Seconds since this stage began on the local pilot's timeline.
var age := 0.0
var wind_time := 1.0
var speed := 0.0
var travel := 0.0
var directions := PackedVector3Array()
var core: MeshInstance3D
var ring: MeshInstance3D
var lanes: Array[MeshInstance3D] = []
var heads: Array[MeshInstance3D] = []
var tails: Array[MeshInstance3D] = []
var launched := false


static func present(parent: Sector, event: Dictionary, late: float = 0.0) -> void:
	if parent.dedicated_server:
		return
	var id := "%d:%d:%d" % [event["alien"], event["life"], event["id"]]
	var warning: AttackWarning = parent.attack_warnings.get(id)
	var stage: String = event["stage"]
	if stage in ["wind", "lock"]:
		if warning == null:
			warning = open(parent, id, event)
			if warning == null:
				return
		if stage == "wind":
			warning.wind_time = event["time"]
			warning.age = maxf(0.0, late)
			warning.cue("attack_wind")
		else:
			warning.commit(event, late)
	elif warning != null:
		match stage:
			"cancel": warning.fade()
			"blocked", "hit": warning.strike(event)


static func open(parent: Sector, id: String, event: Dictionary) -> AttackWarning:
	var alien: Alien = parent.world_aliens.get(event["alien"])
	if not is_instance_valid(alien) or not alien.alive or alien.map_id != parent.map_id:
		return null
	var data := Alien.Attacks.info(event["kind"])
	if data.is_empty():
		return null
	var warning := AttackWarning.new()
	warning.sector = parent
	warning.key = id
	warning.shooter = weakref(alien)
	warning.life = event["life"]
	warning.kind = event["kind"]
	warning.attack = data["attack"]
	warning.speed = data["speed"]
	warning.on_me = int(event["target"]) == (parent.multiplayer.get_unique_id() if parent.session.active else 1)
	parent.attack_warnings[id] = warning
	parent.add_child(warning)
	warning.global_position = alien.global_position
	warning.add_to_group("attack_warnings")
	var size := hull_size(alien)
	warning.core = warning.glow(Vector3.ONE * size, WIND_COLOR)
	warning.core.set_instance_shader_parameter("star", true)
	warning.core.set_instance_shader_parameter("energy", 2.0)
	if SectorVisuals.effects_quality(parent) > 0:
		warning.ring = warning.glow(Vector3.ONE * size * 5.0, WIND_COLOR)
		warning.ring.set_instance_shader_parameter("ring", true)
	return warning


## Mean half axis of the alien's drawn shield, so the glow matches its hull.
static func hull_size(alien: Alien) -> float:
	var axes: Vector3 = Alien.SHIELD_RADII[alien.kind]
	return (axes.x + axes.y + axes.z) / 3.0 * float(Alien.VISUAL_SCALE[alien.kind])


func glow(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := SectorVisuals.effect_mesh(self, "glow", "glow_material", Vector3.ZERO, size)
	mesh.set_instance_shader_parameter("tint", color)
	mesh.set_instance_shader_parameter("opacity", 0.0)
	mesh.extra_cull_margin = 20.0
	return mesh


func beam(width: float, color: Color) -> MeshInstance3D:
	var mesh := glow(Vector3(width, 1.0, 1.0), color)
	mesh.set_instance_shader_parameter("beam", true)
	return mesh


func cue(name: String) -> void:
	SectorVisuals.sound(sector, name, global_position, {"incoming": on_me})


func commit(event: Dictionary, late: float) -> void:
	if locked:
		return
	locked = true
	# The next shot of a volley may already be winding up on its own warning.
	global_position = event["origin"]
	directions = event["directions"]
	travel = event["travel"]
	age = clampf(late, 0.0, Alien.Attacks.LOCK + travel / speed)
	var radius := float(Alien.Attacks.info(kind)["radius"])
	for direction in directions:
		# A thin bright line inside a faint corridor as wide as the danger.
		for width: float in [1.1, radius * 2.0]:
			var lane := beam(width, LOCK_COLOR)
			stretch(lane, direction, 0.0, travel)
			lanes.append(lane)
		var head := glow(Vector3.ONE * radius * 1.1, LOCK_COLOR)
		head.set_instance_shader_parameter("star", true)
		head.set_instance_shader_parameter("energy", 3.0)
		heads.append(head)
		tails.append(beam(radius * 0.45, LOCK_COLOR))
	core.set_instance_shader_parameter("tint", LOCK_COLOR)
	if ring != null:
		ring.hide()
	cue("attack_lock")


## Lays a unit beam along `direction` between two distances from the origin.
func stretch(mesh: MeshInstance3D, direction: Vector3, from: float, to: float) -> void:
	mesh.position = direction * (from + to) * 0.5
	mesh.quaternion = Quaternion(Vector3.UP, direction) if direction.y > -0.999 else Quaternion(Vector3.RIGHT, PI)
	mesh.scale.y = maxf(0.01, to - from)


## A bolt reached a hull or solid cover: stop drawing it there.
func strike(event: Dictionary) -> void:
	var index: int = event["index"]
	if index >= heads.size():
		return
	if attack != Alien.Attacks.CHARGE or event["stage"] == "blocked":
		for mesh: MeshInstance3D in [heads[index], tails[index], lanes[index * 2], lanes[index * 2 + 1]]:
			mesh.hide()
	var burst := SectorVisuals.feedback_root(sector, event["at"], 0.4)
	if burst != null:
		var flash := SectorVisuals.glow(burst, Vector3.ZERO, Vector2.ONE * 14.0, LOCK_COLOR, 0.3)
		flash.set_instance_shader_parameter("star", true)
		flash.set_instance_shader_parameter("energy", 2.5)


## 0 when the wind-up starts, 1 at the lock.
func progress() -> float:
	return 1.0 if locked else clampf(age / wind_time, 0.0, 1.0)


## Whether `pilot` still has something to dodge here.
func threatens(pilot: Pilot) -> bool:
	if not on_me or fading >= 0.0 or not pilot.alive:
		return false
	if not locked:
		return true
	# A charge held back by its leash may stop well short of the pilot.
	var distance := pilot.global_position.distance_to(global_position)
	return travel + 30.0 > distance and (age - Alien.Attacks.LOCK) * speed < distance + 15.0


## Larger is sooner to hit.
func urgency() -> float:
	return progress() + (age if locked else 0.0)


## Where the HUD points: the shooter while it aims, the approaching bolt after.
func source() -> Vector3:
	return heads[0].global_position if launched and heads.size() == 1 else global_position


func over() -> bool:
	return fading >= 0.0 or (locked and age > Alien.Attacks.LOCK + travel / speed)


func prompt() -> String:
	match attack:
		Alien.Attacks.CHARGE: return "BREAK SIDEWAYS"
		Alien.Attacks.FAN: return "CLIMB OR DIVE"
	return "CHANGE COURSE"


func fade() -> void:
	if fading < 0.0:
		fading = 0.0


func _process(delta: float) -> void:
	age += delta
	var alien := shooter.get_ref() as Alien
	if not is_instance_valid(alien) or not alien.alive or alien.life != life or alien.map_id != sector.map_id:
		fade()
	if over():
		fade()
	elif not locked and age > wind_time + 1.0:
		fade() # The lock never arrived.
	if fading >= 0.0:
		fading += delta
		if fading >= FADE:
			queue_free()
			return
	var opacity := 1.0 if fading < 0.0 else 1.0 - fading / FADE
	if not locked:
		if is_instance_valid(alien):
			global_position = alien.global_position
		var charge := progress()
		core.set_instance_shader_parameter("opacity", opacity * (0.25 + 0.75 * charge))
		if ring != null:
			ring.set_instance_shader_parameter("opacity", opacity * (0.3 + 0.7 * charge))
			if not sector.settings.reduce_motion:
				var size := hull_size(alien) * lerpf(6.0, 1.6, charge) if is_instance_valid(alien) else 1.0
				ring.scale = Vector3(size, size, 1.0)
		return
	var flight := age - Alien.Attacks.LOCK
	core.set_instance_shader_parameter("opacity", opacity * clampf(1.0 - flight * 3.0, 0.0, 1.0))
	if flight >= 0.0 and not launched:
		launched = true
		if flight < 0.5:
			cue("attack_launch")
	var front := clampf(flight * speed, 0.0, travel)
	for index in directions.size():
		# The line dims once the bolt leaves; the bolt then carries the warning.
		var line := opacity * (1.0 if flight < 0.0 else maxf(0.25, 1.0 - flight * 2.0))
		lanes[index * 2].set_instance_shader_parameter("opacity", line)
		lanes[index * 2 + 1].set_instance_shader_parameter("opacity", line * 0.14)
		if flight >= 0.0:
			heads[index].position = directions[index] * front
			heads[index].set_instance_shader_parameter("opacity", opacity)
			stretch(tails[index], directions[index], maxf(0.0, front - 22.0), front)
			tails[index].set_instance_shader_parameter("opacity", opacity * 0.9)


func _exit_tree() -> void:
	if is_instance_valid(sector) and sector.attack_warnings.get(key) == self:
		sector.attack_warnings.erase(key)


## Clears every warning at a discontinuity: a jump, a disconnect or a new session.
static func reset(from: Sector) -> void:
	for warning: AttackWarning in from.attack_warnings.values():
		warning.queue_free()
	from.attack_warnings.clear()
