class_name StationOperations
extends MultiMeshInstance3D
## Moving hardware in Outpost 01's local space.

# Leave room for the visibility margin and the batch center above the bay
# so the service run is already visible on a 350 m inbound approach.
const RANGE := 400.0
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
const LOUVERS := -7.0
const BEARING := -8.0
const VANE := -9.0
const GLAZING := -10.0
const SPINDLE := -11.0
const CONTROL_ROOM := -12.0
const CREW_DECK := -13.0
const TRAM := -14.0
const SORTING_LINE := -15.0
const CANISTER := -16.0
const GANTRY_PICKUP := -19.5
const GANTRY_DROP := 4.0
const GANTRY_HIGH := 5.5
const GANTRY_LOW := -0.68
const PALLET_CENTER := GANTRY_LOW - 2.1
const COBALT := Color("24417b")
const DOCK_X := -11.0
const LIFT_X := -0.88
const LIFT_LOW := 48.0
const LIFT_HIGH := 107.0
const HOIST_PERIOD := 20.0
const PUMP_TURNS := [1]
const TRAM_IN := -22.6
const TRAM_OUT := -44.4
const FEED_FRONT := 10.1
const FEED_BACK := -7.6
const CROSS_LEFT := -9.65
const CROSS_RIGHT := -3.65
const SLED_IN := 53.0
const SLED_OUT := 68.5
const TENDER_X := -23.5
const TENDER_GAUGE := 2.98
const ARM_STOP := -11.2
const PIER_STOP := 29.4
const PIER_TIME := 3.5
const ARM_TIME := PIER_TIME + HOIST_PERIOD * 0.5
const UNLOAD := 5.4
const SHUTTLE_IN := 23.5
const SHUTTLE_OUT := 39.15

const FreightLighter := preload("res://scripts/freight_lighter.gd")

var lighter: FreightLighter
var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var facade_end: int
var wheels: Array[int] = []
var tram: int
var tram_end: int
var shelf: int
var lower_lamp: int
var upper_lamp: int
var lift: int
var clamp_jaw: int
var freight: int
var feeder: int
var cross_slide: int
var sled: int
var shuttle: int
var shuttle_load: int
var tender_track: int
var tender: int
var consignment: int
var starboard: int
var shoes: int
var lenses: int
var clock := 0.0
var lighter_clock := 0.0
var launching := false


func _ready() -> void:
	name = "StationOperations"
	process_priority = 11 # Read the active departure shot after it advances.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = RANGE
	visibility_range_end_margin = 20.0
	# Fixed mounts and their rotors precede the translating hardware.
	for face in 4:
		habitat_face(face)
	facade_end = parts.size()
	dispatch_tower()
	exchanger()
	crew_transit()
	# The larger starboard pod runs on a second rail out over the tank.
	block(Vector3(21.06, 14, 9.71), Vector3(0.18, 14.8, 0.18), STEEL)
	block(Vector3(23.88, 14, 9.47), Vector3(0.22, 14.8, 1.24), STEEL)
	# Bridge the outboard row of recessed sockets on the +X cooling arm.
	for z in [2.26, 4.24]:
		block(Vector3(60.75, -24.24, z), Vector3(19.2, 1.56, 0.26), STEEL)
	# The cooling arm has a second set of ways below the outer sled.
	for y in [-33.7, -24.7]:
		block(Vector3(33.5, y, 6.46), Vector3(32.8, 1.88, 1.13), STEEL, GUIDE)
	# Flush rails meet at the port corner, below the gallery and the three
	# side lamps. Keep the sorting line clear of the traversing shoe.
	for y in [20.68, 28.96]:
		block(Vector3(-12.93, y, 1.45), Vector3(0.26, 0.68, 24.0), STEEL, GUIDE)
		block(Vector3(-6.85, y, -10.91), Vector3(11.62, 0.68, 0.24), STEEL, GUIDE)
	port_gallery()
	freight_hoist()
	transfer_carriers()
	radiator_sled()
	coolant_shuttle()
	freight_tender()
	starboard = parts.size()
	crawler()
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
	paint.set_shader_parameter("pallet_height", PALLET_CENTER)
	material_override = paint
	lighter = FreightLighter.new()
	add_child(lighter)
	lighter.travel(0.0)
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

	# Cast louver cassettes share a finish with the exchanger.
	var inlet := Vector3(-span * 0.34, 147.1, 0)
	var width := span * 0.12
	block(inlet + Vector3.BACK * 0.25, Vector3(width, 3.42, 0.58), STEEL, LOUVERS)

	# Alternate honey and amber markers over the occupied decks. Keep the
	# original dark rim over each quad without a second box for its lens.
	for side in [-1.0, 1.0]:
		var marker := Vector3(side * span * 0.42, 144.3, 0)
		var tint := WORK if (side > 0) == wide else ENAMEL
		block(marker + Vector3.BACK * 0.19, Vector3(2.12, 1.34, 0.46), tint, BEZEL)

	for i in range(first, parts.size()):
		parts[i] = wall * parts[i]


func dispatch_tower() -> void:
	# Cantilever the watch floor over the starboard edge of the command
	# crown, clear of the dish to port and the aerials aft.
	block(Vector3(12, 169, 6), Vector3(6, 6.8, 8), COBALT)
	block(Vector3(12, 169.2, 10.1), Vector3(4.6, 4.8, 0.6), STEEL, LOUVERS)
	block(Vector3(11, 172.4, 7), Vector3(9.8, 1.6, 11), STEEL)
	block(Vector3(11, 174.35, 7), Vector3(9.4, 2.4, 10.6), WORK, GLAZING)
	block(Vector3(11, 176, 7), Vector3(10, 1.1, 11.4), PEARL)
	block(Vector3(13.6, 177.1, 5), Vector3(3.2, 1.3, 5.4), GRAPHITE)
	block(Vector3(13.6, 178.6, 5), Vector3(0.52, 2, 0.52), STEEL)
	block(Vector3(13.6, 179.7, 5), Vector3(0.74, 0.42, 0.74), ENAMEL, 2.5)


func exchanger() -> void:
	# A tall bank of vanes wraps the forward corner of the right shoulder.
	# The deep outer rail seats in the chamfer behind the face plate.
	block(Vector3(32, 62, 11.24), Vector3(4.4, 33, 0.56), GRAPHITE)
	block(Vector3(33.93, 62, 9.5), Vector3(1.08, 32, 4.3), PEARL)
	for y in [51, 62, 73]:
		block(Vector3(31.68, y, 11.61), Vector3(3.43, 9.9, 0.32), STEEL, LOUVERS)
		block(Vector3(31.68, y + 5.17, 11.61), Vector3(3.5, 0.81, 0.33), WORK, BEZEL)
	# Keep the drive outboard. The forward face is the occupied side.
	pump(Vector3(34.56, 65.6, -5), 8.6, PI * 0.5)


func crew_transit() -> void:
	# Starboard landings, just above the inspection rails. The upper
	# level looks out over freight and the lower level takes the lift.
	block(Vector3(23.5, 25.56, 9.05), Vector3(6.08, 6.38, 2.26), GRAPHITE)
	block(Vector3(23.5, 27.1, 10.19), Vector3(5.92, 2.78, 0.16), WORK, CREW_DECK)
	block(Vector3(23.5, 24.03, 10.19), Vector3(5.92, 2.78, 0.16), Color("a6dae7"), CREW_DECK)
	block(Vector3(23.5, 22.52, 9.8), Vector3(6.46, 0.41, 0.95), PEARL)
	# A separate watch above the launch hatch establishes storey height
	# even when the pilot can only see straight down the launch lane.
	block(Vector3(0, 7.47, -10.96), Vector3(16.8, 2.44, 0.36), Color("ffcd95"), CREW_DECK)
	# Face each row of seven dispatch windows into the bay. Fit between
	# the original sill and sunshade, inside the wall trim allowance.
	for side in [-1, 1]:
		var height := 1.84 if side > 0 else 3.18
		block(Vector3(side * 12.765, height, 8.64), Vector3(9.24, 1.32, 0.08), WORK, CREW_DECK)
		parts[-1].basis = parts[-1].basis.rotated(Vector3.UP, -side * PI / 2.0)
	# One continuous pressure window wraps over the moving door. Its two
	# panes meet at x=-1.05, beyond the rightmost edge of the locking shoe.
	block(Vector3(-6.9, 32.55, -10.83), Vector3(11.7, 6.5, 0.22), ENAMEL, SORTING_LINE)
	block(Vector3(5.85, 28, -10.83), Vector3(13.8, 15.6, 0.22), ENAMEL, SORTING_LINE)
	# The occupied mezzanine turns the corner under the starboard rail.
	block(Vector3(12.79, 27.8, 1.8), Vector3(21, 2.8, 0.12), WORK, CREW_DECK)
	parts[-1].basis = parts[-1].basis.rotated(Vector3.UP, -PI * 0.5)
	for side in [-1, 1]:
		block(Vector3(side * 10.4, 35.8, 6.3), Vector3(11, 0.85, 0.14), WORK, BEZEL)
		parts[-1].basis = parts[-1].basis.rotated(Vector3.RIGHT, PI / 2).rotated(Vector3.UP, PI / 2)

	# Two short coupled cars along the face of the port power arm.
	# Sink the guideway into the spar, above the octagonal access hatch.
	for y in [-27.64, -23.88]:
		block(Vector3(-33.5, y, 6.4), Vector3(32.4, 0.54, 1.59), STEEL, GUIDE)
	for x in [-49.5, -17.5]:
		block(Vector3(x, -25.76, 6.36), Vector3(0.52, 3.26, 1.65), COBALT)
		block(Vector3(x, -25.76, 7.19), Vector3(0.46, 1.42, 0.1), WORK, BEZEL)
	tram = parts.size()
	block(Vector3(TRAM_IN, -25.76, 6.95), Vector3(0.82, 2.74, 0.42), STEEL, LOUVERS)
	for side in [-1, 1]:
		block(Vector3(TRAM_IN + side * 2.51, -25.76, 7.02), Vector3(4.32, 3.42, 0.46), PEARL, TRAM)
	tram_end = parts.size()


func pump(center: Vector3, diameter: float, yaw: float) -> void:
	var mount := Transform3D(Basis(Vector3.UP, yaw), center)
	var first := parts.size()
	wheels.append(first)
	block(Vector3(0, 0, -0.36), Vector3(diameter, diameter, 0.72), STEEL, BEARING)
	# Three balanced pairs on one shaft. Stagger the blades axially inside
	# the fixed hub to avoid coplanar faces at their intersection.
	for i in 3:
		block(Vector3(0, 0, 0.02 + i * 0.04), Vector3(diameter * 0.78, diameter * 0.11, 0.04),
			ENAMEL if i == 0 else STEEL, VANE, i * PI / 3.0)
	block(Vector3(0, 0, 0.07), Vector3(diameter * 0.23, diameter * 0.23, 0.18), STEEL, SPINDLE)
	for i in range(first, parts.size()):
		parts[i] = mount * parts[i]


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


func coolant_shuttle() -> void:
	# The tractor straddles the pressure drum. The two polished rams
	# emerge behind it as the drum slides out to the cooling bank.
	shuttle = parts.size()
	for side in [-1.0, 1.0]:
		var y := -29.2 + float(side) * 4.5
		block(Vector3(0, y, 7.03), Vector3(12.32, 1.84, 0.32), PEARL)
		block(Vector3(3.82, y, 7.22), Vector3(4.46, 1.64, 0.1), WORK, BEZEL)
		block(Vector3(-0.28, -29.2 + float(side) * 1.68, 7.04), Vector3(5.1, 0.64, 0.24), STEEL, GUIDE)
	block(Vector3(-4.4, -29.2, 7.03), Vector3(3.24, 7.24, 0.35), GRAPHITE, LOUVERS)
	block(Vector3(-4.46, -28.35, 7.23), Vector3(3.26, 3.04, 0.08), Color("b1ecff"), CREW_DECK)
	shuttle_load = parts.size()
	block(Vector3(0, -29.2, 7.06), Vector3(8.7, 7.22, 0.4), Color("ffac2c"), CANISTER)


func port_gallery() -> void:
	# A long watch floor under the freight roof and two shorter decks
	# beside the hoist. The glass sits within the existing trim allowance.
	block(Vector3(0, 37, 14.56), Vector3(24.8, 1.52, 0.26), WORK, CONTROL_ROOM)
	block(Vector3(7.82, 50.1, 19.44), Vector3(7.16, 2.64, 0.30), Color("abd7ef"), CONTROL_ROOM)
	block(Vector3(7.82, 53.55, 19.44), Vector3(7.16, 2.64, 0.30), WORK, CONTROL_ROOM)
	block(Vector3(7.82, 51.81, 19.46), Vector3(7.5, 0.45, 0.30), STEEL, GUIDE)
	# The pier's original handrail runs above the glazed service gallery.
	block(Vector3(-35, 43.76, 1.42), Vector3(15.6, 1.46, 0.42), WORK, GLAZING)
	for x in [-42.55, -37.5, -32.5, -27.45]:
		block(Vector3(x, 44, 1.46), Vector3(0.38, 2.14, 0.56), WORK, BEZEL)
	# Deep sockets bridge the gaps between the tank jackets and the plinth.
	for y in [-23.25, 41.45]:
		block(Vector3(TENDER_X, y, 7.85), Vector3(6.88, 0.94, 4.7), STEEL, GUIDE)
		block(Vector3(TENDER_X, y, 10.21), Vector3(4.7, 0.84, 0.08), WORK, BEZEL)
	# A dark, continuous slot behind the bright load isolates its travel
	# from the shorter segments of pipework in the pressure vessel.
	block(Vector3(TENDER_X, 9.1, 9.82), Vector3(4.96, 63.8, 0.86), GRAPHITE)
	tender_track = parts.size()
	for side in [-1.0, 1.0]:
		var x := TENDER_X + float(side) * TENDER_GAUGE
		block(Vector3(x, 9.1, 9.72), Vector3(64.8, 1.02, 1.02), STEEL, GUIDE, PI / 2)


func freight_tender() -> void:
	# Full-height drive bogies flank the load. The car runs through their
	# open ends and into the sockets, with white work lights at both ends.
	tender = parts.size()
	for side in [-1.0, 1.0]:
		var x := TENDER_X + float(side) * TENDER_GAUGE
		block(Vector3(x, 0, 9.76), Vector3(1.02, 21.4, 1.0), PEARL)
		block(Vector3(x, 0, 10.263), Vector3(0.94, 8.7, 0.01), STEEL, LOUVERS)
		for end in [-1.0, 1.0]:
			block(Vector3(x, end * 8.4, 10.27), Vector3(1.01, 4.46, 0.016), WORK, BEZEL)
	consignment = parts.size()
	block(Vector3(TENDER_X, 0, 9.45), Vector3(4.92, 12.24, 1.656), Color("ff791a"), CANISTER)


func crawler() -> void:
	var center := Vector3(22.32, 0, 9.88)
	var width := 3.96
	block(center - Vector3.BACK * 0.04, Vector3(width, 2.96, 0.32), GRAPHITE)
	block(center + Vector3.BACK * 0.16, Vector3(width - 0.33, 2.22, 0.24), Color("c2eaff"), CREW_DECK)
	for end in [-1.0, 1.0]:
		block(center + Vector3(end * (width * 0.5 - 0.13), 0, 0.16), Vector3(0.23, 1.66, 0.28), PEARL)
		block(center + Vector3(0, end * 1.26, 0.21), Vector3(width - 0.23, 0.36, 0.32), WORK, BEZEL)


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
	if not is_visible_in_tree() or view.disable_3d or camera == null:
		return
	var distance_sq := camera.global_position.distance_squared_to(global_position)
	# Traffic clears the silhouette well before the small machinery resolves.
	if not MenuMotion.reduced and distance_sq < 750.0 * 750.0:
		lighter_clock = fmod(lighter_clock + delta, HOIST_PERIOD)
		lighter.travel(lighter_clock / HOIST_PERIOD)
	if distance_sq > RANGE * RANGE:
		return
	if not MenuMotion.reduced:
		clock = fmod(clock + delta, HOIST_PERIOD)
		move_hardware()
	if camera is BayDeparture and not MenuMotion.reduced:
		departure(camera.elapsed)
	elif launching:
		departure(-1.0)


func move_hardware() -> void:
	var paint := material_override as ShaderMaterial
	paint.set_shader_parameter("gallery_phase", clock / HOIST_PERIOD)
	# Stage a suspended load above the stopped trailer in reduced motion.
	paint.set_shader_parameter("gantry", gantry_position(clock + 3.25))
	place(tram, tram_end, Vector3.RIGHT * (tram_position(clock) - TRAM_IN))
	for index in wheels.size():
		var first := wheels[index]
		var axis := parts[first].basis.z.normalized()
		var turn := Basis(axis, pump_angle(index, clock))
		for i in range(first + 1, first + 4):
			var blade := parts[i]
			blade.basis = turn * blade.basis
			multimesh.set_instance_transform(i, blade)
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
	# Deliver as the cooling sled comes inboard, between lift exchanges.
	var cooling_time := clock + 1.25
	place(sled, shuttle, Vector3.RIGHT * sled_position(cooling_time))
	var coolant := shuttle_position(cooling_time)
	place(shuttle, shuttle_load, Vector3.RIGHT * coolant.x)
	place(shuttle_load, tender, Vector3.RIGHT * coolant.y)
	var haul := tender_position(clock)
	place(tender, consignment, Vector3.UP * haul.x)
	place(consignment, starboard, Vector3.UP * haul.y)
	var release := smoothstep(0.0, 1.0, absf(haul.y - haul.x))
	for i in range(tender, consignment):
		if finishes[i].a == BEZEL:
			multimesh.set_instance_custom_data(i, Color(WORK.lerp(CLEAR, release), BEZEL))
	place(starboard, shoes, Vector3.UP * inspection_height(clock))


func place(first: int, end: int, offset: Vector3) -> void:
	for i in range(first, end):
		multimesh.set_instance_transform(i, parts[i].translated(offset))


func place_carrier(first: int, end: int, offset: Vector3, remaining: float) -> void:
	place(first, end, offset)
	var lamp := CLEAR.lerp(WORK, smoothstep(0.0, 0.24, remaining))
	multimesh.set_instance_custom_data(end - 1, Color(lamp, BEZEL))


static func pump_angle(index: int, seconds: float) -> float:
	# Integral turns per hoist cycle keep the orange index vane continuous.
	return TAU * seconds * PUMP_TURNS[index] / HOIST_PERIOD


static func tram_position(seconds: float) -> float:
	var phase := fmod(seconds + 1.0, 10.0)
	return lerpf(TRAM_IN, TRAM_OUT, smoothstep(0.4, 4.6, minf(phase, 10.0 - phase)))


static func gantry_position(seconds: float) -> Vector4:
	# Spreader XY, trailer X, lock release. Metres relative to the centre
	# of the rear bulkhead. Swap loads only when clear of the glass.
	var t := fmod(seconds, HOIST_PERIOD * 0.5)
	var crossing := smoothstep(0.0, 3.1, t) - smoothstep(6.7, 9.9, t)
	var lower := smoothstep(3.1, 4.8, t) - smoothstep(5.15, 6.7, t)
	var truck := lerpf(GANTRY_PICKUP, GANTRY_DROP, smoothstep(0.45, 3.0, t))
	truck = lerpf(truck, -GANTRY_PICKUP, smoothstep(5.7, 8.1, t))
	return Vector4(lerpf(GANTRY_PICKUP, GANTRY_DROP, crossing),
		lerpf(GANTRY_HIGH, GANTRY_LOW, lower), truck, smoothstep(4.8, 5.15, t))


static func tender_position(seconds: float) -> Vector2:
	# Pass the mouth while the main hoist is parked at the loading rack.
	# The drum continues into each socket after the bogies stop.
	var phase := fmod(seconds + HOIST_PERIOD - ARM_TIME, HOIST_PERIOD)
	var t := minf(phase, HOIST_PERIOD - phase)
	var height := lerpf(ARM_STOP, PIER_STOP, smoothstep(1.6, 8.4, t))
	var slide := smoothstep(8.5, 9.5, t) - (1.0 - smoothstep(0.5, 1.5, t))
	return Vector2(height, height + UNLOAD * slide)


static func shuttle_position(seconds: float) -> Vector2:
	var phase := fmod(seconds, 10.0)
	var t := minf(phase, 10.0 - phase)
	var x := lerpf(SHUTTLE_OUT, SHUTTLE_IN, smoothstep(1.38, 4.65, t))
	return Vector2(x, x + lerpf(6.36, 1.6, smoothstep(0.22, 1.32, t)))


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
