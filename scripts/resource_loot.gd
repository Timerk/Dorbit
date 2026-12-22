class_name ResourceLoot
extends Node3D
## Server-owned boxes. Rendering has no authority over collection or cargo.

const PICKUP_RADIUS := 12.0
const LIFETIME := 180.0
const MAX_DROPS := 64
static var _box_shape: PrismMesh
static var _box_finish: StandardMaterial3D

var sector: Sector
var drops: Dictionary[int, Dictionary] = {}
var meshes: Dictionary[int, MeshInstance3D] = {}
var halos: Dictionary[int, MeshInstance3D] = {}
var next_id := 0
var collect_clock := 0.0

func clear() -> void:
	for mesh: MeshInstance3D in meshes.values():
		mesh.hide() # A wholesale reset is not a pickup; skip the sparkle.
	for id: int in drops.keys():
		apply_drop(id, {})
	collect_clock = 0.0

# Removes every box on one map, telling its clients.
func clear_map(map: int) -> void:
	for id: int in drops.keys():
		if int(drops[id].get("map", 0)) == map:
			change(id, {})

# `parts` maps gate IDs to galaxy gate parts carried in the box; they need no cargo space.
func spawn_drop(alien: Alien, parts: Dictionary = {}) -> void:
	if sector.session.active and not multiplayer.is_server():
		return
	if drops.size() >= MAX_DROPS:
		change(drops.keys()[0], {})
	next_id += 1
	var data := {"map": alien.map_id, "position": alien.position, "resources": CargoResources.roll(alien.kind), "ttl": LIFETIME}
	if not parts.is_empty():
		data["parts"] = parts
	change(next_id, data)

func change(id: int, data: Dictionary) -> void:
	var map: int = data.get("map", drops.get(id, {}).get("map", 0))
	apply_drop(id, data)
	if sector.session.active and multiplayer.is_server():
		sector.session.map_event("loot_changed", [id, data], map)

## Keep the compiled emissive material alive after the loading probe leaves
## the tree. Each collectible still needs an independent ore or gate tint.
static func box_mesh(preview := false) -> MeshInstance3D:
	if _box_shape == null:
		_box_shape = PrismMesh.new()
		_box_shape.size = Vector3(3, 3, 3)
		_box_finish = StandardMaterial3D.new()
		_box_finish.emission_enabled = true
		_box_finish.emission_energy_multiplier = 1.8
	var mesh := MeshInstance3D.new()
	mesh.mesh = _box_shape
	mesh.material_override = _box_finish if preview else _box_finish.duplicate() as StandardMaterial3D
	return mesh

func apply_drop(id: int, data: Dictionary) -> void:
	if data.is_empty():
		drops.erase(id)
		if meshes.has(id):
			if meshes[id].visible:
				CombatVfx.pickup_sparkle(sector, meshes[id].global_position, (meshes[id].material_override as StandardMaterial3D).albedo_color)
			meshes[id].queue_free()
			meshes.erase(id)
			halos.erase(id)
		return
	drops[id] = data.duplicate(true)
	if sector.dedicated_server or int(data.get("map", 0)) != sector.map_id:
		return
	if not meshes.has(id):
		var mesh := box_mesh()
		add_child(mesh)
		meshes[id] = mesh
		# A soft pulsing halo makes drops easy to spot; it hides with the box.
		var halo := SectorVisuals.effect_mesh(mesh, "glow", "glow_material", Vector3.ZERO, Vector3(8, 8, 1))
		halo.name = "Halo"
		halos[id] = halo
	var richest := "prometium"
	for resource: String in CargoResources.TYPES:
		if data["resources"].has(resource):
			richest = resource
	var material := meshes[id].material_override as StandardMaterial3D
	# Boxes carrying gate parts glow in the first gate's faction color.
	var parts: Dictionary = data.get("parts", {})
	material.albedo_color = GalaxyGates.info(parts.keys()[0])["glow"] if not parts.is_empty() else CargoResources.TYPES[richest]["color"]
	meshes[id].scale = Vector3.ONE * (1.5 if not parts.is_empty() else 1.0)
	material.emission = material.albedo_color
	halos[id].set_instance_shader_parameter("tint", material.albedo_color)
	meshes[id].position = data["position"]
	meshes[id].visible = not SectorVisuals.explosion_active(sector, meshes[id].global_position)

func is_presented(id: int) -> bool:
	return meshes.has(id) and meshes[id].visible

func _process(delta: float) -> void:
	if meshes.is_empty():
		return
	# Up to MAX_DROPS boxes: look up the blasts and settings once per frame.
	var blasts := SectorVisuals.explosion_points(sector)
	var glowing := SectorVisuals.effects_quality(sector) > 0
	var pulse := Time.get_ticks_msec() * 0.003
	for id: int in meshes:
		var mesh := meshes[id]
		mesh.visible = int(drops[id].get("map", 0)) == sector.map_id and not SectorVisuals.explosion_at(blasts, mesh.global_position)
		mesh.rotate_y(delta * 0.7)
		var halo := halos[id]
		halo.visible = glowing
		halo.set_instance_shader_parameter("opacity", 0.4 + 0.18 * sin(pulse + id))

func tick(delta: float) -> void:
	for id: int in drops.keys():
		drops[id]["ttl"] -= delta
		if drops[id]["ttl"] <= 0:
			change(id, {})
	collect_clock += delta
	if collect_clock < 0.2 or drops.is_empty():
		return
	collect_clock = 0.0
	if sector.session.active:
		sector.session.combat.collect_loot()
	elif sector.player.alive:
		for id: int in drops.keys():
			if sector.player.map_id != int(drops[id].get("map", 0)) or sector.player.position.distance_to(drops[id]["position"]) > PICKUP_RADIUS:
				continue
			var data := drops[id].duplicate(true)
			var taken := CargoResources.collect(sector.cargo, data["resources"], sector.cargo_capacity)
			if not taken.is_empty():
				sector.notify("Collected " + CargoResources.describe(taken))
				SectorVisuals.sound(sector, "cargo", sector.player.position)
				change(id, {} if data["resources"].is_empty() else data)
