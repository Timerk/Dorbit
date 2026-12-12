@tool
extends EditorScenePostImport
## The Blender export marks the parts retained at medium and far distance in RGB.
## Build Godot LOD index buffers against the full mesh's positions and baked UVs.

const MID_DETAIL := 0.43
const FAR_DETAIL := 0.88


func _post_import(scene: Node) -> Object:
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var source := part.mesh as ArrayMesh
		var result := ArrayMesh.new()
		result.resource_name = source.resource_name
		for surface in source.get_surface_count():
			var arrays := source.surface_get_arrays(surface)
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var mid := PackedInt32Array()
			var far := PackedInt32Array()
			for triangle in range(0, indices.size(), 3):
				var color := colors[indices[triangle]]
				if color.r > 0.98:
					for vertex in range(triangle, triangle + 3):
						mid.append(indices[vertex])
				if color.g > 0.98:
					for vertex in range(triangle, triangle + 3):
						far.append(indices[vertex])
			arrays[Mesh.ARRAY_COLOR] = null
			var lods := {}
			if not mid.is_empty() and mid.size() < indices.size():
				lods[MID_DETAIL] = mid
			if not far.is_empty() and far.size() < mid.size():
				lods[FAR_DETAIL] = far
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [],
				lods, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			var material := source.surface_get_material(surface) as BaseMaterial3D
			material.vertex_color_use_as_albedo = false
			result.surface_set_material(surface, material)
		part.mesh = result
	return scene
