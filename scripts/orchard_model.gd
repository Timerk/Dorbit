extends Node3D
## Orchard machines share turned seed chambers and articulated cutters. Build two
## indexed meshes per species once, then instance the same cutter around its axle.

const SHADER := preload("res://shaders/orchard_machine.gdshader")
const PETALS := {"Needle": 2, "Grafter": 3, "Custodian": 7}
const IRON := Color("34434d")
const BRASS := Color("de9145")
const IVORY := Color("f5e1ab")
const JADE := Color("42b78b")
const GUNMETAL := Color("697883")
const GREEN := Color("56ff97")
const AMBER := Color("ff8214")

static var _meshes := {}
var _kind: String
var _arms: Array[MeshInstance3D] = []
var _spin := 0.0
var _pose := 0.0
var _armed := false


func _init(kind: String, diameter: float) -> void:
	_kind = kind
	if not _meshes.has(kind):
		var builder := Mill.new()
		builder.chamber(kind)
		var core := builder.finish()
		match kind:
			"Needle": builder.shears()
			"Grafter": builder.pod()
			"Custodian": builder.corolla()
		_meshes[kind] = [core, builder.finish()]
	var axle := MeshInstance3D.new()
	axle.mesh = _meshes[kind][0]
	add_child(axle)
	axle.owner = self
	for index in PETALS[kind]:
		var arm := MeshInstance3D.new()
		arm.mesh = _meshes[kind][1]
		axle.add_child(arm)
		arm.owner = self
		_arms.append(arm)
	_pose_arms()
	var bounds := axle.get_aabb()
	for arm in _arms:
		bounds = bounds.merge(arm.transform * arm.get_aabb())
	axle.scale = Vector3.ONE * (diameter / bounds.size.length())
	axle.position = -bounds.get_center() * axle.scale


func animate(delta: float, engaged: bool, bare: bool, blooming: bool, reduced: bool) -> void:
	var active := engaged
	var rate := 0.0
	match _kind:
		"Needle":
			rate = 0.28 if engaged else 0.07
		"Grafter":
			active = bare
			rate = 0.05 if bare else 0.13
		"Custodian":
			active = blooming
			rate = 0.38 if blooming else 0.08
			if blooming != _armed:
				_armed = blooming
				for arm in _arms:
					arm.set_instance_shader_parameter("armed", float(_armed))
	if not reduced:
		_spin = fmod(_spin + delta * rate, TAU)
	_pose = move_toward(_pose, float(active), delta * 1.6)
	_pose_arms()


func _pose_arms() -> void:
	for index in _arms.size():
		var roll := _spin + TAU * index / _arms.size()
		var angle := 0.22 * _pose
		if _kind == "Grafter":
			roll += PI * 0.5
			angle = -0.48 * _pose
		elif _kind == "Custodian":
			angle = 0.52 * (1.0 - _pose)
		var hinge := Vector3.RIGHT * 1.15
		var frame := Basis(Vector3.BACK, roll)
		var pivot := Basis(Vector3.UP, angle)
		_arms[index].transform = Transform3D(frame * pivot, frame * (hinge - pivot * hinge))


class Mill:
	var tool := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	func finish() -> ArrayMesh:
		var finish := ShaderMaterial.new()
		finish.shader = SHADER
		tool.generate_normals()
		tool.set_material(finish)
		var mesh := tool.commit()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		count = 0
		return mesh

	# Each station gives the centre and half-width of a section. Guide sets
	# the broad axis of the elliptical cut, projected onto the local normal plane.
	func sweep(tint: Color, path: Array[Vector4], guide := Vector3.UP, depth := 1.0, sides := 12) -> void:
		var start := count
		var stride := sides + 1
		tint.a = 1.0 if tint == Color.WHITE else (0.5 if tint in [AMBER, GREEN] else 0.0)
		for i in path.size():
			var p := path[i]
			var d := path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]
			var direction := Vector3(d.x, d.y, d.z).normalized()
			var minor := direction.cross(guide).normalized()
			var major := minor.cross(direction)
			for j in stride:
				var a := TAU * (j % sides) / sides
				var offset := major * cos(a) + minor * sin(a) * depth
				tool.set_color(tint)
				tool.set_uv(Vector2(float(j) / sides, float(i) / (path.size() - 1)))
				tool.add_vertex(Vector3(p.x, p.y, p.z) + offset * p.w)
				if i > 0 and j > 0:
					triangle(count - stride - 1, count - 1, count - stride)
					triangle(count - stride, count - 1, count)
				count += 1
		var end := count - stride
		for j in range(1, sides - 1):
			triangle(start, start + j, start + j + 1)
			triangle(end, end + j + 1, end + j)

	func triangle(a: int, b: int, c: int) -> void:
		tool.add_index(a)
		tool.add_index(b)
		tool.add_index(c)

	# Turn a sequence of Z/radius pairs around the flight axis.
	func lathe(tint: Color, profile: Array, center := Vector2.ZERO, sides := 24) -> void:
		var path: Array[Vector4] = []
		for i in range(0, profile.size(), 2):
			path.append(Vector4(center.x, center.y, profile[i], profile[i + 1]))
		sweep(tint, path, Vector3.RIGHT, 1.0, sides)

	# Raised metal ribs around the bearing leave the seed lumen visible.
	func bearing(center: Vector2, z: float, radius: float, width: float, tint := IRON) -> void:
		var rail: Array[Vector4] = []
		for i in 25:
			var angle := TAU * i / 24
			rail.append(Vector4(center.x + radius * cos(angle), center.y + radius * sin(angle), z, width))
		sweep(tint, rail, Vector3.BACK, 1.0, 6)

	func chamber(kind: String) -> void:
		lathe(IRON, [-2.4,0.04, -2.32,0.68, -1.6,1.15, -0.8,1.36, 0.8,1.32, 1.9,0.94, 2.5,0.6, 2.55,0.01])
		lathe(BRASS, [-2.38,0.5, -2.39,0.68, -2.2,0.89, -2.05,0.9, -1.94,0.72])
		lathe(AMBER, [-2.65,0.01, -2.6,0.28, -2.45,0.5, -2.27,0.57])
		lathe(IVORY, [-2.2,0.78, -2.07,0.95, -2.0,0.97, -1.83,0.87])
		lathe(GREEN, [1.94,0.8, 2.12,0.9, 2.18,0.88, 2.25,0.7])
		lathe(BRASS, [2.16,0.72, 2.29,0.91, 2.55,0.78, 2.59,0.69, 2.61,0.54])
		lathe(AMBER, [2.48,0.54, 2.62,0.48, 2.71,0.25, 2.72,0.01])
		bearing(Vector2.ZERO, -2.45, 0.58, 0.12)
		bearing(Vector2.ZERO, -2.56, 0.41, 0.04, IVORY)
		lathe(IRON, [-2.7,0.16, -2.65,0.21, -2.51,0.22], Vector2.ZERO, 12)
		lathe(GREEN, [-2.73,0.06, -2.7,0.09, -2.6,0.09], Vector2.ZERO, 12)
		bearing(Vector2.ZERO, 2.61, 0.56, 0.09)
		bearing(Vector2.ZERO, 2.64, 0.72, 0.045, GUNMETAL)
		lathe(IRON, [2.45,0.31, 2.74,0.32, 2.88,0.18], Vector2.ZERO, 12)
		for i in 12:
			var a := TAU * i / 12
			var r := Vector3(cos(a), sin(a), 0)
			var tangent := Vector3(-r.y, r.x, 0)
			var spine: Array[Vector4] = []
			for p: Vector2 in [Vector2(0.82,-1.96), Vector2(1.25,-1.48), Vector2(1.43,-0.5),
					Vector2(1.39,0.55), Vector2(1.12,1.6), Vector2(0.83,2.1)]:
				spine.append(Vector4(r.x*p.x, r.y*p.x, p.y, 0.34 if absf(p.y) < 1.7 else 0.04))
			sweep(JADE if i % 2 else IVORY, spine, tangent, 0.6)
			var spot := Vector2(r.x, r.y) * 0.83
			lathe(GREEN, [-2.29,0.01, -2.23,0.095, -2.08,0.125, -1.92,0.01], spot, 8)
			lathe(IRON, [-2.22,0.11, -2.09,0.16, -1.94,0.1], spot, 8)
			lathe(GUNMETAL, [2.08,0.1, 2.42,0.13, 2.6,0.06], spot, 8)
		if kind == "Needle":
			for s: float in [-1, 1]:
				sweep(IVORY, [Vector4(s*0.8,0,-1.4,0.28),Vector4(s*0.9,0,-2.4,0.4),
						Vector4(s*0.56,0,-4,0.18),Vector4(s*0.26,0,-5.18,0.09)], Vector3.UP, 0.55)
				lathe(AMBER, [-5.7,0.01,-5.36,0.11,-5.1,0.09],Vector2(s*0.26,0),8)

	func shears() -> void:
		sweep(IRON, [Vector4(0.9,0,0.3,0.45),Vector4(2.1,0.2,0.9,0.7),Vector4(3.9,1.35,1.7,0.52),
				Vector4(5.2,1.65,2.3,0.38),Vector4(6,1.4,2.6,0.01)])
		sweep(JADE, [Vector4(1,0,-0.2,0.3),Vector4(2.3,0.5,0.43,0.95),Vector4(3.9,1.6,1.4,0.9),
				Vector4(5.3,1.9,2,0.65),Vector4(6.6,1.35,2.8,0.36),Vector4(7.5,0.1,3.8,0.01)], Vector3.UP, 0.57)
		sweep(GREEN, [Vector4(1.5,0,0,0.08),Vector4(2.4,0.6,-0.1,0.19),Vector4(3.9,1.6,0.91,0.17),
				Vector4(5.3,1.9,1.64,0.14),Vector4(6.6,1.35,2.6,0.1),Vector4(7.5,0.1,3.8,0.01)])
		sweep(IVORY, [Vector4(1.5,0.25,0.3,0.52),Vector4(2.5,-0.6,-0.8,0.56),Vector4(3.8,-1.05,-2.3,0.3),
				Vector4(4.2,-1.4,-3.6,0.01)], Vector3.UP, 0.5)
		lathe(BRASS, [-0.8,0.1,-0.55,0.52,0.9,0.61,1.9,0.52,2.2,0.35,2.3,0.01], Vector2(2.1,0), 12)
		lathe(AMBER, [-1.12,0.01,-0.9,0.33,-0.6,0.46,0,0.2], Vector2(2.1,0), 12)
		bearing(Vector2(2.1,0), -0.75, 0.44, 0.11)
		bearing(Vector2(2.1,0), 1.9, 0.49, 0.11)
		lathe(GREEN, [2.1,0.32,2.38,0.27,2.6,0.02], Vector2(2.1,0), 12)
		sweep(IVORY, [Vector4(2.15,0.3,1.1,0.18),Vector4(3.55,1.98,1.8,0.5),
				Vector4(5.1,2.38,2.44,0.36),Vector4(6.7,1.48,2.97,0.01)], Vector3.UP, 0.52)
		for s: float in [-1, 1]:
			sweep(IRON, [Vector4(2.15,s*0.52,-0.3,0.18),Vector4(3.45,s*0.64+1,0.9,0.12),
					Vector4(4.9,s*0.42+1.85,1.72,0.06)], Vector3.UP, 0.7)

	func pod() -> void:
		sweep(IRON, [Vector4(0.8,0,0,0.6),Vector4(2.3,0,0,1.25),Vector4(3.2,0,0,0.7)])
		var hub := Vector2(3.1, 0)
		lathe(IRON, [-3.6,0.01,-3.4,0.82,-2,1.5,0,1.8,2,1.3,3.4,0.44,3.55,0.01], hub)
		bearing(hub, -2.6, 1.27, 0.12, BRASS)
		bearing(hub, -2.27, 1.42, 0.11, GUNMETAL)
		bearing(hub, -1.86, 1.56, 0.1, AMBER)
		bearing(hub, 0.0, 1.82, 0.16, BRASS)
		bearing(hub, 2.0, 1.36, 0.14, GUNMETAL)
		bearing(hub, 3.3, 0.68, 0.14)
		for s: float in [-1,1]:
			sweep(JADE, [Vector4(2,s*0.36,-4.6,0.01),Vector4(3.1,s*0.8,-3.3,0.95),
					Vector4(3.7,s*1.12,-1.4,1.42),Vector4(3.9,s*1,0.6,1.55),Vector4(3.7,s*0.8,2.2,1),
					Vector4(3.1,s*0.1,3.9,0.02)],Vector3.RIGHT,0.68)
			sweep(IVORY, [Vector4(1.5,s*0.2,-4.9,0.01),Vector4(2.4,s*1.1,-3.7,0.51),
					Vector4(2.7,s*1.6,-2,0.73),Vector4(2.9,s*1.84,0.2,0.61),Vector4(2.8,s*1.42,1.9,0.05)],Vector3.RIGHT,0.48)
			sweep(BRASS, [Vector4(3.2,s*0.5,-3.6,0.04),Vector4(4.4,s*1.1,-2.8,0.22),
					Vector4(5.08,s*1.1,-1.4,0.28),Vector4(5.46,s*1,0.52,0.24),Vector4(4.72,s*0.8,2.23,0.01)])
			sweep(GREEN, [Vector4(3.5,s*0.12,-3.6,0.1),Vector4(4.7,s*0.52,-2.1,0.15),
					Vector4(5.1,s*0.4,-0.6,0.18),Vector4(5.22,s*0.48,0.94,0.18),Vector4(4.5,s*0.45,2.4,0.04)])
			sweep(BRASS, [Vector4(1.72,s*0.47,-3.33,0.05),Vector4(1.92,s*0.47,-2.5,0.16),
					Vector4(1.63,s*0.47,-1.4,0.2),Vector4(1.28,s*0.47,-0.5,0.21)])
		lathe(AMBER, [-4.25,0.01,-4,0.52,-3.5,0.86,-2.6,0.95,-1.3,0.04], Vector2(3.2,0))
		bearing(Vector2(3.2,0), -3.84, 0.66, 0.11)
		lathe(IRON, [-4.33,0.14,-4.28,0.25,-4,0.34], Vector2(3.2,0), 10)
		lathe(GREEN, [2.8,0.2,3.3,0.65,3.8,0.34,4,0.01],Vector2(3.1,0))

	func corolla() -> void:
		sweep(IRON, [Vector4(0.95,0,0,0.28),Vector4(2.3,0,0.6,0.61),Vector4(4.5,0,0.7,0.82),
				Vector4(6,0,0,0.18)])
		sweep(IVORY, [Vector4(1.15,0,0,0.1),Vector4(2.55,0,0.26,0.85),Vector4(4.5,0,0.6,1.38),
				Vector4(5.9,0.3,-0.35,0.96),Vector4(7.2,1.4,-1.7,0.01)],Vector3.UP,0.45)
		sweep(JADE, [Vector4(2.2,0,0.15,0.01),Vector4(3.5,0,-0.18,0.8),Vector4(4.8,0.08,-0.22,1.15),
				Vector4(6.4,0.8,-1.25,0.49),Vector4(7.1,1.4,-1.68,0.01)],Vector3.UP,0.56)
		sweep(Color.WHITE, [Vector4(1.52,0,-0.4,0.01),Vector4(2.4,0,-0.29,0.23),Vector4(3.5,0,-0.6,0.45),
				Vector4(4.8,0.08,-0.83,0.64),Vector4(6.4,0.8,-1.54,0.19),Vector4(7.1,1.4,-1.72,0.01)],Vector3.UP,0.6)
		var hub := Vector2(3.45, 0)
		lathe(IRON, [0.24,0.01,0.4,0.68,1.35,0.85,2.6,0.55,3.15,0.03], hub, 12)
		bearing(hub, 1.27, 0.82, 0.14, BRASS)
		bearing(hub, 1.77, 0.76, 0.09, GUNMETAL)
		bearing(hub, 2.32, 0.62, 0.14, BRASS)
		bearing(hub, 2.87, 0.54, 0.1)
		lathe(Color.WHITE, [2.2,0.1,2.84,0.55,3.35,0.23,3.5,0.01], hub, 12)
		for s: float in [-1, 1]:
			sweep(BRASS, [Vector4(1.33,s*0.15,-0.52,0.1),Vector4(2.5,s*0.47,-0.28,0.15),
					Vector4(4.2,s*0.77,-0.69,0.12),Vector4(5.35,s*0.66+0.36,-1.04,0.17),Vector4(6.82,1.15,-1.52,0.01)])
			sweep(IRON, [Vector4(3.55,s*0.5,-0.32,0.05),Vector4(4.76,s*0.68,-0.67,0.16),
					Vector4(5.9,s*0.56+0.56,-1.23,0.1),Vector4(6.43,0.82,-1.44,0.01)])
		# Secondary hooks and seed eyes between the broad, folding petals.
		sweep(GUNMETAL, [Vector4(1.24,0.59,0,0.15),Vector4(2.26,1.06,0.47,0.26),
				Vector4(3.46,1.67,0.76,0.28),Vector4(4.3,2.58,0.45,0.01)], Vector3.UP, 0.7)
		lathe(BRASS, [-0.12,0.17,0.49,0.4,0.94,0.34,1.3,0.01], Vector2(3.46,1.67), 10)
		lathe(AMBER, [-0.44,0.01,-0.17,0.24,0.18,0.21], Vector2(3.46,1.67), 10)
