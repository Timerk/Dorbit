extends SceneTree
## After importing the project, run Godot --headless --path . --script res://Unreal/Tools/export_scene.gd
## DRB2 keeps Godot metres, axes and clockwise triangles. The UE reader converts them.

const OUTPUT := "res://build/ue59/scene/"
const MAGIC := 0x44524232
const STRIDE := 14
const HULLS := {
	"Waymark": "res://assets/ships/liberator.glb",
	"Sentinel": "res://assets/aliens/sentinel.glb",
	"Scout": "res://assets/aliens/scout.glb",
	"Heavy": "res://assets/aliens/heavy.glb",
}

var materials := {}
var groups := {}
var boxes := []
var spheres := []


# Runtime-created MultiMesh transforms cannot be read back from the dummy
# renderer. Intercept the game's actual placements before they reach it.
class Lane extends HuntingLane:
	var placements: Dictionary[String, Array]

	func chips(loose: Dictionary[String, Array]) -> void:
		placements = loose


class Section:
	var vertices := PackedFloat32Array()
	var indices := PackedInt32Array()
	var material: Dictionary

	func _init(surface: Dictionary) -> void:
		material = surface

	func append(arrays: Array, pose: Transform3D, paint := Color.WHITE) -> void:
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		var lights = arrays[Mesh.ARRAY_TEX_UV2]
		var triangles = arrays[Mesh.ARRAY_INDEX]
		var normal_basis := pose.basis.inverse().transposed()
		var offset := vertices.size()
		@warning_ignore("integer_division")
		var first := offset / STRIDE
		vertices.resize(offset + positions.size() * STRIDE)
		for i in positions.size():
			var p := pose * positions[i]
			var n := (normal_basis * normals[i]).normalized()
			var uv: Vector2 = uvs[i] if uvs != null else Vector2.ZERO
			var c := paint
			if arrays[Mesh.ARRAY_COLOR] != null:
				c = arrays[Mesh.ARRAY_COLOR][i]
				# Keep the sqrt(linear) bytes until the station shader decodes them.
			vertices[offset] = p.x
			vertices[offset + 1] = p.y
			vertices[offset + 2] = p.z
			vertices[offset + 3] = n.x
			vertices[offset + 4] = n.y
			vertices[offset + 5] = n.z
			vertices[offset + 6] = uv.x
			vertices[offset + 7] = uv.y
			vertices[offset + 8] = c.r
			vertices[offset + 9] = c.g
			vertices[offset + 10] = c.b
			vertices[offset + 11] = c.a
			if lights != null:
				vertices[offset + 12] = lights[i].x
				vertices[offset + 13] = lights[i].y
			offset += STRIDE
		if triangles == null:
			for i in positions.size():
				indices.append(first + i)
		else:
			for i in triangles.size():
				triangles[i] += first
			indices.append_array(triangles)


func _initialize() -> void:
	# Default to failure even if a script error interrupts the export.
	quit(1)
	if DirAccess.make_dir_recursive_absolute(OUTPUT) != OK:
		push_error("Cannot create " + OUTPUT)
		return
	for stem: String in HULLS:
		var surfaces := hull_materials(stem, HULLS[stem])
		if surfaces.is_empty() or not export_model(stem, HULLS[stem], surfaces):
			return
	for shape: String in DestructionVfx.CHIP_SHAPES:
		var shard := DestructionVfx.hull_fragment(shape)
		if not mesh_once("Hull" + shape.capitalize(), shard, finish("spall")):
			return
	if not export_textures() or not export_docks() or not export_lane():
		return
	if not export_backdrop() or not export_sites():
		return
	for batch: Dictionary in groups.values():
		if not materials.has(batch.mesh) or batch.instances.is_empty():
			push_error("Missing mesh or instances for " + batch.kind)
			return
	if not write_json("materials.json", materials):
		return
	if not write_json("map1.json", {"groups": groups.values(), "boxes": boxes, "spheres": spheres,
			"clouds": clouds()}):
		return
	quit(0)


func clouds() -> Array:
	# Resolve headless MultiMesh placements from the same random stream as
	# SectorBackdrop.nebula_clouds. Preserve the lane's separate metre scale.
	var banks := []
	for sheet: Array in HuntingLane.SHEETS:
		var radius := Vector3(sheet[1] * 0.5, sheet[2] * 0.5, sheet[2] * 0.55)
		if absf(sheet[0].x) > absf(sheet[0].z):
			radius = Vector3(radius.z, radius.y, radius.x)
		banks.append({"position": xyz(sheet[0]), "radius": xyz(radius), "density": sheet[3]})
	var rng := RandomNumberGenerator.new()
	rng.seed = 9203
	var scale := SectorBackdrop.scenery_scale(0)
	for i in SectorBackdrop.CLOUD_COUNT:
		var direction := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.35, 0.35), rng.randf_range(-1, 1)).normalized()
		var size := rng.randf_range(260, 560) * scale
		var point := direction * rng.randf_range(350, 1500) * scale
		banks.append({"position": xyz(point), "radius": xyz(Vector3(0.5, 0.3, 0.5) * size),
			"density": lerpf(0.10, 0.28, rng.randf())})
	return banks


func write_json(filename: String, data: Dictionary) -> bool:
	var file := FileAccess.open(OUTPUT + filename, FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify(data, "", true, true) + "\n"):
		push_error("Cannot write " + filename)
		return false
	return true


func export_textures() -> bool:
	for file: String in ["freighter-panel-albedo.png", "gantry-panel-albedo.png", "station-panels.png", "surfaces/markings.png"]:
		if DirAccess.copy_absolute("res://assets/sector/" + file, OUTPUT + file.get_file()) != OK:
			push_error("Cannot copy " + file)
			return false
	var sources := ["basalt-albedo", "basalt-normal", "basalt-mask", "vapour"]
	for rock in HuntingLane.ROCKS:
		sources.append(rock + "-normal")
		sources.append(rock + "-mask")
	for source: String in sources:
		var image := Image.new()
		var webp := FileAccess.get_file_as_bytes(HuntingLane.ART + source + ".webp")
		var filename := "basalt-orm" if source == "basalt-mask" else source
		if image.load_webp_from_buffer(webp) != OK or image.save_png(OUTPUT + filename + ".png") != OK:
			push_error("Cannot convert " + source)
			return false
	return true


func group(kind: String, stem: String) -> Dictionary:
	var key := kind + "/" + stem
	if not groups.has(key):
		groups[key] = {"kind": kind, "mesh": stem, "instances": []}
	return groups[key]


static func xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func instance(pose: Transform3D) -> Array:
	return xyz(pose.origin) + xyz(pose.basis.x) + xyz(pose.basis.y) + xyz(pose.basis.z)


static func finish(style: String, paint := Color.WHITE, metal := 0.0, rough := 0.6, glow := Color.BLACK) -> Dictionary:
	var tint := paint.srgb_to_linear()
	return {"style": style, "color": [tint.r, tint.g, tint.b], "metal": metal, "rough": rough,
		"glow": [glow.r, glow.g, glow.b]}


func mesh_once(stem: String, mesh: Mesh, surface: Dictionary, paint := Color.WHITE) -> bool:
	if materials.has(stem):
		return true
	var section := Section.new(surface)
	for s in mesh.get_surface_count():
		section.append(mesh.surface_get_arrays(s), Transform3D.IDENTITY, paint)
	return write_mesh(stem, [section])


# Read the embedded PNGs byte-for-byte, before GPU compression or normal-map
# channel packing. Match by material name so surface reordering is harmless.
func hull_materials(stem: String, path: String) -> Dictionary:
	var source := FileAccess.open(path, FileAccess.READ)
	if not source or source.get_32() != 0x46546C67 or source.get_32() != 2:
		push_error("Expected a glTF 2 binary at " + path)
		return {}
	source.seek(12)
	var length := source.get_32()
	source.seek(20)
	var doc: Dictionary = JSON.parse_string(source.get_buffer(length).get_string_from_utf8())
	var binary := source.get_position() + 8
	var images := []
	for image: Dictionary in doc.images:
		var view: Dictionary = doc.bufferViews[image.bufferView]
		var filename := "%s-%s.png" % [stem, image.name]
		source.seek(binary + int(view.get("byteOffset", 0)))
		var bytes := source.get_buffer(view.byteLength)
		if image.mimeType != "image/png" or bytes.size() != view.byteLength or not write_png(filename, bytes):
			push_error("Cannot export " + filename)
			return {}
		images.append(filename)
	var result := {}
	for item: Dictionary in doc.materials:
		var pbr: Dictionary = item.pbrMetallicRoughness
		var strength: float = item.get("extensions", {}).get("KHR_materials_emissive_strength", {}).get("emissiveStrength", 1.0)
		var glow: Array = item.get("emissiveFactor", [0, 0, 0])
		var surface := {
			"color": pbr.get("baseColorFactor", [1, 1, 1]).slice(0, 3),
			"metal": pbr.get("metallicFactor", 1), "rough": pbr.get("roughnessFactor", 1),
			"glow": [glow[0] * strength, glow[1] * strength, glow[2] * strength],
		}
		if stem == "Waymark" and item.name == "Blue grey armor":
			var coat := Color("abcfff").srgb_to_linear()
			surface.color = [coat.r, coat.g, coat.b]
			surface.rough *= 0.95
		elif AlienFinish.PAINT.has(stem):
			var paint: Dictionary = AlienFinish.PAINT[stem]
			var tint: Color = paint.get("tint", Color.WHITE) if item.name.ends_with("coated armor") else Color.WHITE
			tint = tint.srgb_to_linear() * float(paint.gain)
			surface.color = [tint.r, tint.g, tint.b]
		elif stem == "TransitGate":
			surface.style = "plain"
		var maps := {
			"albedo": pbr.get("baseColorTexture"), "orm": pbr.get("metallicRoughnessTexture"),
			"normal": item.get("normalTexture"), "emissive": item.get("emissiveTexture"),
		}
		for key in maps:
			if maps[key] != null:
				surface[key] = images[doc.textures[maps[key].index].source]
		result[item.name] = surface
	return result


func write_png(filename: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(OUTPUT + filename, FileAccess.WRITE)
	return file != null and file.store_buffer(bytes)


func export_model(stem: String, path: String, surfaces: Dictionary) -> bool:
	var scene := (load(path) as PackedScene).instantiate() as Node3D
	var sections: Array[Section] = []
	for part: MeshInstance3D in scene.get_children():
		for i in part.mesh.get_surface_count():
			var label := part.get_active_material(i).resource_name
			if not surfaces.has(label):
				push_error("Missing material for %s / %s" % [stem, label])
				scene.free()
				return false
			var section := Section.new(surfaces[label])
			section.append(part.mesh.surface_get_arrays(i), scene.transform * part.transform)
			sections.append(section)
	scene.free()
	return write_mesh(stem, sections)


func export_docks() -> bool:
	var scene := (load("res://assets/sector/tidal/docks.scn") as PackedScene).instantiate() as Node3D
	scene.position = StationOperations.ORIGIN
	scene.scale = Vector3.ONE * StationOperations.SCALE
	# Only the outpost itself is station-relative. The sleds and the stencil
	# layer use the same world-space instance convention as all other groups.
	var station := Transform3D(Basis.IDENTITY, Sector.STATION_POSITION)
	var sections: Array[Section] = [Section.new({}), Section.new({})]
	var freight := {}
	for part: GeometryInstance3D in scene.get_children():
		var pose := scene.transform * part.transform
		if part is MultiMeshInstance3D:
			var batch: MultiMesh = part.multimesh
			if not freight.has(batch.mesh):
				freight[batch.mesh] = "Sled%d" % freight.size()
			var stem: String = freight[batch.mesh]
			if not mesh_once(stem, batch.mesh, finish("station")):
				scene.free()
				return false
			# Headless get_instance_transform() returns identity. The saved
			# buffer still contains each 3x4 transform in row-major order.
			var data := batch.buffer
			if data.size() != batch.instance_count * 12:
				push_error("Unexpected freight buffer in " + str(part.name))
				scene.free()
				return false
			for i in batch.instance_count:
				var j := i * 12
				var parked := Transform3D(
					Vector3(data[j], data[j + 4], data[j + 8]),
					Vector3(data[j + 1], data[j + 5], data[j + 9]),
					Vector3(data[j + 2], data[j + 6], data[j + 10]),
					Vector3(data[j + 3], data[j + 7], data[j + 11]))
				var world := station * pose
				if not StationOperations.RUNS.has(roundi(parked.origin.z)):
					group("parked", stem).instances.append(instance(world * parked))
					continue
				var hauler := StationOperations.Hauler.new(batch, i, parked)
				var run := hauler.run
				var start := hauler.pose
				start.origin.y = 0.0
				var moving := group("freight", stem)
				moving.instances.append(instance(world * start))
				if not moving.has("runs"):
					moving.runs = []
				moving.runs.append([(world * (Vector3.BACK * run.x)).z, (world * (Vector3.BACK * run.y)).z,
					run.z, run.w, run.x])
		else:
			var section := sections[0 if part.get_meta("band") == 0 else 1]
			for s in part.mesh.get_surface_count():
				section.append(part.mesh.surface_get_arrays(s), pose)
	var markings := StationMarkings.build()
	var stencil := finish("markings")
	stencil.albedo = "markings.png"
	# Unreal packages share a case-insensitive namespace with markings.png.
	group("markings", "DockMarkings").instances.append(instance(station * scene.transform))
	var ok := mesh_once("DockMarkings", markings.mesh, stencil)
	markings.free()
	scene.free()
	return ok and write_mesh("Outpost", sections)


func basalt(rock: String) -> String:
	var stem := "Basalt" + rock.to_pascal_case()
	if not materials.has(stem):
		var surface := finish("basalt", HuntingLane.MINERAL, 0.0, 0.92)
		surface.albedo = "basalt-albedo.png"
		surface.normal = "basalt-normal.png"
		surface.orm = "basalt-orm.png"
		if not rock.ends_with("-far"):
			surface.relief = rock + "-normal.png"
			surface.wear = rock + "-mask.png"
		if not mesh_once(stem, HuntingLane.body(rock), surface):
			return ""
	return stem


func export_lane() -> bool:
	var lane := Lane.new()
	lane.populate()
	for rock in lane.rocks:
		group("lane", basalt(rock.get_meta("rock"))).instances.append(instance(rock.transform))
	for key in lane.placements:
		var rubble := group("rubble", basalt(key.get_slice(" ", 0) + "-far"))
		for chip: Array in lane.placements[key]:
			rubble.instances.append(instance(chip[0]))
	var wreck := lane.get_node("TornFrigate") as Node3D
	group("wreck", "Frigate").instances.append(instance(wreck.transform))
	var ok := export_parts("Frigate", wreck)
	lane.free()
	var rocks := Node3D.new()
	SectorVisuals.environment_rocks(rocks)
	for body: StaticBody3D in rocks.get_children():
		var rock := body.get_node("Basalt") as MeshInstance3D
		var name := HuntingLane.PHYSICAL[body.get_index() % HuntingLane.PHYSICAL.size()]
		var physical := group("physical", basalt(name))
		physical.instances.append(instance(body.transform * rock.transform))
		if not physical.has("radii"):
			physical.radii = []
		physical.radii.append((body.get_child(1).shape as SphereShape3D).radius)
	rocks.free()
	return ok


# SectorBackdrop.asteroid_belt creates its MultiMesh inside a static method.
# Replay the desktop M1 draws in order, including shade, even when the dummy
# renderer discards every set_instance_transform call.
func export_belt(scale: Transform3D) -> void:
	const PROFILES := [Vector3.ONE, Vector3(1.22, 0.54, 1.08), Vector3(1.45, 0.79, 0.62)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4671
	for variant in 3:
		var name: String = ["fragment-a-far", "wedge-far", "fragment-c-far"][variant]
		var belt := group("belt", basalt(name))
		belt.speed = [0.0032, 0.0018, 0.0008][variant]
		belt.shades = []
		for index in 160:
			var angle := rng.randf_range(0, TAU)
			var depth := 0.30 * variant + 0.40 * rng.randf()
			var distance := lerpf(1950.0, 2600.0, depth)
			var point := Vector3(cos(angle) * distance, rng.randf_range(-640, -220) + sin(angle * 2.0) * 140.0, sin(angle) * distance)
			var roll := rng.randf()
			var radius := lerpf(90.0, 138.0, roll) if index % 23 == 0 else lerpf(5.5, 65.0, roll * roll)
			var angles := Vector3(asin(rng.randf() * 2.0 - 1.0), rng.randf() * TAU, rng.randf() * TAU)
			var profile: Vector3 = PROFILES[(index + variant) % PROFILES.size()]
			var basis := Basis.from_euler(angles) * Basis.from_scale(profile * radius * lerpf(1.0, 0.72, depth))
			belt.instances.append(instance(scale * Transform3D(basis, point)))
			belt.shades.append(lerpf(0.39, 1.0, rng.randf()) * lerpf(0.89, 0.49, depth))


func export_backdrop() -> bool:
	var sky := Node3D.new()
	sky.scale = Vector3.ONE * SectorBackdrop.scenery_scale(0)
	export_belt(sky.transform)
	SectorBackdrop.wreckage_field(sky, 0)
	SectorBackdrop.build_structures(sky, 0)
	for model: Node3D in sky.get_children():
		var kind := "debris"
		var stem := "Debris%d" % model.get_index()
		if model.name.begins_with("DerelictFreighter"):
			kind = "derelict"
			stem = "Derelict"
		elif model.name == "SupplyStaging":
			kind = "gantry"
			stem = "Gantry"
		elif model.name == "OrbitalDebris":
			stem = "OrbitalDebris"
		if not materials.has(stem) and not export_parts(stem, model):
			sky.free()
			return false
		group(kind, stem).instances.append(instance(sky.transform * model.transform))
	sky.free()
	var gate := SectorMaps.gate_position(0, 1)
	var path := "res://assets/sector/transit-gate.glb"
	group("gate", "TransitGate").instances.append(instance(Transform3D(Basis.looking_at(-gate), gate)))
	return export_model("TransitGate", path, hull_materials("TransitGate", path))


func export_parts(stem: String, model: Node3D) -> bool:
	var sections: Array[Section] = []
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", false, false):
		for s in part.mesh.get_surface_count():
			var surface: Dictionary
			if stem == "Frigate":
				var shader := part.get_active_material(s) as ShaderMaterial
				var glow := Color.BLACK
				if shader.get_shader_parameter("lamp") != null:
					glow = shader.get_shader_parameter("lamp").srgb_to_linear() * shader.get_shader_parameter("lamp_energy")
				var metal = shader.get_shader_parameter("metal")
				var tile = shader.get_shader_parameter("plate_size")
				surface = finish("wreck", shader.get_shader_parameter("paint"), 0.4 if metal == null else metal, 0.6, glow)
				surface.albedo = "freighter-panel-albedo.png"
				surface.tile = 17.0 if tile == null else tile
			else:
				var mat := part.get_active_material(s) as StandardMaterial3D
				var glow := mat.emission.srgb_to_linear() * mat.emission_energy_multiplier if mat.emission_enabled else Color.BLACK
				surface = finish("plain", mat.albedo_color, mat.metallic, mat.roughness, glow)
				if mat.uv1_triplanar and mat.albedo_texture:
					surface.style = "panel"
					surface.albedo = mat.albedo_texture.resource_path.get_file()
					surface.tile = 1.0 / mat.uv1_scale.x
			var section := Section.new(surface)
			section.append(part.mesh.surface_get_arrays(s), part.transform)
			sections.append(section)
	return write_mesh(stem, sections)


# Use the game's profile meshes, with one shared unit mesh per shape and
# finish. Instance paint travels in DRB2 vertex colors, including lamp alpha.
func export_kit(kind: String, kit: ExpeditionLandmarks, pose: Transform3D) -> bool:
	var models := Node3D.new()
	kit._finish(models)
	var batch_index := 0
	for profile in kit.batches.size():
		var parts: Array = kit.batches[profile]
		if parts.is_empty():
			continue
		var mesh: Mesh = models.get_child(batch_index).multimesh.mesh
		batch_index += 1
		for part: Array in parts:
			var paint: Color = part[1]
			var stem := "Kit%d%s" % [profile, paint.to_html()]
			if not materials.has(stem) and not mesh_once(stem, mesh, finish("kit"), paint.srgb_to_linear()):
				models.free()
				return false
			group(kind, stem).instances.append(instance(pose * part[0]))
	models.free()
	return true


func collect_colliders(parent: Node3D, origin: Vector3) -> void:
	for collider: CollisionShape3D in parent.find_children("*", "CollisionShape3D", true, false):
		var point := xyz(origin + collider.get_parent().position + collider.position)
		if collider.shape is SphereShape3D:
			spheres.append({"position": point, "radius": collider.shape.radius})
		else:
			boxes.append({"position": point, "size": xyz(collider.shape.size)})


func export_sites() -> bool:
	var hub := Transform3D(Basis.IDENTITY, ExpeditionSites.hub(0))
	for bounds in ExpeditionLandmarks.boxes(0):
		boxes.append({"position": xyz(hub * bounds.get_center()), "size": xyz(bounds.size)})
	var yard := ExpeditionLandmarks.new()
	yard.signal_color = ExpeditionLandmarks.FIRE
	yard._watch()
	var detail := preload("res://scripts/facility_detail.gd").new()
	detail._layout(0, 0)
	if not export_kit("hub", yard, hub) or not export_kit("hub", detail.yard, hub):
		return false
	var field := Node3D.new()
	FieldTerrain.build(field, 0, false)
	collect_colliders(field, Vector3.ZERO)
	var girders := FieldTerrain.Fragments.new()
	for body: CollisionShape3D in field.get_node("FieldHull").get_children():
		girders.girder(body.position, body.get_index() % 5, signi(roundi(body.position.x - hub.origin.x)))
	field.free()
	if not export_kit("terrain", girders, Transform3D.IDENTITY):
		return false
	for slot in ExpeditionSites.SLOTS:
		var site := Transform3D(Basis.IDENTITY, ExpeditionSites.point(0, slot))
		var hull := Node3D.new()
		SurveyArt.build(hull, 0, slot, false)
		collect_colliders(hull, site.origin)
		hull.free()
		var art := SurveyArt.new()
		art.kit.mount.origin = SurveyArt.ORIGIN
		[art._boats, art._tooth, art._dish, art._garden][slot].call()
		if not export_kit("survey", art.kit, site):
			return false
	return export_relay()


func export_relay() -> bool:
	var radio := Node3D.new()
	var relay := StorySites.Relay.new()
	var lamps := ExpeditionLandmarks.new()
	relay._bus(lamps)
	relay._wings(lamps)
	relay.mount = relay.DISH
	lamps.mount = relay.DISH
	relay._reflector(radio, lamps)
	var point := Story.site_position(Story.STEPS[Story.BEACON_STEP])
	var pose := Transform3D(Basis(Vector3.UP, -PI - 0.39), point + Vector3.DOWN * 11.8)
	var ok := export_parts("Reflector", radio)
	radio.free()
	group("relay", "Reflector").instances.append(instance(pose))
	return ok and export_kit("relay", relay, pose) and export_kit("relay", lamps, pose)


func write_mesh(stem: String, sections: Array[Section]) -> bool:
	var file := FileAccess.open(OUTPUT + stem + ".mesh", FileAccess.WRITE)
	if not file or sections.is_empty():
		push_error("Cannot export " + stem)
		return false
	file.store_32(MAGIC)
	file.store_32(sections.size())
	materials[stem] = []
	for section in sections:
		@warning_ignore("integer_division")
		var count := section.vertices.size() / STRIDE
		if count == 0 or section.indices.is_empty() or section.indices.size() % 3 != 0:
			push_error("Invalid triangle section in " + stem)
			return false
		file.store_32(count)
		file.store_32(section.indices.size())
		if not file.store_buffer(section.vertices.to_byte_array()) or not file.store_buffer(section.indices.to_byte_array()):
			push_error("Write failed for " + stem)
			return false
		materials[stem].append(section.material)
	print("%s: %d sections, %d bytes" % [stem, sections.size(), file.get_position()])
	return true
