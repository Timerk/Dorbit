class_name StationOperations
extends MultiMeshInstance3D
## Habitat and bay hardware in station space, matching tools/build_station.py.

const RANGE := 360.0
const ENAMEL := Color("ff921f")
const PEARL := Color("e2e5df")
const STEEL := Color("73849a")
const GRAPHITE := Color("192337")
const WORK := Color("ffcb79")
const CLEAR := Color("38eaff")

var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var facade_end: int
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
	# Keep the guide strips under the bogies even at coarser station LODs.
	for side in [-1.0, 1.0]:
		for x in [21.06, 22.18]:
			block(Vector3(side * x, 14, 9.71), Vector3(0.18, 14.8, 0.18), STEEL)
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
	var bounds := AABB(Vector3(-23, -9, -1), Vector3(46, 31, 16)) # Full bay travel
	for i in facade_end:
		bounds = bounds.merge(parts[i] * batch.mesh.get_aabb())
	batch.custom_aabb = bounds.grow(0.01)
	for i in parts.size():
		batch.set_instance_transform(i, parts[i])
		batch.set_instance_custom_data(i, finishes[i])
	multimesh = batch
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/station_operations.gdshader")
	material_override = paint
	move_crawlers()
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
	for y in [-1.14, -0.38, 0.38, 1.14]:
		block(inlet + Vector3(0, y, 0.36), Vector3(width - 0.48, 0.29, 0.38), STEEL)

	# A smaller fin bank with a protective cap opposite the inlet.
	var outlet := Vector3(span * 0.29, 147.6, 0)
	block(outlet + Vector3.BACK * 0.1, Vector3(4.2, 2.86, 0.28), GRAPHITE)
	for x in [-1.38, -0.46, 0.46, 1.38]:
		block(outlet + Vector3(x, 0, 0.39), Vector3(0.35, 2.56, 0.42), STEEL)
	block(outlet + Vector3(0, 1.36, 0.32), Vector3(4.42, 0.24, 0.72), PEARL)

	# Seat the bezels over the original amber quads, above the glazing.
	for side in [-1.0, 1.0]:
		var marker := Vector3(side * span * 0.42, 144.3, 0)
		block(marker + Vector3.BACK * 0.13, Vector3(2.12, 1.34, 0.34), GRAPHITE)
		for x in [-0.44, 0.44]:
			block(marker + Vector3(x, 0, 0.34), Vector3(0.69, 0.74, 0.16), ENAMEL, 2.4)

	for i in range(first, parts.size()):
		parts[i] = wall * parts[i]


func crawler(side: float) -> void:
	# Bogies straddle the two ladder stringers. Keep the inboard edge behind
	# the tank flange and the outboard edge clear of the round access hatch.
	var center := Vector3(side * 21.34, 0, 9.88)
	for x in [21.06, 22.18]:
		block(Vector3(side * x, 0, 9.82), Vector3(0.29, 2.96, 0.24), GRAPHITE)
	block(center, Vector3(2.06, 2.48, 0.23), GRAPHITE)
	block(center + Vector3(0, 0, 0.16), Vector3(1.73, 2.22, 0.19), ENAMEL)
	for end in [-1.0, 1.0]:
		block(center + Vector3(end * 0.9, 0, 0.16), Vector3(0.23, 1.66, 0.26), PEARL)
		block(center + Vector3(0, end * 1.26, 0.1), Vector3(1.83, 0.33, 0.27), STEEL)
		block(center + Vector3(0, end * 1.26, 0.27), Vector3(1.26, 0.19, 0.1), WORK, 3.6)
	block(center + Vector3(0, 0.35, 0.29), Vector3(1.31, 0.69, 0.12), GRAPHITE)
	block(center + Vector3(0, 0.4, 0.36), Vector3(1.01, 0.31, 0.06), CLEAR, 2.4)
	for x in [-0.46, 0.0, 0.46]:
		block(center + Vector3(x, -0.57, 0.27), Vector3(0.22, 0.71, 0.06), GRAPHITE, 0.0, -0.48)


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
		clock = fmod(clock + delta, 10.0)
		move_crawlers()
	if camera is BayDeparture and not MenuMotion.reduced:
		departure(camera.elapsed)
	elif launching:
		departure(-1.0)


func move_crawlers() -> void:
	# Coast to a stop for inspection before reversing. Stagger the cycles so
	# one unit is always moving while the other works at a landing.
	place(port, starboard, Vector3.UP * inspection_height(clock + 2.5))
	place(starboard, shoes, Vector3.UP * inspection_height(clock))


func place(first: int, end: int, offset: Vector3) -> void:
	for i in range(first, end):
		multimesh.set_instance_transform(i, parts[i].translated(offset))


static func inspection_height(seconds: float) -> float:
	var phase := fmod(seconds, 10.0)
	var travel := smoothstep(0.45, 4.55, minf(phase, 10.0 - phase))
	return lerpf(8.4, 19.6, travel)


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
