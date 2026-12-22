class_name ShipWreck
extends Node3D
## A destroyed ship from its last frame alive to the last scrap: internal detonations,
## the hull letting go, sections that carry the ship's momentum and burn out.
##
## The blast root under it lives 1.2 s and holds back the loot. A wreck is separate and
## outlives it, so a boss can take ten seconds to come apart without delaying anything.
## It borrows only meshes and textures, so a respawn can reuse the ship straight away.
##
## A destruction cue may arrive before the death it belongs to is confirmed. The wreck
## then starts as fire around the ship, which is still drawn, and takes over the hull
## once adopt() confirms whose it is.

const GROUP := "hull_wrecks"
## Older wrecks burn out early when more ships die at once.
const LIMIT := 6
const LOW_LIMIT := 3
const BOSS_SIZE := 62.0
const LIGHT_BUDGET := 3 # Effect lights one wreck may hold at a time, of the shared 12.
const GAS_LIMIT := 26

enum Scale { FIGHTER, HEAVY, BOSS }


class Section:
	var cells := 0
	var nodes: Array[MeshInstance3D] = []
	var parts: Array[HullFracture.Part] = []
	var center := Vector3.ZERO # Hull space.
	var radius := 1.0
	var share := 1.0
	var position := Vector3.ZERO # World position of the centre.
	var basis := Basis.IDENTITY
	var velocity := Vector3.ZERO
	var kick := Vector3.ZERO # The blast's push, which fades into the coasting speed.
	var spin := Vector3.ZERO
	var age := 0.0
	var freed := false
	var doom := INF # Wreck age at which it starts to burn away.
	var spent := false
	var wake: GPUParticles3D

	func to_world(point: Vector3) -> Vector3:
		return position + basis * (point - center)


class Gas:
	var node: MeshInstance3D
	var velocity := Vector3.ZERO
	var section: Section # Follows this section, at `offset` in hull space.
	var offset := Vector3.ZERO
	var age := 0.0


var span := 8.0
var scale_class := Scale.FIGHTER
var quality := 2
var reduced := false
var rocket := false
var hit := Vector3.ZERO # World direction from the hull towards the shot that killed it.
var drift := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var age := 0.0
var break_time := 0.0
var end_time := 3.0
var broken := false
var hull: HullFracture
var cells: Array[HullFracture.Cell] = []
var surfaces: Dictionary[Material, ShaderMaterial] = {}
var sections: Array[Section] = []
var gases: Array[Gas] = []
var lights: Array[OmniLight3D] = []
var events: Array[Array] = [] # [time, Callable], in order.
var sun := Vector3.UP
var origin := Vector3.ZERO # Blast centre; moves with the drift until the hull breaks.


static func spawn(parent: Node3D, location: Vector3, size: float, quality_level: int, calm: bool) -> ShipWreck:
	var wreck := ShipWreck.new()
	wreck.span = size
	wreck.quality = quality_level
	wreck.reduced = calm
	wreck.scale_class = Scale.BOSS if size >= BOSS_SIZE else (Scale.HEAVY if size >= 16.0 else Scale.FIGHTER)
	wreck.origin = location
	wreck.rng.randomize()
	var limit := LOW_LIMIT if quality_level < 2 else LIMIT
	var active := parent.get_tree().get_nodes_in_group(GROUP)
	while active.size() >= limit:
		# The oldest of the smallest: a boss keeps its finale while fighters pop.
		var spare := active[0] as ShipWreck
		for other: ShipWreck in active:
			if other.scale_class < spare.scale_class:
				spare = other
		active.erase(spare)
		spare.hurry()
	parent.add_child(wreck)
	wreck.top_level = true
	wreck.global_transform = Transform3D(Basis.IDENTITY, location)
	wreck.add_to_group(GROUP)
	wreck.sun = DestructionVfx.sunlight(parent)
	return wreck


## Burn out within half a second, breaking first if the hull still holds.
func hurry() -> void:
	remove_from_group(GROUP)
	if not broken:
		events.clear()
		DestructionVfx.main_blast(self, 0.5, 1, 1.0)
	end_time = minf(end_time, age + 0.5)
	for section in sections:
		section.doom = minf(section.doom, age)
	events.clear()


## Take over the hull of a confirmed kill. Safe at any time before the wreck ends.
func adopt(source: HullFracture, motion: Vector3, impact: Vector3, by_rocket: bool) -> void:
	drift = motion
	hit = impact
	rocket = by_rocket
	if source == null or hull != null:
		return
	hull = source
	origin = hull.pose * hull.bounds.get_center() if not broken else origin
	var count: int = [7, 9, 12][scale_class]
	if quality < 2:
		count = [4, 5, 7][scale_class]
	cells = hull.cells(count, rng)
	var sites := PackedVector3Array()
	for cell in cells:
		sites.append(cell.site)
	surfaces = hull.dress(sites, span)
	var whole := Section.new()
	whole.cells = (1 << cells.size()) - 1
	measure(whole)
	whole.position = hull.pose * whole.center
	whole.basis = hull.pose.basis
	whole.velocity = drift
	whole.spin = random_axis() * rng.randf_range(0.10, 0.22) * (0.25 if reduced else 1.0) / (1.0 + span * 0.02)
	sections.append(whole)
	build(whole)
	place(whole)
	if broken:
		release()


func schedule(time: float, action: Callable) -> void:
	events.append([time, action])
	events.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	age += delta
	if not broken:
		origin += drift * delta
	while not events.is_empty() and float(events[0][0]) <= age:
		(events.pop_front()[1] as Callable).call()
	for section in sections:
		move(section, delta)
	for index in range(gases.size() - 1, -1, -1):
		if not is_instance_valid(gases[index].node):
			gases.remove_at(index)
			continue
		var gas := gases[index]
		gas.age += delta
		if gas.section != null:
			gas.node.global_position = gas.section.to_world(gas.offset)
		else:
			gas.velocity *= exp(-1.9 * delta)
			gas.node.global_position += (gas.velocity + drift * 0.8) * delta
	if age >= end_time and gases.is_empty():
		queue_free()


func _exit_tree() -> void:
	for section in sections:
		if is_instance_valid(section.wake): # The pool may be gone already.
			EffectParticles.halt(section.wake)


# --- Hull sections ------------------------------------------------------------------

func measure(section: Section) -> void:
	section.center = Vector3.ZERO
	section.share = 0.0
	for index in cells.size():
		if section.cells & (1 << index):
			section.center += cells[index].center * cells[index].share
			section.share += cells[index].share
	if section.share > 0.0:
		section.center /= section.share
	section.radius = 0.0
	for index in cells.size():
		if section.cells & (1 << index):
			section.radius = maxf(section.radius, section.center.distance_to(cells[index].center) + cells[index].radius)


## Draw the section with every mesh that reaches into its cells.
func build(section: Section) -> void:
	for part in hull.parts:
		if not reaches(part.bounds, section.cells):
			continue
		var node := MeshInstance3D.new()
		node.mesh = part.mesh
		for index in part.finishes.size():
			node.set_surface_override_material(index, surfaces[part.finishes[index]])
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		var rows := part.rest.basis.transposed()
		node.set_instance_shader_parameter("rest_x", Vector4(rows.x.x, rows.x.y, rows.x.z, part.rest.origin.x))
		node.set_instance_shader_parameter("rest_y", Vector4(rows.y.x, rows.y.y, rows.y.z, part.rest.origin.y))
		node.set_instance_shader_parameter("rest_z", Vector4(rows.z.x, rows.z.y, rows.z.z, part.rest.origin.z))
		node.set_instance_shader_parameter("cells", section.cells)
		section.nodes.append(node)
		section.parts.append(part)


## Whether any of `mask`'s cells owns some of the box, with room for a ragged edge.
func reaches(box: AABB, mask: int) -> bool:
	if hull.parts.size() == 1 or mask == (1 << cells.size()) - 1:
		return true
	for x in 3:
		for y in 3:
			for z in 3:
				var point := box.position + box.size * Vector3(x, y, z) * 0.5
				var own := INF
				var other := INF
				for index in cells.size():
					var gap := point.distance_to(cells[index].site)
					if mask & (1 << index):
						own = minf(own, gap)
					else:
						other = minf(other, gap)
				if own < other + span * 0.06:
					return true
	return false


func move(section: Section, delta: float) -> void:
	section.age += delta
	section.kick *= exp(-2.4 * delta)
	section.position += (section.velocity + section.kick) * delta
	var turn := section.spin.length()
	if turn > 0.0001:
		section.basis = (Basis(section.spin / turn, turn * delta) * section.basis).orthonormalized()
	place(section)
	var hot: float = [0.95, 1.7, 4.2][scale_class]
	if section.freed and is_inf(section.doom):
		# Pieces die one by one, the last of them just before the wreck ends.
		section.doom = maxf(age, end_time * rng.randf_range(0.66, 0.86))
	var burn := smoothstep(section.doom, minf(section.doom + end_time * 0.2, end_time), age)
	if burn > 0.0 and not section.spent:
		section.spent = true
		# Whatever fuel is left hides the end of the larger pieces.
		if quality > 1 and section.radius > span * 0.14:
			fire(section.position, section.radius * 0.75, lerpf(1.0, 2.6, clampf(span / 80.0, 0.0, 1.0)), 0.95, 0.4, section.velocity)
	for node in section.nodes:
		if not section.freed:
			var strain := clampf(age / maxf(break_time, 0.05), 0.0, 1.0)
			node.set_instance_shader_parameter("stress", strain)
			node.set_instance_shader_parameter("charring", strain * 0.35)
			node.set_instance_shader_parameter("power", 1.0 if fmod(age * 13.0, 1.0) > strain * 0.7 or reduced else 0.25)
			continue
		var cooling := section.age / hot
		node.set_instance_shader_parameter("heat", exp(-cooling * cooling * 1.1) * (1.0 - 0.2 * cooling) if cooling < 2.5 else 0.0)
		node.set_instance_shader_parameter("torn", 0.004 + 0.018 * smoothstep(0.0, 1.0, cooling))
		node.set_instance_shader_parameter("charring", clampf(0.3 + 0.6 * smoothstep(0.0, 0.7, cooling), 0.0, 0.85))
		node.set_instance_shader_parameter("stress", 0.45 * exp(-cooling * 2.5))
		node.set_instance_shader_parameter("power", maxf(0.0, 1.0 - section.age * 2.2) * 0.8)
		node.set_instance_shader_parameter("burn", burn)
		if burn >= 1.0:
			node.hide()
	if section.wake != null and is_instance_valid(section.wake):
		section.wake.global_position = section.position
		if section.age > hot * 0.8 or burn > 0.0:
			EffectParticles.halt(section.wake)
			section.wake = null


func place(section: Section) -> void:
	var frame := Transform3D(section.basis, section.position - section.basis * section.center)
	for index in section.nodes.size():
		section.nodes[index].global_transform = frame * section.parts[index].rest


## Tear `section` into groups of its cells, one new section each.
func tear(section: Section, groups: int, force: float) -> Array[Section]:
	var own: Array[int] = []
	for index in cells.size():
		if section.cells & (1 << index):
			own.append(index)
	groups = mini(groups, own.size())
	if groups < 2:
		return [section]
	# Start from cells far apart, then hand each remaining cell to its nearest start.
	var starts: Array[int] = [own[rng.randi() % own.size()]]
	while starts.size() < groups:
		var best := -1
		var clear := -1.0
		for index in own:
			var gap := INF
			for start in starts:
				gap = minf(gap, cells[index].site.distance_to(cells[start].site))
			gap *= rng.randf_range(0.8, 1.2)
			if gap > clear and not index in starts:
				clear = gap
				best = index
		starts.append(best)
	var masks: Array[int] = []
	masks.resize(groups)
	masks.fill(0)
	for index in own:
		var nearest := 0
		for start in groups:
			if cells[index].site.distance_squared_to(cells[starts[start]].site) < cells[index].site.distance_squared_to(cells[starts[nearest]].site):
				nearest = start
		masks[nearest] |= 1 << index
	var center := section.position
	var old_center := section.center
	var result: Array[Section] = []
	# Fresh metal is bright again, though a late break never matches the first.
	section.age = section.age * 0.35 if section.freed else 0.0
	for index in groups:
		var piece := section
		if index > 0:
			piece = Section.new()
			piece.velocity = section.velocity
			piece.kick = section.kick
			piece.basis = section.basis
			piece.spin = section.spin
			piece.freed = true
			piece.age = section.age
			sections.append(piece)
		result.append(piece)
	var frame := section.basis
	var carried := section.spin
	for index in groups:
		var piece := result[index]
		piece.cells = masks[index]
		measure(piece)
		piece.position = center + frame * (piece.center - old_center)
		if index == 0:
			piece.freed = true
			for node in piece.nodes:
				node.set_instance_shader_parameter("cells", piece.cells)
		else:
			build(piece)
		throw(piece, center, force)
		# Metal further from the axis was already moving with the turn.
		piece.velocity += carried.cross(piece.position - center)
		place(piece)
	return result


## Push a section away from `from`. Light scraps fly and spin; big ones heave.
func throw(piece: Section, from: Vector3, force: float) -> void:
	var away := piece.position - from
	if away.length_squared() < 0.0001:
		away = random_axis()
	away = (away.normalized() + random_axis() * 0.32 - hit * 0.35).normalized()
	var lightness := clampf(pow(0.28 / maxf(piece.share, 0.03), 0.45), 0.6, 2.0)
	var speed := span * force * lightness * rng.randf_range(0.8, 1.2) * (0.5 if reduced else 1.0) * (1.25 if rocket else 1.0)
	piece.velocity += away * speed * 0.42
	piece.kick += away * speed
	var rate: float = [2.7, 0.95, 0.24][scale_class]
	var axis := (away.cross(random_axis()) + random_axis() * 0.4).normalized()
	piece.spin += axis * rate * lightness * rng.randf_range(0.6, 1.25) * (0.2 if reduced else 1.0)


## The hull lets go.
func release() -> void:
	broken = true
	if sections.is_empty():
		return
	var groups: int = [3, 4, 4][scale_class] + rng.randi_range(0, 1)
	var force: float = [1.15, 0.62, 0.20][scale_class]
	var whole := sections[0]
	var pieces := tear(whole, groups, force)
	if quality < 2:
		return
	pieces.sort_custom(func(a: Section, b: Section) -> bool: return a.share > b.share)
	for index in mini(pieces.size(), 3):
		trail(pieces[index])


func trail(piece: Section) -> void:
	if reduced or piece.wake != null:
		return
	piece.wake = EffectParticles.stream(self, "wake", piece.position, clampf(minf(piece.radius, span * 0.3) * 0.34, 0.3, 7.0))


# --- Fire ---------------------------------------------------------------------------

func random_axis() -> Vector3:
	var z := rng.randf_range(-1.0, 1.0)
	var angle := rng.randf() * TAU
	var flat := sqrt(1.0 - z * z)
	return Vector3(flat * cos(angle), flat * sin(angle), z)


## A spot on the hull: the surface over a random cell, along +-1 of the longest axis.
func spot(along: float = 0.0) -> Vector3:
	if hull == null or cells.is_empty() or sections.is_empty():
		return origin + (random_axis() * 0.24 + Vector3.RIGHT * along * 0.3) * span
	var axis := hull.bounds.get_longest_axis()
	var target := hull.bounds.get_center() + axis * along * hull.bounds.get_longest_axis_size() * 0.5
	var best := cells[0]
	var gap := INF
	for cell in cells:
		var distance := cell.center.distance_to(target) * rng.randf_range(0.7, 1.3)
		if distance < gap and cell.share > 0.0:
			gap = distance
			best = cell
	var outward := best.center - hull.bounds.get_center()
	outward += hull.pose.basis.inverse() * random_axis() * best.radius * 0.6
	return best.center + outward.limit_length(best.radius * 0.55)


func world_spot(point: Vector3) -> Vector3:
	return sections[0].to_world(point) if hull != null and not sections.is_empty() else point


## Fire grows with the distance to the lens, so a fighter's death still reads at the
## far end of weapon range. Measured in hull lengths; big hulls need no help.
func presence() -> float:
	var camera := get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(origin) if camera != null else 0.0
	return lerpf(1.0, 2.3, smoothstep(4.0, 24.0, distance / span))


func fire(at: Vector3, radius: float, life: float, heat: float, fuel: float, velocity: Vector3 = Vector3.ZERO, vent: Vector3 = Vector3.ZERO, smoke: float = 1.0) -> Gas:
	if gases.size() >= GAS_LIMIT:
		return null
	var gas := Gas.new()
	gas.node = DestructionVfx.gas(self, at, radius, life, heat, fuel, quality, sun, vent, smoke)
	gas.velocity = velocity
	gases.append(gas)
	return gas


func light(at: Vector3, energy: float, reach: float, duration: float) -> void:
	if quality < 2:
		return
	for index in range(lights.size() - 1, -1, -1):
		if not is_instance_valid(lights[index]) or lights[index].is_queued_for_deletion():
			lights.remove_at(index)
	if lights.size() >= LIGHT_BUDGET:
		return
	var lamp := SectorVisuals.effect_light(self, to_local(at), Color("ff9a48"), reach, energy, duration)
	if lamp != null:
		lamp.create_tween().tween_callback(lamp.queue_free).set_delay(duration)
		lights.append(lamp)


## An internal detonation punching out through the plating at `point` (hull space).
func pop(point: Vector3, strength: float, section: Section = null) -> void:
	var at := section.to_world(point) if section != null else world_spot(point)
	var middle := section.position if section != null else origin
	var out := (at - middle).normalized() if at.distance_squared_to(middle) > 0.01 else random_axis()
	var radius := span * strength * presence()
	var life := lerpf(0.8, 2.0, clampf(radius / 20.0, 0.0, 1.0))
	var carried := section.velocity if section != null else drift
	fire(at + out * radius * 0.25, radius, life, 1.15, 0.42, carried * 0.2 + out * radius * 1.3, out * rng.randf_range(0.2, 0.7))
	var flash := SectorVisuals.glow(self, to_local(at + out * radius * 0.2), Vector2.ONE * radius * 3.4, Color("ffc27a"), 0.12)
	flash.set_instance_shader_parameter("energy", 0.8 if reduced else 2.2)
	flash.create_tween().tween_callback(flash.queue_free).set_delay(0.13)
	light(at + out * radius, 5.0, radius * 8.0, 0.35)
	if quality > 1:
		DestructionVfx.spray(self, at, out, radius * 0.5, 0.7)
	if section != null:
		section.spin += (at - section.position).cross(-out).normalized() * rng.randf_range(0.2, 0.6) * (0.15 if reduced else 1.0) / (1.0 + span * 0.05)
		section.kick -= out * span * 0.06


## A later explosion on one of the drifting sections, which may split it again.
func cook_off(split: bool, strength: float) -> void:
	var live := sections.filter(func(piece: Section) -> bool: return piece.freed)
	if live.is_empty():
		pop(spot(rng.randf_range(-1.0, 1.0)), strength)
		return
	live.sort_custom(func(a: Section, b: Section) -> bool: return a.share > b.share)
	var piece: Section = live[rng.randi_range(0, mini(2, live.size() - 1))]
	pop(piece.center + piece.basis.inverse() * random_axis() * piece.radius * 0.3, strength, piece)
	if split:
		tear(piece, 2 + rng.randi_range(0, 1), [0.62, 0.34, 0.10][scale_class])
