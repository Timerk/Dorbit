class_name HudFeedback
extends RefCounted
## Pooled combat feedback for the flight HUD: floating damage numbers, hit
## markers and kill confirmations. Health is observed from authoritative ship
## state each frame, so offline, listen-host and client snapshots all work.
## Fixed-size packed arrays are reused, so steady combat allocates nothing
## beyond each new number's short string.

const SIZE := 24
const LIFE := 0.95
const FADE_IN := 0.04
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
## RISE * MERGE_TIME / LIFE (about 32 px) apart for life, more than the tallest
## settled heavy number's digits.
const RISE := 122.0
## Spawn pop: starts POP_PEAK times larger and eases out over POP_TIME.
const POP_TIME := 0.16
const POP_PEAK := 1.45
## A hit worth this share of the alien's total health draws at full weight.
const HEAVY_SHARE := 0.35
## Size multiplier at full weight, and the extra for a killing blow.
const HEAVY_SCALE := 0.28
const KILL_SCALE := 0.12
## Rajdhani digit height as a share of the font size.
const DIGIT_HEIGHT := 0.66
const DIGIT_WIDTH := 0.46

var world := PackedVector3Array()
var age := PackedFloat32Array()
## Fade the previous volley as its replacement appears on the same ship.
var fade_start := PackedFloat32Array()
## Seconds since a number last changed, for its pop.
var pop := PackedFloat32Array()
var amounts := PackedFloat32Array()
var texts := PackedStringArray()
var colors := PackedColorArray()
var sizes := PackedInt32Array()
## Alien id per slot (-1 for none) and its horizontal lane.
var owners := PackedInt32Array()
var lanes := PackedInt32Array()
## Total alien health per slot (0 when unknown), for the hit's weight.
var references := PackedFloat32Array()
## 1 when the number includes a killing blow.
var kills := PackedByteArray()
var next := 0
var spawned := 0
var merged := 0
## Last observed shield, hull and alive state per alien id.
var health: Dictionary[int, Vector3] = {}
var hit_time := 0.0
var hit_target_id := 0
var kill_time := 0.0
var kill_world := Vector3.ZERO
var destroyed_lock: Alien
var confirmation_time := 0.0
var confirmation_world := Vector3.ZERO


func _init() -> void:
	# Packed arrays are values, so each member is resized directly.
	world.resize(SIZE)
	age.resize(SIZE)
	fade_start.resize(SIZE)
	pop.resize(SIZE)
	amounts.resize(SIZE)
	texts.resize(SIZE)
	colors.resize(SIZE)
	sizes.resize(SIZE)
	owners.resize(SIZE)
	lanes.resize(SIZE)
	references.resize(SIZE)
	kills.resize(SIZE)
	age.fill(-1.0)
	owners.fill(-1)


## Starts a damage number, or adds to the alien's newest one when that is younger
## than MERGE_TIME. A full pool reuses its oldest slot. Returns the slot used.
func spawn(location: Vector3, amount: float, color: Color, pixels: int, owner: int = -1, reference: float = 0.0, kill: bool = false) -> int:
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
		if kill:
			kills[newest] = 1
		merged += 1
		return newest
	if newest >= 0:
		fade_start[newest] = age[newest]
	var slot := next
	next = (next + 1) % SIZE
	world[slot] = location
	age[slot] = 0.0
	fade_start[slot] = LIFE
	pop[slot] = 0.0
	amounts[slot] = amount
	texts[slot] = str(roundi(amount))
	colors[slot] = color
	sizes[slot] = pixels
	owners[slot] = owner
	references[slot] = reference
	kills[slot] = 1 if kill else 0
	lanes[slot] = (lane_count if owner >= 0 else spawned) % LANES.size()
	spawned += 1
	return slot


## Screen offset of a number from its anchor: its lane from the first frame and
## a steady rise over its lifetime.
func offset(index: int) -> Vector2:
	var progress := clampf(age[index] / LIFE, 0.0, 1.0)
	var lane: float = LANES[lanes[index]]
	return Vector2(lane * (1.0 + 0.3 * progress), -30.0 - RISE * progress)


## Size multiplier that replays a short pop each time a number changes,
## easing out from POP_PEAK.
func pop_scale(index: int) -> float:
	var rest := maxf(0.0, 1.0 - pop[index] / POP_TIME)
	return 1.0 + (POP_PEAK - 1.0) * rest * rest * rest


## 0 for a light hit, 1 for a hit worth HEAVY_SHARE of the alien's health or a kill.
func weight(index: int) -> float:
	if kills[index] == 1:
		return 1.0
	if references[index] <= 0.0:
		return 0.0
	return clampf(amounts[index] / (references[index] * HEAVY_SHARE), 0.0, 1.0)


## Font size multiplier for a number's weight, kill and pop.
func scale(index: int) -> float:
	var settled := 1.0 + HEAVY_SCALE * weight(index) + KILL_SCALE * kills[index]
	return settled * pop_scale(index)


## Opacity over a number's life: a quick fade in, a hold and a gentle fade out.
func opacity(index: int) -> float:
	var progress := clampf(age[index] / LIFE, 0.0, 1.0)
	var fade := clampf((age[index] - fade_start[index]) / FADE_IN, 0.0, 1.0)
	return clampf(age[index] / FADE_IN, 0.0, 1.0) * (1.0 - smoothstep(0.5, 1.0, progress)) * (1.0 - fade)


## Screen-space digit box of a number relative to its anchor, centered on its offset.
func box(index: int) -> Rect2:
	var pixels := sizes[index] * scale(index)
	var extent := Vector2(texts[index].length() * DIGIT_WIDTH * pixels, DIGIT_HEIGHT * pixels)
	return Rect2(offset(index) - extent * 0.5, extent)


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
	confirmation_time = maxf(0.0, confirmation_time - delta)
	destroyed_lock = null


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
		var color := FlightHud.DAMAGE_HULL if hull_hit else FlightHud.DAMAGE_SHIELD
		if not locked:
			color.a = 0.6
		spawn(alien.global_position, loss, color, 22 if locked else 15, alien.alien_id, alien.max_shield + alien.max_hull, now.z < 0.5)
		if locked:
			hit_time = HIT_TIME
			hit_target_id = alien.get_instance_id()
	if now.z < 0.5:
		kill_time = KILL_TIME
		kill_world = alien.global_position
		# Other kills keep their own mark while the caption fades.
		if locked or alien == destroyed_lock:
			confirmation_time = KILL_TIME
			confirmation_world = kill_world


func hit_strength(target: SpaceShip) -> float:
	if hit_time > 0.0 and is_instance_valid(target) and target.get_instance_id() == hit_target_id:
		return hit_time / HIT_TIME
	return 0.0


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
	hit_target_id = 0
	kill_time = 0.0
	confirmation_time = 0.0
	destroyed_lock = null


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
