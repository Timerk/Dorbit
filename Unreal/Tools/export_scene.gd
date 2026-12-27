extends SceneTree
## After importing the project, run Godot --headless --path . --script res://Unreal/Tools/export_scene.gd
## DRB1 keeps Godot metres, axes and clockwise triangles. The UE reader converts them.

const OUTPUT := "res://build/ue59/scene/"
const MAGIC := 0x44524231
const STRIDE := 12
const HULLS := {
	"Waymark": "res://assets/ships/liberator.glb",
	"Sentinel": "res://assets/aliens/sentinel.glb",
}

var materials := {}


class Section:
	var vertices := PackedFloat32Array()
	var indices := PackedInt32Array()
	var material: Dictionary

	func _init(surface: Dictionary) -> void:
		material = surface

	func append(arrays: Array, pose: Transform3D) -> void:
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var normal_basis := pose.basis.inverse().transposed()
		var offset := vertices.size()
		@warning_ignore("integer_division")
		var first := offset / STRIDE
		vertices.resize(offset + positions.size() * STRIDE)
		for i in positions.size():
			var p := pose * positions[i]
			var n := (normal_basis * normals[i]).normalized()
			var uv := uvs[i]
			var c := Color.WHITE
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
			offset += STRIDE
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
	for channel in ["albedo", "normal", "orm"]:
		var file := "rock-%s.png" % channel
		if DirAccess.copy_absolute("res://assets/sector/" + file, OUTPUT + file) != OK:
			push_error("Cannot copy " + file)
			return
	for i in 3:
		var surface := SectorVisuals.asteroid_surface(0, i)
		var tint := surface.albedo_color.srgb_to_linear()
		var rock := {
			"color": [tint.r, tint.g, tint.b], "metal": surface.metallic,
			"rough": surface.roughness, "glow": [0, 0, 0],
			"albedo": "rock-albedo.png", "normal": "rock-normal.png", "orm": "rock-orm.png",
		}
		if not export_model("Rock%d" % i, "res://assets/sector/asteroid-%d.glb" % i, {"Asteroid substrate": rock}):
			return
	if not export_docks():
		return
	var manifest := FileAccess.open(OUTPUT + "materials.json", FileAccess.WRITE)
	if not manifest or not manifest.store_string(JSON.stringify(materials, "\t") + "\n"):
		push_error("Cannot write materials.json")
		return
	quit(0)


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
		elif stem == "Sentinel":
			surface.color = [1.9, 1.9, 1.9]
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
	# Structure, fittings and freight. Keep every visibility band and the
	# original parked poses, before StationOperations dispatches the sleds.
	var sections: Array[Section] = [Section.new({}), Section.new({}), Section.new({})]
	for part: GeometryInstance3D in scene.get_children():
		var pose := scene.transform * part.transform
		if part is MultiMeshInstance3D:
			var batch: MultiMesh = part.multimesh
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
				for s in batch.mesh.get_surface_count():
					sections[2].append(batch.mesh.surface_get_arrays(s), pose * parked)
		else:
			var section := sections[0 if part.get_meta("band") == 0 else 1]
			for s in part.mesh.get_surface_count():
				section.append(part.mesh.surface_get_arrays(s), pose)
	scene.free()
	return write_mesh("Outpost", sections)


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
