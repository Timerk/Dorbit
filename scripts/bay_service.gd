class_name BayService
extends MultiMeshInstance3D
## Temporary launch equipment in station coordinates. The departure camera
## owns the entire rig, including when sampling poses during hidden warmup.

const TAB_COUNT := 7
const BOOM_LENGTH := 2.85
const PIVOT := Vector3(5.72, -8.35, 0.25)

var hull_size := 7.0
var footprint := MeshInstance3D.new()
var shade := ShaderMaterial.new()
var wash := OmniLight3D.new()
var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var boom: int
var wrist: int
var lamp: int
var tabs: int


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/station_operations.gdshader")
	material_override = paint
	# Build one arm in joint space. Both sides share the same parts and draw.
	block(Vector3(0, -0.42, 0), Vector3(1.05, 0.41, 1.48), StationOperations.GRAPHITE)
	block(Vector3.ZERO, Vector3(0.82, 0.82, 1.05), StationOperations.STEEL, StationOperations.BEARING)
	boom = parts.size()
	block(Vector3(0, 1.4, 0), Vector3(0.42, 2.8, 0.58), StationOperations.COBALT)
	block(Vector3(0, 1.32, -0.3), Vector3(0.32, 1.96, 0.08), StationOperations.ENAMEL)
	for x in [-0.28, 0.28]:
		block(Vector3(x, 1.4, 0), Vector3(0.1, 2.46, 0.32), StationOperations.STEEL)
	for y in [0.56, 2.24]:
		block(Vector3(0, y, 0), Vector3(0.72, 0.19, 0.72), StationOperations.GRAPHITE)
	wrist = parts.size()
	block(Vector3.ZERO, Vector3(0.86, 0.64, 1.32), StationOperations.PEARL)
	block(Vector3(0, 0, -0.69), Vector3(0.8, 0.54, 0.09), StationOperations.GRAPHITE)
	block(Vector3(0, 0.33, 0), Vector3(0.54, 0.08, 0.96), StationOperations.STEEL, StationOperations.LOUVERS)
	lamp = parts.size()
	block(Vector3(0, 0, -0.75), Vector3(0.64, 0.24, 0.05), StationOperations.ENAMEL, StationOperations.BEZEL)
	tabs = parts.size()
	# Match flight_line's alignment tabs in the two lift rails.
	for i in TAB_COUNT:
		block(Vector3(4.68, -8.82, 1.52 + i * 2.03), Vector3(0.55, 0.025, 0.12), StationOperations.CLEAR, 2.0)

	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = BoxMesh.new()
	multimesh.instance_count = 2 * parts.size()
	multimesh.custom_aabb = AABB(Vector3(-10, -10.5, -1), Vector3(20, 6, 16))
	for i in multimesh.instance_count:
		multimesh.set_instance_custom_data(i, finishes[i % parts.size()])
	wash.omni_range = 7.5
	wash.omni_attenuation = 1.25
	wash.light_specular = 0.36
	wash.light_volumetric_fog_energy = 0.0
	add_child(wash)

	# Only the first few metres of the launch need the soft under-hull shadow.
	# Anchor it on the plate, below the raised rails, on both renderers.
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.28, 1.58) * hull_size
	footprint.mesh = plane
	footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.shader = preload("res://shaders/hangar_contact.gdshader")
	footprint.material_override = shade
	add_child(footprint)


func block(center: Vector3, size: Vector3, color: Color, finish := 0.0) -> void:
	parts.append(Transform3D(Basis.from_scale(size), center))
	finishes.append(Color(color, finish))


static func arm_pose(side: float, seconds: float) -> Transform3D:
	var fold := smoothstep(0.08, 0.78, seconds)
	var lower := smoothstep(0.76, 1.12, seconds)
	var pivot := Vector3(side * PIVOT.x, PIVOT.y - lower * 1.18, PIVOT.z)
	return Transform3D(Basis(Vector3.BACK, side * lerpf(0.73, -PI / 2, fold)), pivot)


func present(seconds: float, spool: float, ship: Vector3, ion: Color) -> void:
	var signal_color := StationOperations.ENAMEL.lerp(StationOperations.CLEAR, smoothstep(0.24, 0.45, seconds))
	var front := StationOperations.shoe_position(seconds) + 2.1
	for side: float in [-1.0, 1.0]:
		var offset := 0 if side < 0 else parts.size()
		# The heads stay level as the arms swing out, then sink into the deck.
		var arm := arm_pose(side, seconds)
		var base := Transform3D(Basis.IDENTITY, arm.origin)
		var head := Transform3D(Basis.IDENTITY, arm * (Vector3.UP * BOOM_LENGTH))
		for i in tabs:
			var joint := base if i < boom else (arm if i < wrist else head)
			multimesh.set_instance_transform(offset + i, joint * parts[i])
		multimesh.set_instance_custom_data(offset + lamp, Color(signal_color, StationOperations.BEZEL))
		for i in range(tabs, parts.size()):
			var tab := parts[i]
			tab.origin.x *= side
			# Raise only the leading pair above the existing rail inserts.
			tab.origin.y -= 0.25 * smoothstep(0.7, 1.85, absf(tab.origin.z - front))
			multimesh.set_instance_transform(offset + i, tab)

	var lift := smoothstep(BayDeparture.PAD.y, -3.2, ship.y)
	footprint.position = Vector3(ship.x, -8.94, ship.z)
	footprint.scale = Vector3.ONE * (1.0 + 0.24 * lift)
	shade.set_shader_parameter("strength", 0.86 * (1.0 - lift))
	footprint.visible = lift < 1.0

	# One shadowless bounce follows the exhaust across the deck, then grazes
	# the camera-facing flank as the hull passes the last work lamps.
	var pass_by := smoothstep(5.0, 12.0, ship.z)
	wash.position = Vector3(-3.4 * pass_by, lerpf(-7.66, -1.0, pass_by), minf(ship.z - 2.5, 13.0))
	wash.light_color = ion.lerp(StationOperations.WORK, pass_by)
	wash.light_energy = (0.32 + 3.6 * spool) * (1.0 - smoothstep(13.0, 19.0, ship.z))
