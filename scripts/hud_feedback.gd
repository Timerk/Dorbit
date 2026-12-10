class_name HudFeedback
extends RefCounted
## Pooled combat feedback for the flight HUD: floating damage numbers, hit
## markers and kill confirmations. Health is observed from authoritative ship
## state each frame, so offline, listen-host and client snapshots all work.
## Fixed-size packed arrays are reused, so steady combat allocates nothing
## beyond each new number's short string.

const SIZE := 24
const LIFE := 0.95
const HIT_TIME := 0.22
const KILL_TIME := 0.6
## Ignore tiny regeneration rounding and snapshot noise.
const MIN_DAMAGE := 0.5
const DRIFT := [-18.0, 10.0, -6.0, 20.0, -24.0, 4.0]

var world := PackedVector3Array()
var age := PackedFloat32Array()
var texts := PackedStringArray()
var colors := PackedColorArray()
var sizes := PackedInt32Array()
var drift := PackedFloat32Array()
var next := 0
var spawned := 0
## Last observed shield, hull and alive state per alien id.
var health: Dictionary[int, Vector3] = {}
var hit_time := 0.0
var hit_world := Vector3.ZERO
var kill_time := 0.0
var kill_world := Vector3.ZERO


func _init() -> void:
	world.resize(SIZE)
	age.resize(SIZE)
	age.fill(-1.0)
	texts.resize(SIZE)
	colors.resize(SIZE)
	sizes.resize(SIZE)
	drift.resize(SIZE)


## Starts a damage number, reusing the oldest slot when every slot is busy.
func spawn(location: Vector3, amount: float, color: Color, pixels: int) -> int:
	var index := next
	next = (next + 1) % SIZE
	world[index] = location
	age[index] = 0.0
	texts[index] = str(roundi(amount))
	colors[index] = color
	sizes[index] = pixels
	# Alternate sideways drift so consecutive numbers do not stack exactly.
	drift[index] = DRIFT[spawned % DRIFT.size()]
	spawned += 1
	return index


func active() -> int:
	var count := 0
	for value in age:
		if value >= 0.0:
			count += 1
	return count


func tick(delta: float) -> void:
	for index in SIZE:
		if age[index] >= 0.0:
			age[index] += delta
			if age[index] >= LIFE:
				age[index] = -1.0
	hit_time = maxf(0.0, hit_time - delta)
	kill_time = maxf(0.0, kill_time - delta)


## Compares an alien's health with the last frame and reports any loss.
## The locked target shows a hit marker and full-size numbers; other aliens
## show smaller, dimmer numbers so wingman and teammate fire stays readable.
func observe(alien: Alien, locked: bool) -> void:
	var now := Vector3(alien.shield, alien.hull, 1.0 if alien.alive else 0.0)
	var before: Vector3 = health.get(alien.alien_id, now)
	health[alien.alien_id] = now
	if before.z < 0.5:
		return
	var loss := maxf(0.0, before.x - now.x) + maxf(0.0, before.y - now.y)
	if loss >= MIN_DAMAGE and (alien.visible or now.z < 0.5):
		var hull_hit := before.y - now.y > MIN_DAMAGE
		var color := Color("ffd27a") if hull_hit else FlightHud.CYAN
		if not locked:
			color.a = 0.6
		spawn(alien.global_position, loss, color, 22 if locked else 15)
		if locked:
			hit_time = HIT_TIME
			hit_world = alien.global_position
	if now.z < 0.5:
		kill_time = KILL_TIME
		kill_world = alien.global_position


## Clears remembered health, so a rescue or a map change shows no stale losses.
func reset() -> void:
	health.clear()
	age.fill(-1.0)
	hit_time = 0.0
	kill_time = 0.0


## Where an edge arrow sits for a contact outside `bounds`, as position (x, y)
## and unit direction (z, w) from the screen center. Contacts behind the camera
## project mirrored, so their direction is flipped.
static func edge_marker(point: Vector2, behind: bool, center: Vector2, bounds: Rect2) -> Vector4:
	var direction := point - center
	if behind:
		direction = -direction
	if direction.length_squared() < 0.01:
		direction = Vector2.DOWN
	direction = direction.normalized()
	var middle := bounds.get_center()
	var extent := bounds.size * 0.5
	var reach := minf(extent.x / maxf(absf(direction.x), 0.001), extent.y / maxf(absf(direction.y), 0.001))
	var edge := middle + direction * reach
	return Vector4(edge.x, edge.y, direction.x, direction.y)
