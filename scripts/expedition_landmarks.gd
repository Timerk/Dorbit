class_name ExpeditionLandmarks
extends RefCounted
## Local +Z faces the approach. The empty axial bore stays open through every refit.

const FRAME := Color("394659")
const VOID := Color("171f30")
const STEEL := Color("8495a7")
const IVORY := Color("e2e4da")
const RUST := Color("b24628")
const BRASS := Color("eb962d")
const GLASS := Color("29234c")
const JADE := Color("468b9b")
const LILAC := Color("ad65ff80")
const FIRE := Color("ff682780")
const ICE := Color("47eaff80")
const LAMP := Color("ffe7a480")
const Z := Vector3.BACK
const X := Vector3.RIGHT
const Y := Vector3.UP
enum { BLOCK, BARREL, SPIRE, SHOULDER }

var stage: int
var signal_color: Color
var mount := Transform3D.IDENTITY
var batches := [[], [], [], []]


static func build(parent: Node3D, map_id: int, stage: int, visuals: bool) -> void:
	var hull := StaticBody3D.new()
	hull.name = "LandmarkHull"
	parent.add_child(hull)
	for bounds in boxes(map_id):
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = bounds.size
		collider.shape = shape
		collider.position = bounds.get_center()
		hull.add_child(collider)
	if visuals:
		decorate(parent, map_id, stage)


static func decorate(parent: Node3D, map_id: int, stage: int) -> void:
	var yard := ExpeditionLandmarks.new()
	yard.stage = stage
	yard.signal_color = [FIRE, LAMP, ICE, Color("ff263e80")][stage]
	match map_id:
		0: yard._watch()
		1: yard._mine(parent)
		2: yard._dock()
		3: yard._choir()
	yard._finish(parent)


static func _bounds(center: Vector3, size: Vector3) -> AABB:
	return AABB(center - size * 0.5, size)


static func boxes(map_id: int) -> Array[AABB]:
	var result: Array[AABB] = []
	match map_id:
		0:
			for i in 32:
				if i in [3, 4, 17, 18, 19]:
					continue
				var arm := Transform3D(Basis(Z, TAU * i / 32.0), Vector3.ZERO)
				result.append(arm * _bounds(Y * 278, Vector3(56, 70, 80)))
				if i % 8 == 0:
					result.append(arm * _bounds(Y * 295 + Z * 23, Vector3(123, 170, 192)))
				elif i % 4 == 2:
					result.append(arm * _bounds(Y * 360, Vector3(100, 110, 22)))
		1:
			for side: int in [-1, 1]:
				var pos := X * side * 289
				result.append(_bounds(pos - Y * 65, Vector3(275, 249, 246)))
				result.append(_bounds(pos + Y * 78, Vector3(193, 109, 188)))
				result.append(_bounds(pos + Y * 200, Vector3(140, 180, 140)))
				result.append(_bounds(pos - Y * 214, Vector3(121, 106, 115)))
			result.append(_bounds(-Y * 200, Vector3(491, 55, 62)))
		2:
			result.append(_bounds(-Y * 222, Vector3(778, 105, 159)))
			result.append(_bounds(Vector3(-213, -149, 0), Vector3(137, 79, 93)))
			result.append(_bounds(-Y * 326, Vector3(814, 43, 216)))
			for x in [-315, -130, 120, 305]:
				for side: int in [-1, 1]:
					result.append(_bounds(Vector3(x, -202, side * 119), Vector3(39, 271, 44)))
					result.append(_bounds(Vector3(x, -76, side * 88), Vector3(45, 28, 72)))
		3:
			for side: int in [-1, 1]:
				for i in 4:
					result.append(_bounds(Vector3(side * (157 + 76 * i), 18 + 35 * i, -59 * i),
						Vector3(60, 690 - 126 * i, 75)))
	return result


# The working frame lets each assembly use simple coordinates, including its details.
func _part(p: Vector3, size: Vector3, paint: Color, shape := BLOCK, rot := Basis.IDENTITY) -> void:
	batches[shape].append([mount * Transform3D(rot.scaled_local(size), p), paint])


func _beam(a: Vector3, b: Vector3, width: float, paint: Color, shape := BLOCK) -> void:
	_part((a + b) * 0.5, Vector3(width, a.distance_to(b), width), paint,
		shape, Basis(Quaternion(Y, a.direction_to(b))))


func _finish(parent: Node3D) -> void:
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/expedition_panel.gdshader")
	surface.set_shader_parameter("panels", load("res://assets/sector/gantry-panel-albedo.png"))
	surface.set_shader_parameter("plating", load("res://assets/sector/outpost-01_pearl.png"))
	surface.set_shader_parameter("relief", load("res://assets/sector/outpost-01_normal.png"))
	surface.set_shader_parameter("fault", 1.0 if stage == 3 else 0.0)
	for id in batches.size():
		var parts: Array = batches[id]
		if parts.is_empty():
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		if id == BLOCK:
			batch.mesh = BoxMesh.new()
		else:
			var profile := CylinderMesh.new()
			profile.radial_segments = 16 if id == BARREL else 8
			profile.rings = 0
			profile.height = 1.0
			profile.top_radius = [0.0, 0.5, 0.012, 0.34][id]
			batch.mesh = profile
		batch.instance_count = parts.size()
		for i in parts.size():
			batch.set_instance_transform(i, parts[i][0])
			batch.set_instance_color(i, parts[i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = surface
		parent.add_child(node)


func _truss(a: Vector3, b: Vector3, offset: Vector3, count: int, paint: Color) -> void:
	for side: int in [-1, 1]:
		_beam(a + offset * side, b + offset * side, 3.2, paint)
	for i in count:
		var rise := offset if i % 2 == 0 else -offset
		_beam(a.lerp(b, float(i) / count) + rise, a.lerp(b, float(i + 1) / count) - rise, 2.3, paint)


func _watch() -> void:
	for i in 32:
		mount = Transform3D(Basis(Z, TAU * i / 32.0), Vector3.ZERO)
		if i in [3, 4, 17, 18, 19]:
			continue
		var damaged := i in [2, 5, 16, 20]
		_part(Y * 278, Vector3(55, 37, 55), VOID)
		for s: int in [-1, 1]:
			_truss(Vector3(-28, 277, 30*s), Vector3(28, 277, 30*s), Y*17, 4, STEEL)
			_part(Vector3(0, 250, s*19), Vector3(51, 10, 15), FRAME)
			_part(Vector3(0, 245, s*25), Vector3(42, 3, 5), signal_color if stage or i%3 == 0 else RUST)
			for k in 3:
				if damaged and stage == 0 and k != 1:
					continue
				_part(Vector3(16*k-16, 304, s*17), Vector3(15, 18, 32),
					BRASS if k == 1 and i%3 == 0 else IVORY, SHOULDER)
			if not damaged or stage >= 2:
				_part(Vector3(0, 278, s*35), Vector3(38, 29, 9), IVORY if i%4 else RUST)
				_part(Vector3(0, 278, s*40), Vector3(24, 9, 2), FRAME)
				for k in 5:
					_part(Vector3(5*k-10, 278, s*42), Vector3(2.5, 4, 1), LAMP if stage == 2 else VOID)
		if damaged:
			var sign_x := 1 if i in [5,20] else -1
			for j in 9:
				var p := Vector3(sign_x*20, 255+j*6, 21*sin(j*4.0))
				_beam(p, p + Vector3(sign_x*(13+j%4*7), j-5, j*2-6), 4, RUST if j%3 else STEEL)
			if stage == 1:
				_truss(Y*320-X*25, Y*320+X*25, Z*32, 5, BRASS)
		if i % 8 == 0:
			_dish()
		elif i % 4 == 2 and (not damaged or stage > 0):
			_part(Y*359, Vector3(7, 116, 10), STEEL)
			for s: int in [-1, 1]:
				for j in (3 if stage == 1 else 5):
					var p := Vector3(26*s, 325+j*20, 0)
					_part(p, Vector3(47, 19, 5), FRAME)
					for k in 5:
						_part(p + X*(9*k-18), Vector3(8, 17, 6), Color("315593"))


func _dish() -> void:
	_part(Y*290, Vector3(102, 139, 113), FRAME, SHOULDER)
	for s: int in [-1, 1]:
		_part(Vector3(46*s, 291, -10), Vector3(24, 154, 87), IVORY, SHOULDER)
		_part(Vector3(47*s, 282, -10), Vector3(27, 21, 94), RUST)
		_beam(Vector3(38*s, 282, -41), Vector3(38*s, 282, -132), 9, STEEL)
		_part(Vector3(38*s, 282, -132), Vector3.ONE*8, signal_color)
	var base := mount
	mount *= Transform3D(Basis(X, PI/2), Y*290 + Z*47)
	for i in 20:
		var arm := Basis(Y, i*TAU/20)
		_beam(arm*(X*6), arm*(X*65 + Y*26), 3, BRASS)
		if stage > 1 or i%5 != 0:
			_part(arm*(X*39 + Y*13), Vector3(51, 5, 14), IVORY, BLOCK, arm*Basis(Z, 0.41))
		if i%5 == 0:
			_beam(arm*(X*58+Y*22), Y*75, 2, STEEL)
	_part(Y*36, Vector3(9, 87, 9), FRAME, BARREL)
	_part(Y*77, Vector3(17, 11, 17), signal_color, BARREL)
	mount = base


func _mine(parent: Node3D) -> void:
	# Two ore bodies held by a common processing trestle.
	var ore := StandardMaterial3D.new()
	ore.albedo_color = Color("cb9563")
	ore.albedo_texture = load("res://assets/sector/rock-albedo.png")
	ore.normal_enabled = true
	ore.normal_texture = load("res://assets/sector/rock-normal.png")
	ore.normal_scale = 1.5
	ore.roughness_texture = load("res://assets/sector/rock-orm.png")
	ore.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	ore.ao_enabled = true
	ore.ao_texture = ore.roughness_texture
	for s: int in [-1, 1]:
		mount = Transform3D.IDENTITY
		_truss(Vector3(-286, -201, s*26), Vector3(286, -201, s*26), Y*22, 24, BRASS)
		_beam(Vector3(-286, -201, s*16), Vector3(286, -201, s*16), 19, FRAME, BARREL)
		for j in 17:
			_part(Vector3(j*26-208, -185, s*30), Vector3(15, 3, 3), signal_color if stage else RUST)
		var rock := (load("res://assets/sector/asteroid-%d.glb" % (1+s)) as PackedScene).instantiate() as Node3D
		rock.position = Vector3(s*289, -65, 0)
		rock.scale = Vector3(188, 193, 184)
		rock.rotation = Vector3(0.6, s*1.1, 0.3)
		for mesh in rock.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = ore
		parent.add_child(rock)
		var base := Transform3D(Basis.IDENTITY, X*s*289)
		mount = base
		_part(-Y*209, Vector3(121, 106, 121), FRAME, SHOULDER)
		_part(-Y*235, Vector3(124, 19, 124), BRASS, BARREL)
		for i in 12:
			mount = base * Transform3D(Basis(Y, i*TAU/12), Vector3.ZERO)
			_part(Vector3(0, -202, 56), Vector3(22, 38, 16), STEEL, SHOULDER)
			_part(Vector3(0, -195, 65), Vector3(14, 8, 3), VOID)
			if i%2 == 0:
				_beam(Vector3(0, -201, 49), Vector3(0, -101, 128), 13, RUST)
				_beam(Vector3(0, -101, 128), Vector3(0, -34, 127), 10, STEEL)
				_beam(Vector3(0, -34, 127), Vector3(0, -49, 61), 15, VOID)
				for k in 5:
					_part(Vector3(0, -48-k*11, 132), Vector3(16, 5, 6), BRASS)
		mount = base
		for step in 5:
			var width := 210 - step*26
			_part(Y*(50+step*17), Vector3(width, 20, width), FRAME if step%2 else STEEL, BARREL)
			_part(Y*(57+step*17), Vector3(width+1, 5, width+1), FIRE if stage < 2 else signal_color, BARREL)
		for i in 12:
			mount = base * Transform3D(Basis(Y, i*TAU/12), Vector3.ZERO)
			_part(Vector3(0, 52, 97), Vector3(42, 42, 23), BRASS if i%3 else IVORY, SHOULDER)
			if i%2 == 0:
				_beam(Vector3(0, 48, 96), Vector3(0, -38, 135), 19, FRAME)
				_part(Vector3(0, -34, 127), Vector3(29, 47, 31), RUST, SHOULDER)
				_part(Vector3(0, 52, 110), Vector3(30, 7, 4), LAMP)
			if i%3 != 0:
				continue
			# Alien siphon petals give way to a human wellhead and pumping towers.
			if stage < 2 and (stage == 0 or i%2 == 0):
				_beam(Z*56+Y*95, Z*84+Y*201, 39, GLASS, SHOULDER)
				_beam(Z*84+Y*198, Z*20+Y*302, 35, GLASS, SPIRE)
				_beam(Z*34+Y*115, Z*62+Y*204, 6, LILAC)
				_beam(Z*88+Y*126, Z*100+Y*200, 8, JADE, SPIRE)
				_beam(Z*100+Y*200, Z*54+Y*275, 6, LILAC, SPIRE)
				_part(Z*84+Y*201, Vector3(37, 9, 37), JADE, BARREL)
				_beam(Z*74+Y*204, Z*20+Y*302, 5, LILAC, SPIRE)
			else:
				_truss(Z*63+Y*96, Z*31+Y*257, X*12, 8, BRASS)
				_part(Z*33+Y*248, Vector3(35, 23, 24), IVORY)
				_part(Z*33+Y*260, Vector3(21, 4, 17), signal_color)
		mount = base
		_part(Y*179, Vector3(19, 131, 19), LILAC if stage == 0 else signal_color, BARREL)
		_part(Y*232, Vector3(85, 43, 85), GLASS if stage == 0 else FRAME, SHOULDER)
		for j in 4:
			_part(Y*(206+j*15), Vector3(87-j*5, 5, 87-j*5), LILAC if stage == 0 else signal_color, BARREL)


func _dock() -> void:
	# Port and starboard maintenance rails suspended under the keel.
	for s: int in [-1, 1]:
		for z in [38, 98]:
			_truss(Vector3(-409, -326, s*z), Vector3(409, -326, s*z), Y*19, 36, STEEL)
		for j in 14:
			var foot := Vector3(-377+j*58, -326, s*69)
			_part(foot, Vector3(56, 23, 57), FRAME if j%3 else RUST)
			_part(foot + Z*s*31, Vector3(41, 5, 4), signal_color if stage else VOID)
		for x in [-315, -130, 120, 305]:
			var p := Vector3(x, -326, 119*s)
			_truss(p, p+Y*249, X*16, 13, BRASS)
			_part(p+Y*67, Vector3(44, 149, 45), FRAME, SHOULDER)
			for k in 6:
				_part(p+Y*(26+k*19)+Z*s*22, Vector3(33, 12, 5), STEEL)
			_part(p+Y*191-Z*s*8, Vector3(12, 118, 15), RUST)
			_part(p+Y*250-Z*s*29, Vector3(43, 26, 93), BRASS)
			_part(p+Y*250-Z*s*75, Vector3(34, 22, 13), IVORY)
			_part(p+Y*264, Vector3(13, 5, 13), signal_color)
			for j in 5:
				_part(p+Y*250-Z*s*(j*12+4), Vector3(45, 16, 8), FRAME)
				_part(p+Y*250-Z*s*(j*12+4), Vector3(46, 9, 4), STEEL)
			_part(p+Y*249+Z*s*18, Vector3(32, 18, 5), VOID)
			_part(p+Y*249+Z*s*21, Vector3(24, 6, 3), signal_color)
			_beam(p+Y*205, p+Y*239-Z*s*46, 6, STEEL)
			for offset in [-9, 9]:
				_beam(p+Y*244-Z*s*61+X*offset, p+Y*192-Z*s*61+X*offset, 1.7, STEEL)
			_part(p+Y*190-Z*s*61, Vector3(28, 12, 14), BRASS, SHOULDER)
			if stage == 1:
				_beam(p+Y*242-Z*s*67, p+Y*101-Z*s*76, 2, ICE)
	for j in 7:
		_part(Vector3(-320+j*95, -291, 0), Vector3(29, 59, 86), STEEL, SHOULDER)
	# Armoured citadel, tapered prow and deliberately exposed skeletal bow.
	mount = Transform3D(Basis(Z, -PI/2), -Y*222)
	_part(-Y*102, Vector3(113, 452, 164), FRAME, SHOULDER)
	_part(Y*201, Vector3(76, 358, 119), VOID, SPIRE)
	for k in 18:
		var y := k*39-302
		var radius := 1.0 - k*0.026
		var plated := k < 8 + mini(stage, 2)*3 and k != 6
		_part(Y*y, Vector3(111*radius, 8, 166*radius), STEEL, BARREL)
		for s: int in [-1, 1]:
			var p := Vector3(0, y, s*70*radius)
			if plated:
				_part(p, Vector3(72*radius, 36, 36*radius), IVORY if k%4 else RUST, SHOULDER)
				_part(p+Z*s*17*radius, Vector3(17*radius, 28, 4), FRAME)
				for j in 4:
					_part(p+Z*s*20*radius+Y*(j*6-9), Vector3(5, 3, 2), LAMP if stage == 2 else VOID)
			else:
				_beam(p-X*25*radius, p+X*25*radius+Y*38, 5, RUST)
			_part(Vector3(s*47*radius, y, 0), Vector3(16, 37, 91*radius), STEEL if plated else FRAME)
	_part(Y*348, Vector3(42, 94, 75), IVORY, SHOULDER)
	for j in 3:
		_part(Vector3(35-j*3, 92+j*63, 0), Vector3(19, 58, 64-j*8), IVORY, SHOULDER)
		_part(Vector3(45-j*3, 92+j*63, 0), Vector3(4, 43, 26), VOID)
		for k in 5:
			_part(Vector3(47-j*3, 78+j*63+k*7, 0), Vector3(3, 3, 24), STEEL)
	for s: int in [-1, 1]:
		_part(Vector3(33, -259, s*58), Vector3(44, 156, 37), FRAME, SHOULDER)
		_part(Vector3(49, -256, s*58), Vector3(17, 137, 31), RUST, SHOULDER)
		for k in 10:
			_part(Vector3(59, -309+k*11, s*58), Vector3(5, 6, 25), STEEL)
	for s: int in [-1, 1]:
		_beam(Vector3(0, 80, s*58), Vector3(0, 395, s*24), 11, IVORY)
		for x in [-25, 25]:
			var p := Vector3(x, -348, s*39)
			_part(p, Vector3(55, 91, 55), STEEL, SHOULDER)
			for k in 5:
				_part(p-Y*(9+k*9), Vector3(57, 6, 57), FRAME, BARREL)
			_part(p-Y*46, Vector3(43, 4, 43), signal_color if stage >= 2 else VOID, BARREL)
	for i in 4:
		var p := Vector3(50+i*15, -204-i*6, 0)
		_part(p, Vector3(17, 132-i*23, 89-i*9), IVORY if i%2 else FRAME)
		_part(p-X*4, Vector3(6, 134-i*23, 91-i*9), signal_color if stage else VOID)
	for z in [-22, 22]:
		_beam(Vector3(97, -231, z), Vector3(157, -244, z), 4, STEEL)


func _choir() -> void:
	# Descending organ pipes, each suspended inside a split, pointed mandorla.
	for s: int in [-1, 1]:
		for i in 4:
			var center := Vector3(s*(157+76*i), 18+35*i, -59*i)
			var h := 342-i*63
			var base := Transform3D(Basis.IDENTITY, center)
			mount = base
			var energy := LILAC if stage == 0 else signal_color
			for end: int in [-1, 1]:
				var root := Y*end*0.22*h
				var tip := Y*end*h
				_beam(root, tip, 61, GLASS, SPIRE)
				_beam(root, Y*end*0.07*h, 59, JADE, SPIRE)
				for j in 6:
					mount = base * Transform3D(Basis(Y, j*TAU/6), Vector3.ZERO)
					var joint := root + Z*42
					_beam(joint, tip, 16, JADE if j%2 else STEEL, SPIRE)
					_beam(joint, Z*31+Y*end*14, 11, GLASS, SHOULDER)
					_beam(joint+Z*6, tip, 4, energy, SPIRE)
					if j%2 == 0:
						_beam(joint, joint+Z*20+Y*end*h*0.42, 11, GLASS, SPIRE)
				mount = base
				for j in 6:
					var d := 68-j*5
					_part(root+Y*end*j*10, Vector3(d, 3, d), energy if j%3 == 0 else STEEL, BARREL)
				_beam(Vector3.ZERO, Y*end*0.15*h, 40, energy, SPIRE)
			for j in 3:
				_part(Y*(j-1)*15, Vector3(89, 3, 89), JADE, BARREL)
			# Thin, nested waveguides frame the suspended crystal without filling the bore.
			for band in 2:
				var r := Basis(Y, (0.54+band*0.85)*s)
				var last := Y*(h*0.36)
				for k in range(1, 33):
					var a := k*TAU/32
					var point := r*Z*(sin(a)*(56-band*9)) + Y*cos(a)*h*0.36
					_beam(last, point, 2.4 if band else 3.8, energy if band else JADE)
					last = point
			if stage > 0:
				for end: int in [-1, 1]:
					if stage == 1 and end == 1:
						continue
					var collar := Y*end*(h*0.49)
					_part(collar, Vector3(85, 21, 85), FRAME, BARREL)
					_part(collar, Vector3(87, 5, 87), energy, BARREL)
					for j in 8:
						var r := Basis(Y, j*TAU/8)
						_part(collar+r*Z*42, Vector3(21, 35, 11), BRASS if stage == 1 else IVORY, BLOCK, r)
			if i < 3:
				for j in 7:
					var p := Y*(j-3)*h*0.18
					_beam(p, Vector3(s*76, 35, -59)+p*0.8, 2 if j%2 else 5, energy if j%2 else GLASS)
