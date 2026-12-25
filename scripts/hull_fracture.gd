class_name HullFracture
extends RefCounted
## The hull a wreck is torn from: the ship's own meshes, its finish at the moment of
## death and a set of places where it can break. Works on any model, whether one
## imported mesh or a placeholder built from boxes.
##
## Break lines come from the hull's shape. Points sampled from the mesh are clustered,
## so wings, noses and engine blocks end up in different cells and the cuts fall
## between them. Reading a mesh back takes about 10 ms, so the loading pass prepares
## every kind on the map (see prepare()). A hull nobody prepared breaks along cells
## placed inside its bounds instead, without a stall.

const SHADER := preload("res://shaders/hull_wreck.gdshader")
const SITES := 12 # Matches the shader's site array.
const SAMPLES := 420
const LAYOUTS := 3 # Precomputed cell layouts per hull; each kill also shifts them.
const REFINEMENTS := 5

## Points on the mesh in its own space, by mesh; and the layouts clustered from them.
static var _samples: Dictionary[String, PackedVector3Array] = {}
static var _layouts: Dictionary[String, Array] = {}


## One mesh of the hull. `rest` maps it into hull space: metres, in the model's axes.
class Part:
	var mesh: Mesh
	var rest: Transform3D
	var finishes: Array[Material] = []
	var bounds: AABB


class Cell:
	var site: Vector3
	var center: Vector3 # Mean of the hull points in the cell.
	var radius := 0.0
	var share := 0.0 # Of the hull's points.


var parts: Array[Part] = []
var pose := Transform3D.IDENTITY # Hull space to world, without scale.
var bounds := AABB()
var key := ""


## Reads the hull from a live ship. Null when it draws no solid mesh.
static func of(ship: SpaceShip) -> HullFracture:
	if ship == null or not ship.render_enabled or not is_instance_valid(ship.model) or not ship.model.is_inside_tree():
		return null
	return from_model(ship.model)


static func from_model(model: Node3D) -> HullFracture:
	var hull := HullFracture.new()
	hull.pose = model.global_transform.orthonormalized()
	# Imported hulls own their meshes. Plumes and impact marks added later do not.
	var visuals := model.find_children("*", "MeshInstance3D", true, true)
	if visuals.is_empty():
		visuals = model.find_children("*", "MeshInstance3D", true, false)
	for visual: MeshInstance3D in visuals:
		if solid(visual) and not driven(visual, model):
			hull.add(visual)
	if hull.parts.is_empty():
		return null
	var first := hull.parts[0]
	hull.key = "%s*%d@%.3f" % [first.mesh.resource_path, hull.parts.size(), first.rest.basis.get_scale().length()]
	return hull


func add(visual: MeshInstance3D) -> void:
	var part := Part.new()
	part.mesh = visual.mesh
	part.rest = pose.affine_inverse() * visual.global_transform
	part.bounds = part.rest * visual.mesh.get_aabb()
	for index in visual.mesh.get_surface_count():
		part.finishes.append(surface_of(visual, index))
	bounds = part.bounds if parts.is_empty() else bounds.merge(part.bounds)
	parts.append(part)


## The finish drawn right now, after overrides.
static func surface_of(visual: MeshInstance3D, index: int) -> Material:
	return visual.get_active_material(index)


## Exhaust plumes and glow cards are light, not hull.
static func solid(visual: MeshInstance3D) -> bool:
	if visual.mesh == null or visual.mesh.get_surface_count() == 0 or not visual.visible:
		return false
	var surface := surface_of(visual, 0)
	if surface is BaseMaterial3D:
		return surface.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] \
			and surface.blend_mode == BaseMaterial3D.BLEND_MODE_MIX
	if surface is ShaderMaterial and surface.shader != null:
		var code: String = surface.shader.code
		return not (code.contains("blend_") or code.contains("depth_draw_never") or code.contains("ALPHA ="))
	return true


static func driven(visual: Node, model: Node) -> bool:
	var node := visual.get_parent()
	while node != null and node != model:
		if node is ShipExhaust:
			return true
		node = node.get_parent()
	return false


## Samples and clusters a hull ahead of its first kill. Call while loading.
static func prepare(model: Node3D) -> void:
	if not model.is_inside_tree():
		return
	var hull := from_model(model)
	if hull == null or hull.key.begins_with("*") or _layouts.has(hull.key):
		return
	for part in hull.parts:
		if part.mesh is ArrayMesh and not _samples.has(part.mesh.resource_path):
			_samples[part.mesh.resource_path] = sample(part.mesh)
	var layouts := []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(hull.key)
	var points := hull.points()
	for index in LAYOUTS:
		layouts.append(cluster(points, SITES, rng))
	_layouts[hull.key] = layouts


## The hull's meshes, tiny, in the wreck shader. Pipelines depend on the vertex layout,
## so drawing these once while loading spares the first kill a compile.
static func rehearsal(model: Node3D) -> Node3D:
	var stage := Node3D.new()
	var hull := from_model(model)
	if hull == null:
		return stage
	for part in hull.parts:
		var visual := SectorVisuals.effect_mesh(stage, "fragment_fin", "wreck_material", Vector3.ZERO, Vector3.ONE * 0.01)
		visual.mesh = part.mesh
	return stage


## Evenly spread points: one per occupied voxel, from a fixed number of vertices.
static func sample(mesh: Mesh) -> PackedVector3Array:
	var box := mesh.get_aabb()
	var pitch := maxf(box.get_longest_axis_size() / 16.0, 0.001)
	var occupied := {}
	for surface in mesh.get_surface_count():
		var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		var stride := maxi(1, vertices.size() / 900)
		for index in range(0, vertices.size(), stride):
			occupied[Vector3i((vertices[index] - box.position) / pitch)] = vertices[index]
	var all: Array = occupied.values()
	var result := PackedVector3Array()
	var step := maxf(1.0, all.size() / float(SAMPLES))
	var at := 0.0
	while int(at) < all.size():
		result.append(all[int(at)])
		at += step
	return result


func points() -> PackedVector3Array:
	var result := PackedVector3Array()
	for part in parts:
		var known: PackedVector3Array = _samples.get(part.mesh.resource_path, PackedVector3Array())
		if known.is_empty():
			# Fill the box, denser for the parts that make up most of the ship.
			var box := part.mesh.get_aabb()
			var count := 4 if parts.size() == 1 else 3
			for x in count:
				for y in 2:
					for z in count:
						result.append(part.rest * (box.position + box.size * Vector3((x + 0.5) / count, (y + 0.5) / 2.0, (z + 0.5) / count)))
		else:
			result.append_array(part.rest * known)
	return result


## K-means with random starts. Uneven starts are welcome: wrecks should not be neat.
static func cluster(points: PackedVector3Array, count: int, rng: RandomNumberGenerator) -> Array[Cell]:
	var centers: Array[Vector3] = [points[rng.randi() % points.size()]]
	while centers.size() < mini(count, points.size()):
		# The best of a few candidates, far from the centres so far, spreads them out.
		var best := points[0]
		var clear := -1.0
		for attempt in 7:
			var candidate := points[rng.randi() % points.size()]
			var gap := INF
			for center in centers:
				gap = minf(gap, center.distance_squared_to(candidate))
			if gap > clear:
				clear = gap
				best = candidate
		centers.append(best)
	var owners := PackedInt32Array()
	owners.resize(points.size())
	for pass_index in REFINEMENTS:
		var sums: Array[Vector3] = []
		sums.resize(centers.size())
		var totals := PackedInt32Array()
		totals.resize(centers.size())
		for index in points.size():
			var owner := closest(centers, points[index])
			owners[index] = owner
			sums[owner] += points[index]
			totals[owner] += 1
		if pass_index == REFINEMENTS - 1:
			break
		for index in centers.size():
			if totals[index] > 0:
				centers[index] = sums[index] / totals[index]
	return measure(centers, owners, points)


static func closest(centers: Array[Vector3], point: Vector3) -> int:
	var best := 0
	var gap := INF
	for index in centers.size():
		var distance := centers[index].distance_squared_to(point)
		if distance < gap:
			gap = distance
			best = index
	return best


static func measure(centers: Array[Vector3], owners: PackedInt32Array, points: PackedVector3Array) -> Array[Cell]:
	var cells: Array[Cell] = []
	for center in centers:
		var cell := Cell.new()
		cell.site = center
		cells.append(cell)
	for index in points.size():
		var cell := cells[owners[index]]
		cell.share += 1.0
		cell.center += points[index]
	for cell in cells:
		cell.center = cell.center / cell.share if cell.share > 0.0 else cell.site
	for index in points.size():
		var cell := cells[owners[index]]
		cell.radius = maxf(cell.radius, cell.center.distance_to(points[index]))
	for cell in cells:
		cell.share /= points.size()
	return cells


## `count` cells for one kill. Prepared layouts drop their smallest neighbours to reach
## the count, and every site shifts a little, so no two wrecks share their cuts.
func cells(count: int, rng: RandomNumberGenerator) -> Array[Cell]:
	var known: Array = _layouts.get(key, [])
	var result: Array[Cell] = []
	if known.is_empty():
		result = cluster(points(), count, rng)
	else:
		var layout: Array[Cell] = known[rng.randi() % known.size()]
		var order := range(layout.size())
		while order.size() > count:
			order.remove_at(rng.randi() % order.size())
		var kept: Array[Vector3] = []
		for index: int in order:
			kept.append(layout[index].site)
		# Give the dropped cells' hull to the survivors without the point cloud.
		for site in kept:
			var cell := Cell.new()
			cell.site = site
			result.append(cell)
		for source in layout:
			var cell := result[closest(kept, source.site)]
			var total := cell.share + source.share
			if total > 0.0:
				cell.center = (cell.center * cell.share + source.center * source.share) / total
			cell.radius = maxf(cell.radius, source.radius + source.center.distance_to(cell.center) * 0.5)
			cell.share = total
	var shift := bounds.size.length() * 0.018
	for cell in result:
		cell.site += Vector3(rng.randf_range(-shift, shift), rng.randf_range(-shift, shift), rng.randf_range(-shift, shift))
	return result


## One wreck material per distinct finish, sharing the ship's own textures.
func dress(sites: PackedVector3Array, span: float) -> Dictionary[Material, ShaderMaterial]:
	var result: Dictionary[Material, ShaderMaterial] = {}
	for part in parts:
		for finish in part.finishes:
			if not result.has(finish):
				var surface := ShaderMaterial.new()
				surface.shader = SHADER
				surface.set_shader_parameter("sites", sites)
				surface.set_shader_parameter("site_count", sites.size())
				surface.set_shader_parameter("span", span)
				surface.set_shader_parameter("edge_gain", 1.0 if CombatVfx.cinematic() else 0.62)
				if finish is BaseMaterial3D:
					copy_finish(finish, surface)
				elif finish is ShaderMaterial and finish.shader == AlienFinish.SHADER:
					copy_alien_finish(finish, surface)
				elif finish is ShaderMaterial and finish.shader == Alien.OrchardModel.SHADER:
					# Orchard machines carry their pigment and lit lenses per vertex.
					surface.set_shader_parameter("vertex_paint", true)
					surface.set_shader_parameter("roughness", 0.42)
					surface.set_shader_parameter("metallic", 0.45)
				elif finish is ShaderMaterial:
					copy_shader_finish(finish, surface)
				result[finish] = surface
	return result


static func copy_finish(source: BaseMaterial3D, surface: ShaderMaterial) -> void:
	var channels := [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.33, 0.33, 0.34, 0)]
	surface.set_shader_parameter("paint", source.albedo_color)
	surface.set_shader_parameter("roughness", source.roughness)
	surface.set_shader_parameter("metallic", source.metallic)
	surface.set_shader_parameter("specular", source.metallic_specular)
	surface.set_shader_parameter("rough_channel", channels[source.roughness_texture_channel])
	surface.set_shader_parameter("metal_channel", channels[source.metallic_texture_channel])
	surface.set_shader_parameter("ao_channel", channels[source.ao_texture_channel])
	surface.set_shader_parameter("uv_scale", source.uv1_scale)
	surface.set_shader_parameter("uv_offset", source.uv1_offset)
	var maps := {"paint_map": source.albedo_texture, "rough_map": source.roughness_texture, "metal_map": source.metallic_texture}
	if source.ao_enabled:
		maps["ao_map"] = source.ao_texture
	if source.normal_enabled:
		maps["normal_map"] = source.normal_texture
		surface.set_shader_parameter("normal_strength", source.normal_scale)
	if source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and not source.emission_enabled:
		# Unlit lamps keep shining until the reactor dies.
		surface.set_shader_parameter("glow", source.albedo_color)
		surface.set_shader_parameter("glow_energy", 1.0)
		maps["glow_map"] = source.albedo_texture
	elif source.emission_enabled:
		surface.set_shader_parameter("glow", source.emission)
		surface.set_shader_parameter("glow_energy", source.emission_energy_multiplier)
		surface.set_shader_parameter("glow_adds", source.emission_operator == BaseMaterial3D.EMISSION_OP_ADD and source.emission_texture != null)
		maps["glow_map"] = source.emission_texture
	for name: String in maps:
		if maps[name] != null:
			surface.set_shader_parameter(name, maps[name])


## The authored aliens keep their paint exposure, wear and baked surface map.
static func copy_alien_finish(source: ShaderMaterial, surface: ShaderMaterial) -> void:
	surface.set_shader_parameter("baked", true)
	var names := {
		"paint_map": "albedo_map", "surface_map": "surface_map", "paint": "tint", "paint_gain": "gain",
		"roughness": "rough", "metallic": "metal", "wear": "wear", "vein_glow": "glow",
	}
	for name: String in names:
		var value: Variant = source.get_shader_parameter(names[name])
		if value != null:
			surface.set_shader_parameter(name, value)


## Custom hull shaders have no common layout. Match their uniforms by name, which keeps
## the maps and colours that decide how a ship reads.
static func copy_shader_finish(source: ShaderMaterial, surface: ShaderMaterial) -> void:
	surface.set_shader_parameter("roughness", 0.55)
	surface.set_shader_parameter("metallic", 0.3)
	if source.shader == null:
		return
	var words := {
		"paint_map": ["albedo", "paint", "base", "armor", "diffuse"], "normal_map": ["normal"],
		"rough_map": ["rough", "orm", "surface"], "metal_map": ["metal", "orm"],
		"glow_map": ["emission", "emissive", "glow"],
	}
	var found := {}
	for entry: Dictionary in source.shader.get_shader_uniform_list():
		var label: String = entry["name"].to_lower()
		var value: Variant = source.get_shader_parameter(entry["name"])
		if value == null:
			value = RenderingServer.shader_get_parameter_default(source.shader.get_rid(), entry["name"])
		if value is Texture2D:
			for slot: String in words:
				if not found.has(slot) and words[slot].any(func(word: String) -> bool: return label.contains(word)):
					found[slot] = value
		elif value is Color and not found.has("paint") and ["albedo", "paint", "base", "tint", "plating"].any(func(word: String) -> bool: return label.contains(word)):
			found["paint"] = value
	for slot: String in found:
		surface.set_shader_parameter(slot, found[slot])
	if not found.has("paint_map") and not found.has("paint"):
		surface.set_shader_parameter("paint", Color(0.2, 0.2, 0.22))
