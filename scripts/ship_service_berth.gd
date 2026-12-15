extends MultiMeshInstance3D
## Hangar only. Local y = 0 is the lift surface. The shoes travel with the
## selected airframe, while the raceways and work platforms stay full size.

const IRON := Color("172232")
const STEEL := Color("546577")
const EDGE := Color("8997a2")
const PAINT := Color("b66226")
const ICE := Color("88d9f9")
const WORK := Color("ffac51")

# Fore and aft saddle centres, mirrored across the keel. Y is the height
# of the underside above the lowest point on the exported mesh, in metres.
const SADDLES := {
	"aegis": [Vector3(.4, .26, -1.7), Vector3(.4, 0, 1.15)],
	"bigboy": [Vector3(.36, .015, -.79), Vector3(.38, .04, .57)],
	"defcom": [Vector3(2.29, 0, -1.8), Vector3(.61, .05, 1)],
	"goliath": [Vector3(1.61, 0, -1.52), Vector3(.54, .16, 1.04)],
	"leonov": [Vector3(1.05, .18, -.54), Vector3(.55, 0, 1.64)],
	"liberator": [Vector3(.73, .04, -.64), Vector3(1.05, .07, .89)],
	"nostromo": [Vector3(.4, .06, -1.56), Vector3(.94, .095, 1.54)],
	"phoenix": [Vector3(.24, .05, -.45), Vector3(.32, .02, .54)],
	"piranha": [Vector3(.37, .07, -.7), Vector3(1.48, .01, 1.5)],
	"spearhead": [Vector3(.29, .02, -1.61), Vector3(1.72, .09, 1.19)],
	"vengeance": [Vector3(.4, .28, -1.55), Vector3(1.63, 0, 1.38)],
	"yamato": [Vector3(.35, .4, -1.48), Vector3(1.03, 0, .22)],
}

var parts: Array[Transform3D] = []
var finishes := PackedColorArray()
var fixed_parts: int


func _init() -> void:
	name = "ServiceBerth"
	# The thin gallery rails otherwise stripe the walkways as the key
	# orbits. Keep the shadow of the selected ship on the lift.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The same steel, recessed lamps and grilles as the outpost machinery.
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/station_operations.gdshader")
	material_override = paint
	block(Vector3(0, -1.2, 0), Vector3(18, .2, 18), IRON)
	for side: float in [-1.0, 1.0]:
		raceway(side)
		bridge(side)
	for face in 4:
		bulkhead(Basis(Vector3.UP, face * PI / 2), face % 2 == 0)
	fixed_parts = parts.size()


func block(center: Vector3, dimensions: Vector3, color: Color, finish := 0.0, frame := Basis.IDENTITY) -> void:
	parts.append(Transform3D(frame * Basis.from_scale(dimensions), center))
	finishes.append(Color(color, finish))


func raceway(side: float) -> void:
	# Separated rails expose a deep cable trench under the cross ties.
	block(Vector3(side * 2.92, -.22, 0), Vector3(.18, .48, 6.72), STEEL)
	block(Vector3(side * 3.02, -.08, 0), Vector3(.04, .13, 6.72), EDGE)
	block(Vector3(side * 3.42, -.14, 0), Vector3(.16, .3, 8.6), STEEL)
	block(Vector3(side * 3.16, -.18, 0), Vector3(.06, .09, 8.6), PAINT)
	block(Vector3(side * 3.27, -.24, 0), Vector3(.07, .08, 8.6), EDGE)
	for i in range(-9, 10):
		block(Vector3(side * 3.18, -.055, i * .36), Vector3(.38, .08, .085), IRON)
	for z: float in [-2.64, -1.88, 0.0, 1.88, 2.64]:
		block(Vector3(side * 2.92, .035, z), Vector3(.17, .05, .58), IRON)
		block(Vector3(side * 2.92, .065, z), Vector3(.07, .018, .45), ICE, 1.45)
	# A lower maintenance walk with paired tool coffers and wheel stops.
	block(Vector3(side * 5.98, -.42, 0), Vector3(4.96, .3, 17), IRON)
	for i in range(-4, 5):
		block(Vector3(side * 4.26, -.25, i * 1.8), Vector3(1.5, .07, 1.77), Color("354052"))
		block(Vector3(side * 3.7, -.21, i * 1.8), Vector3(.045, .012, 1.74), PAINT)
	for z: float in [-2.4, 1.92]:
		var base := Vector3(side * 4.24, 0, z)
		block(base, Vector3(.82, .46, 1.46), IRON)
		block(base + Vector3.UP * .24, Vector3(.78, .06, 1.38), STEEL)
		for end: float in [-.52, .52]:
			block(base + Vector3(0, .08, end), Vector3(.86, .45, .09), PAINT)
		block(base + Vector3(-side * .42, .07, 0), Vector3(.04, .055, .39), WORK, 1.3)


func bridge(side: float) -> void:
	block(Vector3(0, -.26, side * 3.4), Vector3(6, .5, .22), STEEL)
	block(Vector3(0, -.48, side * 6.12), Vector3(7, .36, 4.83), IRON)
	for i in range(-3, 4):
		var x := i * .79
		block(Vector3(x, -.12, side * 3.78), Vector3(.75, .19, .78), Color("394657"))
		block(Vector3(x, -.01, side * 3.44), Vector3(.54, .024, .065), WORK, 1.12)
	for x: float in [-2.3, 2.3]:
		block(Vector3(x, -.11, side * 5.3), Vector3(1.04, .42, 1.72), STEEL)
		block(Vector3(x, .12, side * 5.3), Vector3(.83, .06, 1.62), IRON, StationOperations.ROLLERS)
		# Diagonal locking dogs follow the cut corners of the apron. Their
		# polished pistons reach inwards from the fixed ends of the bridge.
		var jaw := Basis(Vector3.UP, signf(x) * side * PI / 4)
		var seat := Vector3(x, 0, side * 2.76)
		block(seat, Vector3(1.08, .11, .33), IRON, 0.0, jaw)
		for offset: float in [-.36, .36]:
			var piston := seat + jaw.x * offset
			block(piston + Vector3.UP * .08, Vector3(.092, .074, .52), EDGE, 0.0, jaw)
			block(piston + jaw.z * side * .17 + Vector3.UP * .07, Vector3(.18, .14, .26), STEEL, 0.0, jaw)
		var lip := seat - jaw.z * side * .27
		block(lip + Vector3.UP * .074, Vector3(.94, .14, .15), PAINT, 0.0, jaw)
		block(lip + Vector3.UP * .15, Vector3(.5, .012, .055), WORK, 1.25, jaw)


func bulkhead(wall: Basis, staffed: bool) -> void:
	# Stepped service gallery beyond the orbit radius, seen between the piers.
	block(wall * Vector3(0, 2, 8.9), Vector3(18, 6, .2), IRON, 0.0, wall)
	if staffed:
		# A single recessed operations room spans three bays. Its front
		# (+Z) faces the lift, with lit desks behind the glass.
		var inward := wall * Basis(Vector3.UP, PI)
		block(wall * Vector3(1.2, 2.45, 8.6), Vector3(7.16, 2.62, .2), Color("739eba"), StationOperations.CONTROL_ROOM, inward)
		block(wall * Vector3(1.2, 3.78, 8.32), Vector3(7.42, .16, .88), STEEL, 0.0, wall)
	for i in range(-3, 4):
		var x := i * 2.4
		block(wall * Vector3(x, 1.8, 8.52), Vector3(.35, 5, .42), STEEL, 0.0, wall)
		block(wall * Vector3(x, .47, 8.28), Vector3(.13, 1.24, .09), WORK, StationOperations.BEZEL, wall)
		block(wall * Vector3(x + 1.2, .15, 8.6), Vector3(1.82, 1.1, .32), STEEL, StationOperations.LOUVERS, wall)
		if i in [-3, 2]:
			block(wall * Vector3(x + 1.2, 1.72, 8.68), Vector3(1.94, .5, .12), Color("455968"), StationOperations.GLAZING, wall)
		block(wall * Vector3(x, .1, 7.82), Vector3(.28, 1.68, .26), IRON, 0.0, wall * Basis(Vector3.RIGHT, -.68))
	block(wall * Vector3(0, 1, 8.17), Vector3(16, .22, 1.06), IRON, StationOperations.GUIDE, wall)


func fit(model: String, lift: float) -> void:
	parts.resize(fixed_parts)
	finishes.resize(fixed_parts)
	for pad: Vector3 in SADDLES[model]:
		for side: float in [-1.0, 1.0]:
			var foot := Vector3(side * pad.x, 0, pad.z)
			var height := lift + pad.y
			block(foot + Vector3.UP * .034, Vector3(.46, .068, .72), IRON)
			block(foot + Vector3.UP * height * .5, Vector3(.29, height - .06, .46), EDGE)
			block(foot + Vector3.UP * (height - .074), Vector3(.42, .064, .62), PAINT)
			block(foot + Vector3.UP * (height - .015), Vector3(.43, .06, .63), IRON)
	if multimesh == null:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = BoxMesh.new()
		batch.instance_count = parts.size()
		multimesh = batch
		for i in fixed_parts:
			write_part(i)
	for i in range(fixed_parts, parts.size()):
		write_part(i)


func write_part(index: int) -> void:
	multimesh.set_instance_transform(index, parts[index])
	multimesh.set_instance_custom_data(index, finishes[index])
