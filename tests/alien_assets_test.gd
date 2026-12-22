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
		check(not server_alien.is_processing(), kind + " server skips camera-dependent finish")
		check(not ResourceLoader.has_cached("res://assets/aliens/%s.glb" % kind.to_lower()),
			kind + " server does not load a visual asset")
		var diameter := SectorVisuals.destruction_size(server_alien)
		check(diameter > 0 and (not Alien.VISUAL_DIAMETERS.has(kind)
			or is_equal_approx(diameter, float(Alien.VISUAL_DIAMETERS[kind]) * float(Alien.VISUAL_SCALE[kind]))),
			kind + " server knows the visual destruction size without a mesh")
		server_alien.free()
	var preview := ContractPreview.new()
	root.add_child(preview)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var sizes: Array[float] = []
	for kind: String in Alien.VISUAL_DIAMETERS:
		var alien := Alien.new()
		alien.kind = kind
		alien.home_position = Vector3.ZERO
		root.add_child(alien)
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
		if Alien.NOZZLES.has(kind):
			check_sylith(alien, instance)
		else:
			check_finish(kind, mesh)
		preview.show_kind(kind)
		var preview_mesh := preview.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		check(preview_mesh.mesh == mesh, kind + " preview shares the actual encounter mesh")
		check_flight_finish(alien, instance, preview_mesh, camera)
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
		"Every authored encounter type has an imported model and a mesh-free server diameter")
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
		check(is_equal_approx((alien.get_child(0) as CollisionShape3D).shape.radius, 2.2)
			and alien.hull == Alien.TYPES[kind]["hull"] and alien.shield == Alien.TYPES[kind]["shield"]
			and alien.laser_damage == Alien.TYPES[kind]["damage"], kind + " enlargement preserves collider and combat tuning")
		if kind in ["Marauder", "Warden"]:
			check(diameter >= 20.0, kind + " M3 silhouette spans at least 20 m")
		elif kind in ["Ravager", "Overlord"]:
			check(diameter >= 35.0, kind + " M4 silhouette spans at least 35 m")
		print("ALIEN_SIZE %s diameter=%.2f m" % [kind, diameter])
		alien.free()
	preview.free()
	camera.free()
	print("Alien asset checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_flight_finish(alien: Alien, part: MeshInstance3D, preview: MeshInstance3D, camera: Camera3D) -> void:
	var kind := alien.kind
	var patrol := kind in ["Scout", "Sentinel", "Heavy", "Skirmisher", "Raider"]
	check(alien.is_processing() == patrol, kind + " only tracks camera distance on the M1 and M2 patrol classes")
	check(alien.model.find_children("*", "Light3D", true, false).is_empty(),
		kind + " needs no additional lights")
	var finishes := {}
	for index in part.mesh.get_surface_count():
		var source := part.mesh.surface_get_material(index) as BaseMaterial3D
		var finish := part.get_surface_override_material(index) as BaseMaterial3D
		check(preview.get_active_material(index) == source, kind + " preview keeps the imported finish")
		if not patrol or source.resource_name not in ["Graphite armor", "Dark mechanical structure", "Gunmetal"]:
			check(part.get_active_material(index) == source, kind + " keeps unaffected surfaces")
			continue
		if finish != null:
			finishes[source.resource_name] = finish
			check(finish != source and not source.emission_enabled and finish.emission_enabled
				and finish.albedo_texture == source.albedo_texture and finish.next_pass == null,
				kind + " lifts existing surfaces in one pass without changing shared maps")
	if not patrol:
		return
	check(finishes.size() == 3, kind + " defines the span, hooks and rim")
	if finishes.size() != 3:
		return
	var rim: Color = finishes["Gunmetal"].emission
	check(rim == Alien.FLIGHT_RIMS[kind], kind + " uses its flight rim on the gunmetal")
	if kind in ["Skirmisher", "Raider"]:
		check(rim.g > 0.85 and rim.b > rim.r and (rim.g > rim.b) == (kind == "Skirmisher"),
			kind + " keeps its distinct cool silhouette over the quarry")
	elif kind == "Heavy":
		check(rim.b > rim.r and rim.r > rim.g, "Heavy keeps violet shoulders in shadow")
	else:
		check(rim.r > rim.g and (rim.g > 0.5 if kind == "Scout" else rim.g < 0.35),
			kind + " carries its amber or red paint to the wing edges")
	check(finishes["Graphite armor"].emission.get_luminance() > finishes["Dark mechanical structure"].emission.get_luminance(),
		kind + " keeps the hooks darker than the wing")
	var body := alien.transform
	for distance in [110.0, 125.0, 145.0, 85.0, 30.0]:
		camera.position = alien.global_position + Vector3.FORWARD * distance
		alien._process(0.0)
		if kind == "Skirmisher":
			check(alien.transform == body, "The wing presentation leaves the Skirmisher's aim and collision alone")
			var pitch := alien.model.rotation.x
			if distance >= 110.0:
				var bounds := part.get_aabb()
				check(pitch < 0.0 and (alien.model.transform * bounds).size.y > bounds.size.y * 2.0,
					"The distant Skirmisher shows its upper wings head-on")
			elif distance == 85.0:
				check(pitch < 0.0 and pitch > deg_to_rad(-10.0), "Skirmisher levels out during the approach")
			else:
				check(alien.model.basis.is_equal_approx(Basis.IDENTITY), "Close Skirmisher restores its original pose")
		for finish: BaseMaterial3D in finishes.values():
			var energy := finish.emission_energy_multiplier
			if distance >= 110.0:
				check(energy >= 0.6 and energy <= 1.0, kind + " uses bounded combat fill")
			elif distance == 85.0:
				check(energy > 0.0 and energy < 0.6, kind + " fades the fill on approach")
			else:
				check(is_zero_approx(energy), kind + " restores close-up shading")


func check_finish(kind: String, mesh: ArrayMesh) -> void:
	var light_hull := kind in ["Scout", "Sentinel"]
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var diffuse_graphite := false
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
			# Vashar armor keeps a low lift so near-black crystal contrasts with its violet seams.
			var minimum_lift := 2.0 if kind in ["Scout", "Sentinel", "Heavy"] else (0.1 if kind in GalaxyGates.arena_kinds() else 0.3)
			if light_hull:
				minimum_lift = 2.0 if compatibility else 3.5
				check(material.emission_energy_multiplier <= (2.5 if compatibility else 4.5),
					kind + " limits plate brightness to preserve paint detail")
			check(material.emission_enabled and material.emission == Color.WHITE
				and material.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY
				and material.emission_energy_multiplier >= minimum_lift
				and material.emission_texture == material.albedo_texture,
				kind + " textured armor remains visible without direct light or bloom")
		elif light_hull and material.resource_name == "Graphite armor":
			diffuse_graphite = material.metallic < 0.6 and not material.emission_enabled
		elif material.resource_name.ends_with("sensor emission") and material.emission_enabled:
			luminous = true
			if light_hull:
				check(material.emission_energy_multiplier >= (2.0 if compatibility else 3.5)
					and material.emission.r > material.emission.g and material.emission.g > material.emission.b,
					kind + " keeps warm, bright optics and exhausts")
			for vertex in vertices:
				forward_optics = forward_optics or vertex.z < bounds.position.z + .04
				rear_exhaust = rear_exhaust or vertex.z > bounds.end.z - bounds.size.length() * .08
	if light_hull:
		check(diffuse_graphite, kind + " graphite catches diffuse light without glowing")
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
	var ports: Array = Alien.NOZZLES[kind]["ports"]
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
