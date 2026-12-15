class_name BayService
extends MultiMeshInstance3D
## Temporary launch equipment in station coordinates. The departure camera
## owns the entire rig, including when sampling poses during hidden warmup.

const TAB_COUNT := 7
const BOOM_LENGTH := 2.85
const PIVOT := Vector3(5.72, -8.35, 0.25)
const DECK := -8.97
const SHOE_PARTS := 4
const RAM_PARTS := 5
const Berth := preload("res://scripts/ship_service_berth.gd")

var hull_size := 7.0
var footprint := MeshInstance3D.new()
var shade := ShaderMaterial.new()
var wash := OmniLight3D.new()
var reflection := MeshInstance3D.new()
var spill := ShaderMaterial.new()
var nozzle := Vector3.ZERO
var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var boom: int
var wrist: int
var lamp: int
var tabs: int
var pistons: int
var shoes: Array[Vector3] = []
var rams: MultiMeshInstance3D


func fit(hull: Node3D, model: String) -> void:
	# The same four contact points as in the fitting bay. The launch model
	# faces +Z, reversing the fore and aft positions in station space.
	var keel := INF
	for mesh: MeshInstance3D in hull.find_children("*", "MeshInstance3D", true, false):
		var local := hull.global_transform.affine_inverse() * mesh.global_transform
		var bounds := local * mesh.get_aabb()
		keel = minf(keel, bounds.position.y)
	for pad: Vector3 in Berth.SADDLES[ShipCatalog.canonical(model)]:
		shoes.append(Vector3(pad.x, keel + pad.y, BayDeparture.PAD.z - pad.z))
	for port: Array in ShipCatalog.info(model)["exhausts"]:
		if absf(port[0]) >= nozzle.x:
			nozzle = Vector3(absf(port[0]), port[1], port[2])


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
	pistons = parts.size()
	for pad in shoes:
		block(Vector3(0, .04, 0), Vector3(.46, .10, .78), StationOperations.STEEL, StationOperations.GUIDE)
		block(Vector3(0, -.13, 0), Vector3(.40, .12, .62), StationOperations.STEEL)
		block(Vector3(0, -.04, 0), Vector3(.38, .08, .56), StationOperations.GRAPHITE)
		block(Vector3(0, -.13, -.315), Vector3(.31, .07, .018), StationOperations.WORK, StationOperations.BEZEL)

	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = BoxMesh.new()
	multimesh.instance_count = 2 * parts.size()
	multimesh.custom_aabb = AABB(Vector3(-10, -12, -2), Vector3(20, 8, 17))
	for i in multimesh.instance_count:
		multimesh.set_instance_custom_data(i, finishes[i % parts.size()])
	if not shoes.is_empty():
		build_rams(paint)
	wash.omni_range = 8.5
	wash.omni_attenuation = 0.94
	wash.light_specular = 0.65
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

	# Stretched reflections on the worn metal under the two outboard jets.
	var deck := PlaneMesh.new()
	deck.size = Vector2(8, 10)
	reflection.mesh = deck
	reflection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spill.shader = preload("res://shaders/launch_reflection.gdshader")
	spill.render_priority = 1
	spill.set_shader_parameter("port_spacing", nozzle.x)
	reflection.material_override = spill
	add_child(reflection)


func block(center: Vector3, size: Vector3, color: Color, finish := 0.0) -> void:
	parts.append(Transform3D(Basis.from_scale(size), center))
	finishes.append(Color(color, finish))


func build_rams(paint: ShaderMaterial) -> void:
	# Foot, barrel, locking ring, polished rod and upper seal, in one draw.
	var sleeve := CylinderMesh.new()
	sleeve.height = 1.0
	sleeve.radial_segments = 12
	sleeve.rings = 0
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = sleeve
	batch.instance_count = 2 * shoes.size() * RAM_PARTS
	batch.custom_aabb = multimesh.custom_aabb
	var metals := [StationOperations.GRAPHITE, Color("49505a"), Color("d78232"),
		StationOperations.PEARL, StationOperations.GRAPHITE]
	for i in batch.instance_count:
		batch.set_instance_custom_data(i, Color(metals[i % RAM_PARTS], 0.0))
	rams = MultiMeshInstance3D.new()
	rams.multimesh = batch
	rams.material_override = paint
	rams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rams)


func sleeve_at(index: int, center: Vector3, diameter: float, height: float) -> void:
	var scale_axes := Basis.from_scale(Vector3(diameter, height, diameter))
	rams.multimesh.set_instance_transform(index, Transform3D(scale_axes, center))


static func arm_pose(side: float, seconds: float) -> Transform3D:
	var fold := smoothstep(0.08, 0.78, seconds)
	var lower := smoothstep(0.76, 1.12, seconds)
	var pivot := Vector3(side * PIVOT.x, PIVOT.y - lower * 1.18, PIVOT.z)
	return Transform3D(Basis(Vector3.BACK, side * lerpf(0.73, -PI / 2, fold)), pivot)


## Carry the keel up through the unlock, then collapse below the launch track.
static func support_height(seconds: float, pad: Vector3) -> float:
	var height := BayDeparture.lift_height(minf(seconds, 0.41)) + pad.y
	return lerpf(height, DECK - 0.36, smoothstep(0.41, 0.84, seconds))


func place_shoes(side: float, offset: int, seconds: float) -> void:
	for index in shoes.size():
		var pad := shoes[index]
		var top := support_height(seconds, pad)
		var base := minf(DECK, top - 0.36)
		var stroke := top - base - 0.18
		var first := pistons + index * SHOE_PARTS
		var foot := Vector3(pad.x * side, base, pad.z)
		var ram := (index + (shoes.size() if side > 0 else 0)) * RAM_PARTS
		sleeve_at(ram, foot + Vector3.UP * .12, .42, .15)
		sleeve_at(ram + 1, foot + Vector3.UP * stroke * .28, .31, stroke * .56)
		sleeve_at(ram + 2, foot + Vector3.UP * stroke * .56, .36, .10)
		sleeve_at(ram + 3, foot + Vector3.UP * stroke * .50, .18, stroke)
		sleeve_at(ram + 4, foot + Vector3.UP * (stroke - .04), .28, .10)
		for i in SHOE_PARTS:
			var piece := parts[first + i]
			piece.origin += foot
			if i > 0:
				piece.origin.y += top - base
			multimesh.set_instance_transform(offset + first + i, piece)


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
		place_shoes(side, offset, seconds)
		for i in range(tabs, pistons):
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

	# A brief surge as the rams let go. Follow the actual motor height so a
	# short pod and a long wing cast light at different points on the plate.
	var release := smoothstep(0.26, 0.47, seconds) * (1.0 - smoothstep(0.47, 0.79, seconds))
	var heat := 0.08 + 0.92 * spool + 0.48 * release
	var source := ship + Vector3(0, nozzle.y, -nozzle.z)
	var pass_by := smoothstep(4.0, 12.0, ship.z)
	wash.position = source + Vector3(-nozzle.x - 0.65, -0.75, -0.45)
	# Keep the bounce on the launch plate until the ship passes the sill.
	# The reflected streaks fade with nozzle height independently.
	wash.position.y = minf(wash.position.y, DECK + 1.65)
	wash.position = wash.position.lerp(Vector3(-3.4, -1.0, 13.0), pass_by)
	wash.light_color = ion.lerp(StationOperations.WORK, pass_by)
	wash.light_energy = heat * lerpf(6.7, 3.9, pass_by) * (1.0 - smoothstep(13.0, 19.0, ship.z))
	reflection.position = Vector3(source.x, DECK + 0.04, source.z - 0.9)
	spill.set_shader_parameter("ion", ion)
	spill.set_shader_parameter("heat", heat * (1.0 - smoothstep(2.0, 6.4, source.y - DECK)))
