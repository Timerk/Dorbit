@tool
extends EditorScenePostImport
## Share the atlas across all surfaces and restore the coated paint layer.


func _post_import(scene: Node) -> Object:
	print("Ship import: share finish atlases and enable paint clearcoat")
	var shared: Dictionary[int, Texture2D] = {}
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface) as BaseMaterial3D
			for channel in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC]:
				if channel == BaseMaterial3D.TEXTURE_METALLIC:
					material.set_texture(channel, shared[BaseMaterial3D.TEXTURE_ROUGHNESS])
				elif shared.has(channel):
					material.set_texture(channel, shared[channel])
				else:
					shared[channel] = material.get_texture(channel)
			if material.ao_enabled:
				material.set_texture(BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION, shared[BaseMaterial3D.TEXTURE_ROUGHNESS])
			if material.emission_texture != null:
				# Cockpit instruments and drive throats use the same color atlas.
				material.emission_texture = shared[BaseMaterial3D.TEXTURE_ALBEDO]
			if material.resource_name in ["Blue grey armor", "Muted green grey armor", "Cobalt enamel", "Aegis green enamel", "Defcom green enamel", "Phoenix red enamel"]:
				material.clearcoat_enabled = true
				material.clearcoat = .10
				material.clearcoat_roughness = .55
	return scene
