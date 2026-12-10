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
## Horizontal lanes (pixels) applied from the first frame, so consecutive
## numbers on one alien never share a column.
const LANES := [0.0, -26.0, 24.0, -12.0, 14.0, -34.0]
## Hits on the same alien within this many seconds add to its newest number.
const MERGE_TIME := 0.25
## Numbers rise linearly, so two numbers started MERGE_TIME apart stay at least
## RISE * MERGE_TIME / LIFE (about 26 px, above one 22 px row) apart for life.
const RISE := 100.0
const POP_TIME := 0.12

var world := PackedVector3Array()
var age := PackedFloat32Array()
## Seconds since a number last changed, for its pop.
var pop := PackedFloat32Array()
var amounts := PackedFloat32Array()
var texts := PackedStringArray()
var colors := PackedColorArray()
var sizes := PackedInt32Array()
## Alien id per slot (-1 for none) and its horizontal lane.
var owners := PackedInt32Array()
var lanes := PackedInt32Array()
var next := 0
var spawned := 0
var merged := 0
## Last observed shield, hull and alive state per alien id.
var health: Dictionary[int, Vector3] = {}
var hit_time := 0.0
var hit_world := Vector3.ZERO
var kill_time := 0.0
var kill_world := Vector3.ZERO


func _init() -> void:
	# Packed arrays are values, so each member is resized directly.
	world.resize(SIZE)
	age.resize(SIZE)
	pop.resize(SIZE)
	amounts.resize(SIZE)
	texts.resize(SIZE)
	colors.resize(SIZE)
	sizes.resize(SIZE)
	owners.resize(SIZE)
	lanes.resize(SIZE)
	age.fill(-1.0)
	owners.fill(-1)


## Starts a damage number, or adds to the alien's newest one when that is younger
## than MERGE_TIME. A full pool reuses its oldest slot. Returns the slot used.
func spawn(location: Vector3, amount: float, color: Color, pixels: int, owner: int = -1) -> int:
	var newest := -1
	var lane_count := 0
	for index in SIZE:
		if age[index] < 0.0 or owners[index] != owner or owner < 0:
			continue
		lane_count += 1
		if newest < 0 or age[index] < age[newest]:
			newest = index
	if newest >= 0 and age[newest] < MERGE_TIME:
		amounts[newest] += amount
		texts[newest] = str(roundi(amounts[newest]))
		world[newest] = location
		pop[newest] = 0.0
		# Hull damage wins over shield-only colour once merged.
		if color.r > colors[newest].r:
			colors[newest] = color
		merged += 1
		return newest
	var slot := next
	next = (next + 1) % SIZE
	world[slot] = location
	age[slot] = 0.0
	pop[slot] = 0.0
	amounts[slot] = amount
	texts[slot] = str(roundi(amount))
	colors[slot] = color
	sizes[slot] = pixels
	owners[slot] = owner
	lanes[slot] = (lane_count if owner >= 0 else spawned) % LANES.size()
	spawned += 1
	return slot


## Screen offset of a number from its anchor: its lane from the first frame and
## a steady rise over its lifetime.
func offset(index: int) -> Vector2:
	var progress := clampf(age[index] / LIFE, 0.0, 1.0)
	var lane: float = LANES[lanes[index]]
	return Vector2(lane * (1.0 + 0.3 * progress), -30.0 - RISE * progress)


## Size multiplier that replays a short pop each time a number changes.
func pop_scale(index: int) -> float:
	return 1.0 + 0.4 * maxf(0.0, 1.0 - pop[index] / POP_TIME)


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
			pop[index] += delta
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
		spawn(alien.global_position, loss, color, 22 if locked else 15, alien.alien_id)
		if locked:
			hit_time = HIT_TIME
			hit_world = alien.global_position
	if now.z < 0.5:
		kill_time = KILL_TIME
		kill_world = alien.global_position


## Records health without feedback, so changes while paused do not arrive as
## one large number on resume.
func remember(alien: Alien) -> void:
	health[alien.alien_id] = Vector3(alien.shield, alien.hull, 1.0 if alien.alive else 0.0)


## Clears remembered health, so a rescue or a map change shows no stale losses.
func reset() -> void:
	health.clear()
	age.fill(-1.0)
	owners.fill(-1)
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
