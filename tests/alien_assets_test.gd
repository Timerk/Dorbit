extends SceneTree
## Source and exported-client checks for the shared textured encounter models.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

var checks := 0
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run() -> void:
	# Before any presentation factory runs, server-side enemies must not load art.
	for kind: String in Alien.TYPES:
		var server_alien := Alien.new()
		server_alien.kind = kind
		server_alien.render_enabled = false
		root.add_child(server_alien)
		check(server_alien.model == null and server_alien.get_child_count() == 1,
			kind + " server creates only the gameplay collider")
		check(not server_alien.is_processing(), kind + " server skips presentation")
		check(not ResourceLoader.has_cached("res://assets/aliens/%s.glb" % kind.to_lower())
			and not ResourceLoader.has_cached("res://assets/aliens/%s-surface.png" % kind.to_lower()),
			kind + " server does not load a visual asset")
		var diameter := SectorVisuals.destruction_size(server_alien)
		check(diameter > 0 and (not Alien.VISUAL_DIAMETERS.has(kind)
			or is_equal_approx(diameter, float(Alien.VISUAL_DIAMETERS[kind]) * float(Alien.VISUAL_SCALE[kind]))),
			kind + " server knows the visual destruction size without a mesh")
		server_alien.free()
	var preview := ContractPreview.new()
	root.add_child(preview)
	var sizes: Array[float] = []
	for kind: String in Alien.VISUAL_DIAMETERS:
		var alien := Alien.new()
		alien.kind = kind
		alien.home_position = Vector3.ZERO
		root.add_child(alien)
		if Alien.OrchardModel.PETALS.has(kind):
			sizes.append(check_orchard(alien, preview))
			alien.free()
			continue
		var meshes := alien.model.find_children("*", "MeshInstance3D", true, false)
		check(meshes.size() == 1, kind + " uses one imported textured mesh")
		check(alien.model.find_children("*", "Camera3D", true, false).is_empty()
			and alien.model.find_children("*", "CollisionShape3D", true, false).is_empty(),
			kind + " model brings no studio or new physics geometry")
		if meshes.size() != 1:
			alien.free()
			continue
		var instance := meshes[0] as MeshInstance3D
		var mesh := instance.mesh as ArrayMesh
		var bounds := mesh.get_aabb()
		var diameter := float(Alien.VISUAL_DIAMETERS[kind])
		sizes.append(bounds.size.length())
		check(bounds.get_center().length() < .001 and absf(bounds.size.length() - diameter) < .001,
			kind + " is centered at its existing size tier")
		check(instance.transform.is_equal_approx(Transform3D.IDENTITY)
			and alien.model.scale.is_equal_approx(Vector3.ONE * float(Alien.VISUAL_SCALE[kind])),
			kind + " retains its baked orientation with presentation scaling")
		var collision := alien.get_child(0) as CollisionShape3D
		check(collision.shape is SphereShape3D and is_equal_approx(collision.shape.radius, float(Alien.TYPES[kind].get("radius", 2.2))),
			kind + " keeps its configured collision sphere")
		check(alien.hull == Alien.TYPES[kind]["hull"] and alien.shield == Alien.TYPES[kind]["shield"]
			and alien.laser_damage == Alien.TYPES[kind]["damage"], kind + " keeps combat tuning")
		var outermost := 0.0
		for surface in mesh.get_surface_count():
			for vertex: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				outermost = maxf(outermost, (vertex / Alien.SHIELD_RADII[kind]).length_squared())
		check(outermost < 0.97 and outermost > 0.8, "%s shield closes over the whole hull without a wide gap (%.2f)" % [kind, sqrt(outermost)])
		if Alien.MUZZLES.has(kind):
			check_sylith(alien, instance)
		else:
			check_finish(kind, mesh)
		preview.show_kind(kind)
		var preview_mesh := preview.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		check(preview_mesh.mesh == mesh, kind + " preview shares the actual encounter mesh")
		if not Alien.MUZZLES.has(kind):
			check_hull_finish(alien, instance, preview_mesh)
		check_drive(alien, mesh)
		check(preview.model.scale == alien.model.scale and preview.camera.size >= diameter * float(Alien.VISUAL_SCALE[kind]) * 0.7,
			kind + " preview frames the same enlarged model")
		check(preview.camera.position.length() > diameter * float(Alien.VISUAL_SCALE[kind]),
			kind + " preview camera stays outside the enlarged hull")
		alien.take_damage(alien.max_hull + alien.max_shield + 1, null)
		check(not alien.alive and not alien.visible and alien.collision_layer == 0,
			kind + " destruction still hides the model and disables collision")
		alien.reset_health()
		check(alien.alive and alien.visible and alien.collision_layer == 2,
			kind + " respawn restores visibility and collision")
		alien.free()
	# Gate aliens without authored art use colored placeholder models.
	var placeholders: Array = Alien.TYPES.keys().filter(func(kind: String): return not Alien.VISUAL_DIAMETERS.has(kind))
	check(sizes.size() == Alien.TYPES.size() - placeholders.size() and sizes[0] < sizes[1] and sizes[1] < sizes[2],
		"Scout, Sentinel and Heavy retain increasing visual size")
	check(Alien.VISUAL_DIAMETERS.size() == Alien.TYPES.size() - placeholders.size(),
		"Every authored encounter type has a client model and a mesh-free server diameter")
	# Gates with authored art get full model checks; the rest use placeholders.
	for gate_id: String in GalaxyGates.ORDER:
		var faction: Array = GalaxyGates.info(gate_id)["pool"].keys()
		if faction.all(func(kind: String): return kind in placeholders):
			check_placeholders(faction)
		else:
			check_gate_models(gate_id)
	# Gate rosters are their own faction progressions, checked separately.
	var roster: Array = Alien.TYPES.keys().filter(func(kind: String): return not kind in GalaxyGates.arena_kinds())
	roster.sort_custom(func(a: String, b: String): return Alien.TYPES[a]["hull"] < Alien.TYPES[b]["hull"])
	var previous_diameter := 0.0
	for kind: String in roster:
		var alien := Alien.new()
		alien.kind = kind
		root.add_child(alien)
		var bounds := AABB()
		var first := true
		for part: MeshInstance3D in alien.model.find_children("*", "MeshInstance3D", true, false):
			for corner in range(8):
				var point := alien.to_local(part.to_global(part.get_aabb().get_endpoint(corner)))
				bounds = AABB(point, Vector3.ZERO) if first else bounds.expand(point)
				first = false
		var diameter := bounds.size.length()
		check(not first and diameter > previous_diameter, kind + " is visually larger than every weaker alien")
		previous_diameter = diameter
		check(is_equal_approx((alien.get_child(0) as CollisionShape3D).shape.radius, float(Alien.TYPES[kind].get("radius", 2.2)))
			and alien.hull == Alien.TYPES[kind]["hull"] and alien.shield == Alien.TYPES[kind]["shield"]
			and alien.laser_damage == Alien.TYPES[kind]["damage"], kind + " enlargement preserves collider and combat tuning")
		if kind in ["Marauder", "Warden"]:
			check(diameter >= 20.0, kind + " M3 silhouette spans at least 20 m")
		elif kind in ["Ravager", "Overlord"]:
			check(diameter >= 35.0, kind + " M4 silhouette spans at least 35 m")
		print("ALIEN_SIZE %s diameter=%.2f m" % [kind, diameter])
		alien.free()
	preview.free()
	print("Alien asset checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_orchard(alien: Alien, preview: ContractPreview) -> float:
	var kind := alien.kind
	var model := alien.model
	var parts := model.find_children("*", "MeshInstance3D", true, false)
	var bounds := SectorVisuals.hull_bounds(model)
	var diameter := bounds.size.length()
	check(is_equal_approx(diameter, Alien.VISUAL_DIAMETERS[kind]) and bounds.get_center().length() < 0.001,
		kind + " rests centred in the advertised envelope")
	check(parts.size() == 1 + Alien.OrchardModel.PETALS[kind] and alien.is_processing(),
		kind + " animates its own set of hinged cutters")
	preview.show_kind(kind)
	var display := preview.model.find_children("*", "MeshInstance3D", true, false)
	for i in parts.size():
		var part := parts[i] as MeshInstance3D
		check(part.mesh == display[i].mesh and part.mesh.get_surface_count() == 1,
			kind + " reuses the same single-pass geometry in flight and preview")
	var body := alien.transform
	var before: Transform3D = parts[1].transform
	model.animate(1.0, true, true, true, true)
	check(parts[1].transform != before and alien.transform == body and display[1].transform == before,
		kind + " communicates its combat pose independently of idle spin, aim and preview")
	if kind == "Custodian":
		check(parts[1].get_instance_shader_parameter("armed") == 1.0 and not display[1].get_instance_shader_parameter("armed"),
			"Custodian warning affects only the firing machine")
	model.animate(1.0, false, false, false, true)
	check(parts[1].transform.is_equal_approx(before), kind + " restores its quiet pose")
	# The plume sits over the chamber's lit stern lens, which never turns with the arms.
	var drive := model.get_node_or_null("Drive") as AlienDrive
	check(drive != null and drive.multimesh == AlienDrive.layout(kind), kind + " has working drives")
	var core := parts[0] as MeshInstance3D
	var arrays := core.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tints: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for port: Array in AlienDrive.NOZZLES[kind]["ports"]:
		var place := Vector3(port[0], port[1], port[2])
		var rim := 0.0
		for i in points.size():
			var point := core.transform * points[i]
			if tints[i].a > 0.25 and tints[i].r > tints[i].g and absf(point.z - place.z) < 0.15:
				rim = maxf(rim, Vector2(point.x - place.x, point.y - place.y).length())
		check(absf(rim - float(port[3])) < 0.05, kind + " plume leaves its stern lens")
	# The generic attitude leans the artwork while the cutters keep their own pose.
	alien._motion.bank = 0.4
	alien._process(0.0)
	check(alien.transform == body and not model.basis.is_equal_approx(alien._rest) and parts[1].transform.is_equal_approx(before),
		kind + " banks without moving its body or cutters")
	alien._motion.bank = 0.0
	alien._process(0.0)
	var hull := HullFracture.of(alien)
	check(hull.parts.size() == parts.size(), kind + " breaks into its own core and cutters")
	for worn: ShaderMaterial in hull.dress(PackedVector3Array([Vector3.ZERO]), 1.0).values():
		check(worn.get_shader_parameter("vertex_paint") == true, kind + " wreckage keeps the machine's pigment")
	check_orchard_shield(alien, parts)
	return diameter


func check_orchard_shield(alien: Alien, parts: Array) -> void:
	if not Alien.SHIELD_RADII.has(alien.kind):
		check(false, alien.kind + " needs a shield for beam contacts and impacts")
		return
	var shell := Transform3D(SectorVisuals.shield_basis(alien), alien.global_position).affine_inverse()
	var direction := Vector3(1, 2, -3).normalized()
	var contact := alien.global_position + direction * SectorVisuals.shield_reach(alien, direction)
	check(is_equal_approx((shell * contact).length(), 1.0), alien.kind + " beam ends on the drawn shield")
	# Check the chamber and every hinged cutter at rest, mid-swing and fully deployed.
	var outermost := 0.0
	for delta in [0.0, 0.3, 0.4]:
		alien.model.animate(delta, true, true, true, false)
		for part: MeshInstance3D in parts:
			var to_shell := shell * part.global_transform
			for vertex: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				outermost = maxf(outermost, (to_shell * vertex).length_squared())
	check(outermost < 0.97 and outermost > 0.8, "%s shield fits its moving cutters (%.2f)" % [alien.kind, sqrt(outermost)])


## Flight and preview hulls draw the same shared surfaces over the untouched import.
func check_hull_finish(alien: Alien, part: MeshInstance3D, preview: MeshInstance3D) -> void:
	var kind := alien.kind
	check(alien.model.find_children("*", "Light3D", true, false).is_empty(), kind + " needs no additional lights")
	var paint: ShaderMaterial
	var maps := {}
	for index in part.mesh.get_surface_count():
		var source := part.mesh.surface_get_material(index) as BaseMaterial3D
		var finish := part.get_active_material(index)
		check(preview.get_active_material(index) == finish, kind + " preview shares the flight finish")
		if source.emission_enabled:
			check(finish == source, kind + " keeps its imported optics")
			continue
		var hull := finish as ShaderMaterial
		check(hull != null and hull.shader == AlienFinish.SHADER, kind + " lights " + source.resource_name + " with the hull shader")
		if hull == null:
			continue
		check(hull.get_shader_parameter("albedo_map") == source.albedo_texture, kind + " keeps its authored colours")
		maps[hull.get_shader_parameter("surface_map")] = true
		if source.resource_name.ends_with("coated armor"):
			paint = hull
	check(maps.size() == 1 and maps.keys()[0] is Texture2D, kind + " shares one baked surface map")
	check(paint != null, kind + " has painted plates")
	if paint == null:
		return
	# The old finish multiplied paint by up to 4.2 as flat emission.
	check(float(paint.get_shader_parameter("fill_near")) < 0.3 and float(paint.get_shader_parameter("rim_near")) < 0.3, kind + " lets the sector sun shade its paint up close")
	var rim: Color = paint.get_shader_parameter("type_color")
	var color: Color = Alien.TYPES[kind]["color"]
	check(absf(rim.h - color.h) < 0.02 or absf(rim.h - color.h) > 0.98, kind + " keeps its identifying hue on the rim")
	var arrays := part.mesh.surface_get_arrays(0)
	check((arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
		kind + " has the second UV set its surface map needs")


## Nozzle data has to match the modelled engines: every port sits over an aft emitter.
func check_drive(alien: Alien, mesh: ArrayMesh) -> void:
	var kind := alien.kind
	var drive := alien.model.get_node_or_null("Drive") as AlienDrive
	check(drive != null, kind + " has working drives")
	if drive == null:
		return
	# Assault ships borrow an authored hull with its engines.
	var hull := Alien.model_kind(kind)
	var ports: Array = AlienDrive.NOZZLES[hull]["ports"]
	check(drive.multimesh == AlienDrive.layout(hull) and drive.multimesh.instance_count == ports.size(),
		kind + " draws all its nozzles at once from a shared layout")
	var bounds := mesh.get_aabb()
	var lights := PackedVector3Array()
	for index in mesh.get_surface_count():
		if mesh.surface_get_material(index).resource_name.ends_with("emission") or mesh.surface_get_material(index).resource_name == "Resonance light":
			lights.append_array(mesh.surface_get_arrays(index)[Mesh.ARRAY_VERTEX])
	for port: Array in ports:
		var place := Vector3(port[0], port[1], port[2])
		var radius: float = port[3]
		var seated := false
		for light in lights:
			if Vector2(light.x - place.x, light.y - place.y).length() < radius * 1.3 and light.z < place.z and light.z > place.z - radius * 2.5:
				seated = true
				break
		check(seated, kind + " plume leaves a modelled emitter")
		# The Ascendant's drives sit on its spindle, inside the depth of the hoop.
		var stern := 0.5 if kind == "Ascendant" else 0.18
		check(place.z > bounds.end.z - bounds.size.z * stern and place.z < bounds.end.z + radius, kind + " plume starts at the stern")


func check_finish(kind: String, mesh: ArrayMesh) -> void:
	var textures := {}
	var painted := false
	var luminous := false
	var forward_optics := false
	var rear_exhaust := false
	var lod_count := 0
	var triangles := 0
	var bounds := mesh.get_aabb()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		check(not vertices.is_empty() and uv.size() == vertices.size() and normals.size() == vertices.size(),
			kind + " surface preserves geometry, UVs and normals")
		var finite := true
		for vertex in vertices:
			finite = finite and vertex.is_finite()
		check(finite, kind + " surface positions are finite")
		triangles += indices.size() / 3
		var data := RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
		lod_count += data.get("lods", []).size()
		for channel in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
			var texture := material.get_texture(channel)
			check(texture != null and texture.get_size() == Vector2(2048, 2048), kind + " has a 2K runtime atlas")
			if texture != null:
				textures[texture.get_instance_id()] = true
		check(material.get_texture(BaseMaterial3D.TEXTURE_METALLIC) == material.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS),
			kind + " shares metallic and roughness maps")
		if material.resource_name.ends_with("coated armor"):
			painted = material.clearcoat_enabled
			check(not material.emission_enabled, kind + " paint does not glow by itself")
		elif material.resource_name.ends_with("sensor emission") and material.emission_enabled:
			luminous = true
			for vertex in vertices:
				forward_optics = forward_optics or vertex.z < bounds.position.z + .04
				rear_exhaust = rear_exhaust or vertex.z > bounds.end.z - bounds.size.length() * .08
	check(textures.size() == 3 and painted and luminous, kind + " retains three shared maps, coated armor and emission")
	# Vashar crystals are deliberately low-poly faceted hulls without forward optics.
	var vashar := kind in GalaxyGates.arena_kinds()
	check(vashar or (forward_optics and rear_exhaust), kind + " cannons face -Z and exhausts face +Z")
	check(lod_count > 0 and triangles > (1500 if vashar else 30000), kind + " retains detailed geometry and generated distance LODs")
	print("ALIEN_GEOMETRY %s triangles=%d lod_levels=%d" % [kind, triangles, lod_count])


## Sylith hulls share four maps, carry no emissive armor and bring authored LODs.
func check_sylith(alien: Alien, instance: MeshInstance3D) -> void:
	var kind := alien.kind
	var mesh := instance.mesh as ArrayMesh
	var bounds := mesh.get_aabb()
	var atlas := 2048 if kind == "Wisp" else 4096
	var maps := {}
	var triangles := 0
	var farthest := 0
	var drive_light: Array[int] = []
	var ports: Array = AlienDrive.NOZZLES[kind]["ports"]
	drive_light.resize(ports.size())
	var muzzle_light: Array[int] = []
	muzzle_light.resize(Alien.MUZZLES[kind].size())
	check(mesh.get_surface_count() == 3, kind + " draws in three surfaces")
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		check(arrays[Mesh.ARRAY_TEX_UV].size() == vertices.size() and arrays[Mesh.ARRAY_TANGENT].size() == vertices.size() * 4,
			kind + " surface has UVs and tangents for its normal map")
		check(material.cull_mode == BaseMaterial3D.CULL_BACK and not material.vertex_color_use_as_albedo, kind + " is a closed, opaque hull")
		for channel in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
			var texture := material.get_texture(channel)
			check(texture != null and texture.get_size() == Vector2.ONE * atlas, "%s has a %d atlas" % [kind, atlas])
			if texture != null:
				maps[texture.get_instance_id()] = true
		check(material.get_texture(BaseMaterial3D.TEXTURE_METALLIC) == material.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS)
			and material.ao_enabled and material.ao_texture == material.roughness_texture, kind + " packs occlusion, roughness and metal in one map")
		if material.emission_texture != null:
			maps[material.emission_texture.get_instance_id()] = true
		triangles += arrays[Mesh.ARRAY_INDEX].size() / 3
		var data := RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
		var lods: Array = data.get("lods", [])
		var stride := 2 if vertices.size() <= 65536 else 4
		farthest += (lods.back()["index_data"].size() / stride if not lods.is_empty() else arrays[Mesh.ARRAY_INDEX].size()) / 3
		match material.resource_name:
			"Nacre ceramic":
				check(not material.emission_enabled and material.clearcoat_enabled and material.backlight_enabled,
					kind + " ceramic is shaped by light alone")
				check(lods.size() >= 3, kind + " ceramic has distance levels")
			"Petrol titanium hull":
				check(material.emission_enabled and material.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY
					and material.emission_energy_multiplier <= 1.0, kind + " hull glows only where its map has lamps")
				check(lods.size() >= 3, kind + " machinery has distance levels")
			"Resonance light":
				check(material.emission_enabled and material.emission_energy_multiplier <= 2.0, kind + " apertures keep their color")
				for vertex in vertices:
					for index in drive_light.size():
						var port: Array = ports[index]
						var offset := vertex - Vector3(port[0], port[1], port[2])
						drive_light[index] += int(Vector2(offset.x, offset.y).length() < port[3] * 1.05 and absf(offset.z) < port[3])
					for index in muzzle_light.size():
						muzzle_light[index] += int(vertex.distance_to(Alien.MUZZLES[kind][index]) < 0.6)
			_:
				check(false, kind + " has an unknown surface " + material.resource_name)
	check(maps.size() == 4, kind + " shares four maps between its surfaces")
	check(drive_light.min() > 0, kind + " lists a nozzle at every modelled drive")
	check(muzzle_light.min() > 0 or kind == "Wisp", kind + " fires from its lit bores")
	for port: Array in ports:
		check(port[2] > 0.0 and port[3] > 0.0 and bounds.grow(0.05).has_point(Vector3(port[0], port[1], port[2])), kind + " drives point aft")
	for muzzle: Vector3 in Alien.MUZZLES[kind]:
		check(muzzle.z < 0.0 and bounds.grow(0.05).has_point(muzzle), kind + " guns point forward")
	check(triangles >= 29000 and triangles <= 100000, kind + " stays inside its triangle budget")
	# Fourteen Wisps can fill the arena, so the last level must cost next to nothing.
	check(farthest * 8 < triangles, kind + " drops at least seven eighths of its triangles far away")
	var source := FileAccess.open("res://assets/aliens/%s.glb" % kind.to_lower(), FileAccess.READ)
	if source != null: # Exported games carry only the imported scene.
		check(source.get_length() < 50 * 1024 * 1024, kind + " source fits the repository's file limit")
	# The hit sphere must sit inside the hull that pilots see.
	var scale := float(Alien.VISUAL_SCALE[kind])
	var radius := float(Alien.TYPES[kind].get("radius", 2.2))
	var widest := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * scale * 0.5
	check(widest > radius and widest < radius * 7.0, kind + " silhouette covers its hit radius")
	# Drawn effects follow the modelled guns, hull and tips instead of the bounding box.
	alien.look_at(Vector3(40, 12, -70))
	var start := alien.global_position - alien.global_basis.z * 3.0
	var drawn := CombatVfx.drawn_muzzle(root, start)
	check(Alien.MUZZLES[kind].any(func(point: Vector3) -> bool: return alien.model.to_global(point).distance_to(drawn) < 0.001),
		kind + " beams leave a modelled gun")
	check(CombatVfx.drawn_muzzle(root, start + Vector3.UP * 500.0).is_equal_approx(start + Vector3.UP * 500.0),
		kind + " does not claim another ship's beam")
	for axis: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		var direction := alien.global_basis * axis
		var half := absf(axis.dot(bounds.size)) * 0.5 * scale
		var shield := SectorVisuals.shield_reach(alien, direction)
		check(shield >= half and shield < half * 1.8, kind + " shield closes over the hull without a wide gap")
		check(SectorVisuals.hull_contact(alien, direction).length() <= half + SectorVisuals.HULL_FLASH_OFFSET + 0.01,
			kind + " hull sparks stay on the hull")
	alien.rotation = Vector3.ZERO
	print("ALIEN_GEOMETRY %s triangles=%d farthest=%d" % [kind, triangles, farthest])


func check_gate_models(gate_id: String) -> void:
	var previous := 0.0
	for kind: String in GalaxyGates.info(gate_id)["pool"]:
		var alien := Alien.new()
		alien.kind = kind
		root.add_child(alien)
		var instance := alien.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var diameter := instance.mesh.get_aabb().size.length() * float(Alien.VISUAL_SCALE[kind])
		check(diameter > previous, kind + " is larger than the previous faction tier")
		check(is_equal_approx(SectorVisuals.destruction_size(alien), float(Alien.VISUAL_DIAMETERS[kind]) * float(Alien.VISUAL_SCALE[kind])), kind + " destruction size matches its exported model")
		previous = diameter
		print("ALIEN_SIZE %s diameter=%.2f m" % [kind, diameter])
		alien.free()


func check_placeholders(kinds: Array) -> void:
	var previous := 0.0
	for kind: String in kinds:
		var alien := Alien.new()
		alien.kind = kind
		root.add_child(alien)
		var diameter := SectorVisuals.destruction_size(alien)
		check(not alien.model.find_children("*", "MeshInstance3D", true, false).is_empty(), kind + " has a placeholder model")
		check(diameter > previous, kind + " placeholder is larger than the previous tier of its faction")
		check(is_equal_approx((alien.get_child(0) as CollisionShape3D).shape.radius, float(Alien.TYPES[kind].get("radius", 2.2))), kind + " uses its configured collider")
		previous = diameter
		alien.free()
