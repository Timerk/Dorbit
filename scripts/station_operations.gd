class_name StationOperations
extends MultiMeshInstance3D
## Moving hardware in Outpost 01's local space.

const RANGE := 360.0
const ENAMEL := Color("ff921f")
const PEARL := Color("e2e5df")
const STEEL := Color("73849a")
const GRAPHITE := Color("192337")
const WORK := Color("ffcb79")
const CLEAR := Color("38eaff")
const FREIGHT := -1.0 # Shader finish for the corrugated container.
const TRANSFER := -2.0 # Container under the bay work lamps.
const BEZEL := -3.0 # Lens and housing in one instance.
const GUIDE := -4.0 # Recessed rail with a polished running surface.
const CRADLE := -5.0 # Receiving plate with paired guideways.
const ROLLERS := -6.0 # Conveyor surface on the shelf and lift.
const DOCK_X := -11.0
const LIFT_X := -0.88
const LIFT_LOW := 48.0
const LIFT_HIGH := 107.0
const HOIST_PERIOD := 20.0
const FEED_FRONT := 10.1
const FEED_BACK := -7.6
const CROSS_LEFT := -9.65
const CROSS_RIGHT := -3.65
const SLED_IN := 53.0
const SLED_OUT := 68.5

var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var facade_end: int
var shelf: int
var lower_lamp: int
var upper_lamp: int
var lift: int
var clamp_jaw: int
var freight: int
var feeder: int
var cross_slide: int
var sled: int
var port: int
var starboard: int
var shoes: int
var lenses: int
var clock := 0.0
var launching := false


func _ready() -> void:
	name = "StationOperations"
	process_priority = 11 # Read the active departure shot after it advances.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = RANGE
	visibility_range_end_margin = 20.0
	# Static parts precede the moving ranges and temporary launch lenses.
	for face in 4:
		habitat_face(face)
	facade_end = parts.size()
	# The larger starboard pod runs on a second rail out over the tank.
	for x in [-21.06, -22.18, 21.06]:
		block(Vector3(x, 14, 9.71), Vector3(0.18, 14.8, 0.18), STEEL)
	block(Vector3(23.88, 14, 9.47), Vector3(0.22, 14.8, 1.24), STEEL)
	# Bridge the outboard row of recessed sockets on the +X cooling arm.
	for z in [2.26, 4.24]:
		block(Vector3(60.75, -24.24, z), Vector3(19.2, 1.56, 0.26), STEEL)
	# Flush rails meet at the port corner, below the gallery and the three
	# side lamps. Leave the illuminated parcel on the shutter unobstructed.
	for y in [20.68, 28.96]:
		block(Vector3(-12.93, y, 1.45), Vector3(0.26, 0.68, 24.0), STEEL, GUIDE)
		block(Vector3(-6.85, y, -10.91), Vector3(11.62, 0.68, 0.24), STEEL, GUIDE)
	freight_hoist()
	transfer_carriers()
	radiator_sled()
	port = parts.size()
	crawler(-1.0)
	starboard = parts.size()
	crawler(1.0)
	shoes = parts.size()
	for side in [-1.0, 1.0]:
		launch_shoe(side * 4.68)
	lenses = parts.size()
	# Temporary bright inserts on the existing deck and wall diffusers.
	for z in [3.5, 8.4, 12.5]:
		for side in [-1.0, 1.0]:
			block(Vector3(side * 7.2, -8.855, z), Vector3(0.39, 0.024, 2.37), ENAMEL, 3.0)
	for z in [6.4, 10.0]:
		for side in [-1.0, 1.0]:
			block(Vector3(side * 12.76, -1, z), Vector3(0.032, 0.48, 2.94), ENAMEL, 3.0)

	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = BoxMesh.new()
	batch.instance_count = parts.size()
	# The fixed rails and facade enclose the strokes. Include the bay too.
	var bounds := AABB(Vector3(-23, -9, -1), Vector3(48, 31, 16))
	for i in lift:
		bounds = bounds.merge(parts[i] * batch.mesh.get_aabb())
	batch.custom_aabb = bounds.grow(0.01)
	for i in parts.size():
		batch.set_instance_transform(i, parts[i])
		batch.set_instance_custom_data(i, finishes[i])
	multimesh = batch
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/station_operations.gdshader")
	material_override = paint
	move_hardware()
	departure(-1.0)


func block(center: Vector3, size: Vector3, paint: Color, glow := 0.0, angle := 0.0) -> void:
	parts.append(Transform3D(Basis.from_scale(size).rotated(Vector3.BACK, angle), center))
	finishes.append(Color(paint, glow))


func habitat_face(face: int) -> void:
	# drum_facade() uses shorter spans on the flanks. Leave the corner
	# facets and the central identification stencil on the original mesh.
	var wide := face % 2 == 0
	var span := 57.0 if wide else 34.0
	var radius := 31.0 if wide else 46.0
	var frame := Basis(Vector3.UP, face * PI / 2.0)
	var wall := Transform3D(frame, Vector3(0, 0, -4) + frame.z * radius)
	var first := parts.size()

	# Keep a cobalt border around the dark plenum and its projecting blades.
	var inlet := Vector3(-span * 0.34, 147.1, 0)
	var width := span * 0.12
	block(inlet + Vector3.BACK * 0.09, Vector3(width, 3.42, 0.24), GRAPHITE)
	for y in [-0.86, 0.86]:
		block(inlet + Vector3(0, y, 0.36), Vector3(width - 0.48, 0.62, 0.38), STEEL)

	# A smaller fin bank with a protective cap opposite the inlet.
	var outlet := Vector3(span * 0.29, 147.6, 0)
	block(outlet + Vector3.BACK * 0.1, Vector3(4.2, 2.86, 0.28), GRAPHITE)
	for x in [-1.02, 1.02]:
		block(outlet + Vector3(x, 0, 0.39), Vector3(0.78, 2.56, 0.42), STEEL)
	block(outlet + Vector3(0, 1.36, 0.32), Vector3(4.42, 0.24, 0.72), PEARL)

	# Alternate honey and amber markers over the occupied decks. Keep the
	# original dark rim over each quad without a second box for its lens.
	for side in [-1.0, 1.0]:
		var marker := Vector3(side * span * 0.42, 144.3, 0)
		var tint := WORK if (side > 0) == wide else ENAMEL
		block(marker + Vector3.BACK * 0.19, Vector3(2.12, 1.34, 0.46), tint, BEZEL)

	for i in range(first, parts.size()):
		parts[i] = wall * parts[i]


func freight_hoist() -> void:
	# The shelf and the carriage meet at x=-4.24. Both support the same
	# container as it crosses the joint, leaving the bay mouth clear.
	for side in [-1.0, 1.0]:
		block(Vector3(LIFT_X + side * 2.55, 78.5, 15.72), Vector3(0.56, 70, 0.92), STEEL)
	shelf = parts.size()
	block(Vector3(-9.24, 43.38, 17.38), Vector3(10, 0.84, 4.22), GRAPHITE, ROLLERS)
	block(Vector3(-9.24, 54.0, 17.3), Vector3(10, 0.66, 4.08), STEEL, GUIDE)
	block(Vector3(-14.11, 48.72, 17.24), Vector3(0.46, 9.84, 3.94), PEARL)
	block(Vector3(LIFT_X, 113.53, 17.22), Vector3(6.7, 1.32, 3.92), GRAPHITE)
	lower_lamp = parts.size()
	block(Vector3(-9.24, 54.0, 19.37), Vector3(9.92, 0.64, 0.1), ENAMEL, BEZEL)
	upper_lamp = parts.size()
	block(Vector3(LIFT_X, 113.53, 19.24), Vector3(5.3, 0.82, 0.14), ENAMEL, BEZEL)

	lift = parts.size()
	block(Vector3(LIFT_X, 0.19, 16.28), Vector3(6.68, 10.36, 0.28), GRAPHITE, CRADLE)
	block(Vector3(LIFT_X, -4.62, 17.83), Vector3(6.72, 0.84, 3.32), STEEL, ROLLERS)
	block(Vector3(LIFT_X, -4.62, 19.53), Vector3(5.76, 0.68, 0.12), WORK, BEZEL)
	clamp_jaw = parts.size()
	block(Vector3(LIFT_X, 4.52, 17.82), Vector3(6.65, 0.64, 3.32), PEARL)
	for side in [-1.0, 1.0]:
		block(Vector3(LIFT_X + side * 2.22, 4.52, 19.52), Vector3(1.86, 0.6, 0.13), WORK, BEZEL)

	freight = parts.size()
	block(Vector3(0, 0, 17.93), Vector3(5.24, 7.72, 2.84), ENAMEL, FREIGHT)
	for side in [-1.0, 1.0]:
		for z in [16.66, 19.24]:
			block(Vector3(side * 2.53, 0, z), Vector3(0.42, 7.8, 0.46), GRAPHITE)
		block(Vector3(0, side * 4.02, 17.93), Vector3(5.6, 0.36, 3.0), STEEL)
	block(Vector3(0, -3.1, 19.38), Vector3(4.44, 0.54, 0.12), WORK, BEZEL)


func transfer_carriers() -> void:
	# Only the door and locking shoe project out of each cargo recess.
	# Clear the side sill at x=-12.815 and the rear lifting eyes at z=-10.81.
	feeder = parts.size()
	block(Vector3(-12.775, 25.22, 0), Vector3(4.32, 7.92, 0.07), ENAMEL, TRANSFER)
	block(Vector3(-12.78, 20.81, 0), Vector3(5.04, 0.92, 0.11), WORK, BEZEL)
	for i in range(feeder, parts.size()):
		parts[i].basis = parts[i].basis.rotated(Vector3.UP, PI * 0.5)
	cross_slide = parts.size()
	block(Vector3(0, 25.22, -10.765), Vector3(4.32, 7.92, 0.07), Color("cad7df"), TRANSFER)
	block(Vector3(0, 20.81, -10.77), Vector3(5.04, 0.92, 0.09), WORK, BEZEL)


func radiator_sled() -> void:
	sled = parts.size()
	var center := Vector3(0, -23.44, 3.25)
	block(center, Vector3(3.52, 0.19, 2.64), GRAPHITE)
	block(center + Vector3.UP * 0.11, Vector3(2.64, 0.15, 2.32), PEARL)
	for end in [-1.0, 1.0]:
		block(center + Vector3(end * 1.51, 0.12, 0), Vector3(0.32, 0.11, 2.35), ENAMEL, 2.6)
	block(center + Vector3.UP * 0.18, Vector3(1.58, 0.04, 2.14), GRAPHITE)
	block(center + Vector3.UP * 0.2, Vector3(0.56, 0.03, 1.69), CLEAR, 2.5)


func crawler(side: float) -> void:
	# Leave the port inspection hatch exposed. On starboard the hatch is
	# below the track, so the carrier can span the whole ladder and jacket.
	var wide := side > 0
	var center := Vector3(22.32 if wide else -21.34, 0, 9.88)
	var width := 3.96 if wide else 2.06
	block(center - Vector3.BACK * 0.04, Vector3(width, 2.96, 0.32), GRAPHITE)
	block(center + Vector3.BACK * 0.16, Vector3(width - 0.33, 2.22, 0.24), ENAMEL)
	for end in [-1.0, 1.0]:
		block(center + Vector3(end * (width * 0.5 - 0.13), 0, 0.16), Vector3(0.23, 1.66, 0.28), PEARL)
		block(center + Vector3(0, end * 1.26, 0.16), Vector3(width - 0.23, 0.33, 0.27), STEEL)
		block(center + Vector3(0, end * 1.26, 0.32), Vector3(width - 0.8, 0.19, 0.1), WORK, 3.6)
	if wide:
		# Offset cab and vertical grilles on the larger tank tender.
		block(center + Vector3(-0.67, 0, 0.29), Vector3(1.58, 1.75, 0.12), GRAPHITE)
		block(center + Vector3(-0.67, 0.37, 0.36), Vector3(1.26, 0.45, 0.06), CLEAR, 2.4)
		for x in [0.46, 0.88, 1.30]:
			block(center + Vector3(x, 0, 0.3), Vector3(0.21, 1.29, 0.08), GRAPHITE, 0.0, -0.18)
	else:
		block(center + Vector3(0, 0.35, 0.29), Vector3(1.31, 0.69, 0.12), GRAPHITE)
		block(center + Vector3(0, 0.4, 0.36), Vector3(1.01, 0.31, 0.06), CLEAR, 2.4)
		for x in [-0.46, 0.0, 0.46]:
			block(center + Vector3(x, -0.57, 0.3), Vector3(0.22, 0.71, 0.08), GRAPHITE, 0.0, -0.48)


func launch_shoe(x: float) -> void:
	var base := Vector3(x, -8.842, 0)
	block(base, Vector3(0.85, 0.12, 2.48), GRAPHITE)
	block(base + Vector3.UP * 0.08, Vector3(0.61, 0.09, 2.24), STEEL)
	for end in [-1.0, 1.0]:
		block(base + Vector3(0, 0.11, end * 0.88), Vector3(0.72, 0.08, 0.43), ENAMEL)
		block(base + Vector3(0, 0.15, end * 0.55), Vector3(0.57, 0.06, 0.17), WORK, 3.0)
	block(base + Vector3.UP * 0.13, Vector3(0.35, 0.05, 0.73), GRAPHITE)


func _process(delta: float) -> void:
	var view := get_viewport()
	var camera := view.get_camera_3d()
	if not is_visible_in_tree() or view.disable_3d or camera == null \
			or camera.global_position.distance_squared_to(global_position) > RANGE * RANGE:
		return
	if not MenuMotion.reduced:
		clock = fmod(clock + delta, HOIST_PERIOD)
		move_hardware()
	if camera is BayDeparture and not MenuMotion.reduced:
		departure(camera.elapsed)
	elif launching:
		departure(-1.0)


func move_hardware() -> void:
	var load_offset := freight_offset(clock)
	var jaw := jaw_lift(clock)
	place(lift, clamp_jaw, Vector3.UP * load_offset.y)
	place(clamp_jaw, freight, Vector3.UP * (load_offset.y + jaw))
	place(freight, feeder, load_offset)
	var signal_tint := CLEAR.lerp(WORK, smoothstep(0.0, 0.2, jaw))
	for i in range(clamp_jaw + 1, freight):
		multimesh.set_instance_custom_data(i, Color(signal_tint, BEZEL))
	var lower := smoothstep(0.0, 0.8, load_offset.y - LIFT_LOW)
	var upper := smoothstep(0.0, 0.8, LIFT_HIGH - load_offset.y)
	multimesh.set_instance_custom_data(lower_lamp, Color(CLEAR.lerp(ENAMEL, lower), BEZEL))
	multimesh.set_instance_custom_data(upper_lamp, Color(CLEAR.lerp(ENAMEL, upper), BEZEL))
	var transfer := transfer_position(clock)
	place_carrier(feeder, cross_slide, Vector3.BACK * transfer.y, transfer.y - FEED_BACK)
	place_carrier(cross_slide, sled, Vector3.RIGHT * transfer.x, CROSS_RIGHT - transfer.x)
	place(sled, port, Vector3.RIGHT * sled_position(clock + 1.25))
	# Coast to a stop for inspection before reversing. Stagger the cycles so
	# one unit is always moving while the other works at a landing.
	place(port, starboard, Vector3.UP * inspection_height(clock + 2.5))
	place(starboard, shoes, Vector3.UP * inspection_height(clock))


func place(first: int, end: int, offset: Vector3) -> void:
	for i in range(first, end):
		multimesh.set_instance_transform(i, parts[i].translated(offset))


func place_carrier(first: int, end: int, offset: Vector3, remaining: float) -> void:
	place(first, end, offset)
	var lamp := CLEAR.lerp(WORK, smoothstep(0.0, 0.24, remaining))
	multimesh.set_instance_custom_data(end - 1, Color(lamp, BEZEL))


static func inspection_height(seconds: float) -> float:
	var phase := fmod(seconds, 10.0)
	var travel := smoothstep(0.45, 4.55, minf(phase, 10.0 - phase))
	return lerpf(8.4, 19.6, travel)


static func hoist_phase(seconds: float) -> float:
	var phase := fmod(seconds + 4.0, HOIST_PERIOD)
	return minf(phase, HOIST_PERIOD - phase)


static func transfer_position(seconds: float) -> Vector2:
	# Stage the next load as the hoist descends. The long feed starts
	# first, then the short traverse clears the corner for its arrival.
	var t := HOIST_PERIOD * 0.5 - hoist_phase(seconds)
	var z := lerpf(FEED_FRONT, FEED_BACK, smoothstep(0.6, 8.0, t))
	var x := lerpf(CROSS_LEFT, CROSS_RIGHT, smoothstep(3.2, 9.25, t))
	return Vector2(x, z)


static func lift_height(seconds: float) -> float:
	# One second of acceleration and braking around a constant-speed haul.
	var t := clampf(hoist_phase(seconds) - 3.25, 0.0, 5.75)
	var distance := t - 0.5
	if t < 1.0:
		distance = t * t * 0.5
	elif t > 4.75:
		distance = 4.75 - (5.75 - t) * (5.75 - t) * 0.5
	return lerpf(LIFT_LOW, LIFT_HIGH, distance / 4.75)


static func freight_offset(seconds: float) -> Vector3:
	var slide := smoothstep(0.4, 2.6, hoist_phase(seconds))
	return Vector3(lerpf(DOCK_X, LIFT_X, slide), lift_height(seconds), 0)


static func jaw_lift(seconds: float) -> float:
	return 0.74 * (1.0 - smoothstep(2.65, 3.15, hoist_phase(seconds)))


static func sled_position(seconds: float) -> float:
	var phase := fmod(seconds, 10.0)
	return lerpf(SLED_IN, SLED_OUT, smoothstep(0.25, 4.75, minf(phase, 10.0 - phase)))


static func shoe_position(seconds: float) -> float:
	var stroke := smoothstep(0.12, 0.95, seconds) * (1.0 - smoothstep(BayDeparture.CUT, 3.1, seconds))
	return lerpf(1.2, 12.3, stroke)


static func signal_color(seconds: float, z: float) -> Color:
	var release := 0.19 + z * 0.059
	return ENAMEL.lerp(CLEAR, smoothstep(release, release + 0.14, seconds))


func departure(seconds: float) -> void:
	# The rail shoes run ahead of the lifting hull and recover after the cut.
	# Only expose the sequencer during spool, preserving the GLB lenses at rest.
	launching = seconds >= 0.0
	place(shoes, lenses, Vector3.BACK * shoe_position(seconds))
	var lit := launching and seconds < BayDeparture.CUT
	multimesh.visible_instance_count = parts.size() if lit else lenses
	if lit:
		for i in range(lenses, parts.size()):
			var color := signal_color(seconds, parts[i].origin.z)
			multimesh.set_instance_custom_data(i, Color(color, 3.0))
