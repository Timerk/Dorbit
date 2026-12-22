class_name AlienDrive
extends MultiMeshInstance3D
## Client-only engine plumes for one alien: a single draw for all its nozzles. Aliens of
## a type share the mesh and nozzle layout, and every alien shares one material. AlienMotion
## supplies the thrust, so replicated aliens need no extra network state.
##
## To give an alien drives, add a line to NOZZLES:
##   "color"  gas colour, normally that of the type's own emitters
##   "reach"  jet length at full thrust, in nozzle radii (about 9 heavy to 18 fast)
##   "ports"  one [x, y, z, radius] per nozzle in the GLB's own units, before
##            Alien.VISUAL_SCALE. -Z is the nose, so z is the aft rim of the cowl.
##   "slot"   optional height of the opening relative to its width, for flat nozzles
## `python tools/list_alien_nozzles.py <kind>` prints the rear emitters of a GLB.
## Types without an entry simply have no plumes.

const PLUME_SHADER := preload("res://shaders/alien_plume.gdshader")
const NOZZLES := {
	"Scout": {"color": Color("ff9a2e"), "reach": 17.0, "ports": [[0.472, 0.16, 2.2, 0.2], [-0.472, 0.16, 2.2, 0.2]]},
	"Sentinel": {"color": Color("ff3a22"), "reach": 14.0, "slot": 1.7, "ports": [[0.989, -0.002, 2.87, 0.2], [-0.989, -0.002, 2.87, 0.2]]},
	"Heavy": {"color": Color("9a4dff"), "reach": 10.0, "ports": [[1.813, 0.447, 4.26, 0.36], [-1.813, 0.447, 4.26, 0.36]]},
	"Skirmisher": {"color": Color("4dffb0"), "reach": 18.0, "ports": [[0.528, -0.049, 3.62, 0.21], [-0.528, -0.049, 3.62, 0.21]]},
	"Raider": {"color": Color("2ee6ff"), "reach": 12.0, "ports": [[1.994, -0.038, 3.95, 0.38], [-1.994, -0.038, 3.95, 0.38]]},
	"Marauder": {"color": Color("ffb02e"), "reach": 14.0, "ports": [[0.656, -0.547, 4.8, 0.28], [-0.656, -0.547, 4.8, 0.28], [0.0, 0.461, 4.8, 0.28]]},
	"Warden": {"color": Color("ff6a26"), "reach": 9.0, "ports": [[1.372, -0.154, 4.52, 0.55], [-1.372, -0.154, 4.52, 0.55]]},
	"Ravager": {"color": Color("8b4dff"), "reach": 13.0, "ports": [[1.273, 0.099, 5.95, 0.42], [-1.273, 0.099, 5.95, 0.42], [0.0, -0.57, 5.99, 0.23]]},
	"Overlord": {"color": Color("ff45c4"), "reach": 9.0, "ports": [[2.393, -1.338, 6.2, 0.52], [-2.393, -1.338, 6.2, 0.52], [2.393, 0.697, 6.2, 0.52], [-2.393, 0.697, 6.2, 0.52]]},
	# Last Light's machines burn at the fixed stern lens of the seed chamber. The engine
	# pods on their cutters turn with the arms, where this fixed layout cannot follow.
	"Needle": {"color": Color("ff8c24"), "reach": 14.0, "ports": [[0.0, 0.0, 2.59, 0.392]]},
	"Grafter": {"color": Color("ff8c24"), "reach": 9.0, "ports": [[0.0, -0.413, 2.53, 0.445]]},
	"Custodian": {"color": Color("ff8c24"), "reach": 8.0, "ports": [[0.102, 0.087, 2.11, 0.348]]},
	"Shardling": {"color": Color("a65cff"), "reach": 18.0, "ports": [[0.0, -0.788, 2.75, 0.18]]},
	"Spireguard": {"color": Color("a65cff"), "reach": 16.0, "ports": [[0.0, 0.0, 3.05, 0.2]]},
	"Mothership": {"color": Color("ff3d86"), "reach": 7.0, "ports": [[1.361, -0.508, 3.83, 0.3], [0.0, -0.508, 3.83, 0.3], [-1.361, -0.508, 3.83, 0.3]]},
	"Husk": {"color": Color("ff7a1f"), "reach": 13.0, "ports": [[0.685, -0.18, 3.79, 0.33], [-0.685, -0.18, 3.79, 0.33]]},
	"Bulwark": {"color": Color("ff6a1a"), "reach": 8.0, "ports": [[2.113, -0.185, 4.62, 0.55], [-2.113, -0.185, 4.62, 0.55], [0.0, -0.172, 4.62, 0.44]]},
	"Siegebreaker": {"color": Color("ff7a24"), "reach": 6.0, "ports": [[2.094, -0.219, 4.6, 0.45], [-2.094, -0.219, 4.6, 0.45], [0.0, -0.253, 4.53, 0.34]]},
	"Wisp": {"color": Color("3ee6ff"), "reach": 18.0, "ports": [[0.0, 0.0, 3.8619, 0.5435]]},
	"Veilcaster": {"color": Color("3ee6ff"), "reach": 11.0, "ports": [[0.0, 0.1008, 1.9652, 0.4888]]},
	"Ascendant": {"color": Color("3ee6ff"), "reach": 9.0, "ports": [[0.0, 0.2171, 0.9314, 0.3607], [0.0, -0.8824, 0.9314, 0.3607]]},
}
const MAX_LIT_PORTS := 4 # Size of `ports` in alien_hull.gdshader.

static var _layouts: Dictionary[String, MultiMesh] = {}
static var _surface: ShaderMaterial
static var _jet: ArrayMesh
var _hulls: Array[MeshInstance3D] = []


## Adds the drives of `kind` to its model, or returns null when it has none.
static func attach(model: Node3D, kind: String) -> AlienDrive:
	if not NOZZLES.has(kind):
		return null
	var drive := AlienDrive.new()
	drive.name = "Drive"
	drive.multimesh = layout(kind)
	if _surface == null:
		_surface = ShaderMaterial.new()
		_surface.shader = PLUME_SHADER
	drive.material_override = _surface
	drive.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drive.set_instance_shader_parameter("gas", NOZZLES[kind]["color"])
	drive.set_instance_shader_parameter("reach", NOZZLES[kind]["reach"])
	drive._hulls.assign(model.find_children("*", "MeshInstance3D", true, false))
	model.add_child(drive)
	drive.present(AlienMotion.IDLE, Vector2.ZERO)
	return drive


## `throttle` is 0..1; `bend` is the sideways drift of the plume's tail in jet lengths.
func present(throttle: float, bend: Vector2) -> void:
	set_instance_shader_parameter("throttle", throttle)
	set_instance_shader_parameter("bend", bend)
	for hull in _hulls:
		hull.set_instance_shader_parameter("thrust", throttle)


## Gives a hull surface the nozzles whose light washes over it.
static func light_hull(surface: ShaderMaterial, kind: String) -> void:
	if not NOZZLES.has(kind):
		return
	var ports: Array[Vector4] = []
	for port: Array in NOZZLES[kind]["ports"].slice(0, MAX_LIT_PORTS):
		ports.append(Vector4(port[0], port[1], port[2], port[3]))
	surface.set_shader_parameter("port_count", ports.size())
	ports.resize(MAX_LIT_PORTS)
	surface.set_shader_parameter("ports", ports)
	surface.set_shader_parameter("drive_tint", NOZZLES[kind]["color"])


static func layout(kind: String) -> MultiMesh:
	if _layouts.has(kind):
		return _layouts[kind]
	var data: Dictionary = NOZZLES[kind]
	var nozzles := MultiMesh.new()
	nozzles.transform_format = MultiMesh.TRANSFORM_3D
	nozzles.use_custom_data = true
	if _jet == null:
		_jet = plume_mesh()
	nozzles.mesh = _jet
	nozzles.instance_count = data["ports"].size()
	var bounds := AABB()
	for index in nozzles.instance_count:
		var port: Array = data["ports"][index]
		var place := Vector3(port[0], port[1], port[2])
		var radius: float = port[3]
		nozzles.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * radius), place))
		nozzles.set_instance_custom_data(index, Color(index * 0.37 + 0.1, data.get("slot", 1.0), 0.0, 0.0))
		# The shader moves every vertex, so state what the jet can cover.
		var reach := radius * (float(data["reach"]) + 1.0)
		var cover := AABB(place, Vector3.ZERO).grow(radius * 3.0).expand(place + Vector3(reach * 0.4, reach * 0.4, reach)).expand(place + Vector3(-reach * 0.4, -reach * 0.4, reach))
		bounds = cover if index == 0 else bounds.merge(cover)
	nozzles.custom_aabb = bounds
	_layouts[kind] = nozzles
	return nozzles


## A strip along the jet and a quad over the throat; see alien_plume.gdshader.
static func plume_mesh() -> ArrayMesh:
	const STEPS := 12
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var parts := PackedVector2Array()
	var indices := PackedInt32Array()
	for step in STEPS + 1:
		for side: float in [-1.0, 1.0]:
			points.append(Vector3(side, 0.0, step))
			uvs.append(Vector2(float(step) / STEPS, side))
			parts.append(Vector2(0.0, 0.0))
		if step < STEPS:
			var first := step * 2
			indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])
	var quad := points.size()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		points.append(Vector3(corner.x, corner.y, 0.0))
		uvs.append(corner)
		parts.append(Vector2(1.0, 0.0))
	indices.append_array([quad, quad + 1, quad + 2, quad + 1, quad + 3, quad + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = parts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
