class_name ExpeditionLandmarks
extends RefCounted
## Local +Z faces the approach. The empty axial bore stays open through every refit.

const FRAME := Color("394659")
const VOID := Color("171f30")
const STEEL := Color("8495a7")
const IVORY := Color("c4cbd0")
const RUST := Color("b24628")
const BRASS := Color("d99642")
# Alpha tags the resonant enamel finish between opaque paint and emitters.
const GLASS := Color("29234cf2")
const JADE := Color("468b9bf2")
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
## Both industrial sectors use the same metre-scale machinery finish.
const ASHFALL := {
	FRAME: Color("343f50"), VOID: Color("171b22"), STEEL: Color("73849d"),
	IVORY: Color("a6a7a4"), RUST: Color("5e3931"), BRASS: Color("79614e"),
}
var ashfall := false
var worked := false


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
	yard.worked = map_id in [1, 2]
	yard.ashfall = map_id == 2
	yard.signal_color = [FIRE, LAMP, ICE, Color("ff263e80")][stage]
	match map_id:
		0: yard._watch()
		1: yard._mine(parent)
		2: yard._dock()
		3: yard._choir()
	yard._finish(parent)
	yard._work_lights(parent, map_id)


# A few local pools of light keep the working faces readable from the
# unlit approach. The depth-tested halos also work without HDR bloom.
func _work_lights(parent: Node3D, map_id: int) -> void:
	var halo := QuadMesh.new()
	var lens := ShaderMaterial.new()
	lens.shader = preload("res://shaders/combat_glow.gdshader")
	halo.material = lens
	for side: int in [-1, 1]:
		for face: int in [-1, 1]:
			var p: Vector3
			var tint := signal_color
			var size := 80.0
			match map_id:
				0:
					p = (X if face == 1 else Y)*side*290 + Z*132
				1:
					p = Vector3(side*223, -16, face*109)
					tint = FIRE if stage != 3 else signal_color
				2:
					p = Vector3(-42 if side == 1 else -104, -220, face*76)
					tint = LAMP if stage == 2 else signal_color
					size = 48.0
				3:
					p = Vector3(side*157, 18, face*82)
					tint = LILAC
					size = 111.0
			var light := OmniLight3D.new()
			light.position = p
			light.omni_range = size*1.35
			light.omni_attenuation = 0.8
			light.light_energy = (8.0 if map_id == 0 else 15.0) * (0.32 if stage == 3 else 1.0)
			light.light_specular = 0.35
			light.light_color = Color(tint, 1.0)
			light.distance_fade_enabled = true
			light.distance_fade_begin = 900
			light.distance_fade_length = 500
			parent.add_child(light)
			var glow := MeshInstance3D.new()
			glow.mesh = halo
			glow.position = p
			glow.scale = Vector3(size, size, 1)
			glow.extra_cull_margin = size*0.5
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glow.set_instance_shader_parameter("tint", Color(tint, 0.4 if stage == 3 else 0.84))
			glow.set_instance_shader_parameter("star", true)
			parent.add_child(glow)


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
			for x: int in [-315, -130, 120, 305]:
				for side: int in [-1, 1]:
					result.append(_bounds(Vector3(x, -202, side * 119), Vector3(39, 271, 44)))
					result.append(_bounds(Vector3(x, -76, side * 88), Vector3(45, 28, 72)))
		3:
			for side: int in [-1, 1]:
				for i in 4:
					result.append(_bounds(Vector3(side * (157 + 76 * i), 18 + 35 * i, -59 * i),
						Vector3(60, 690 - 126 * i, 75)))
		SectorMaps.LAST_LIGHT:
			# The open centre carries the rescue route. Solid sections cover the
			# keel, gantries, command deck and the two ranks of suspended boats.
			for side: int in [-1, 1]:
				result.append(_bounds(Y * side * 260, Vector3(166, 115, 1060)))
				result.append(_bounds(X * side * 210, Vector3(42, 42, 850)))
				for row in 2:
					var root := Vector3(157 * side, 147 + row * 96, 263 - 526 * row)
					result.append(_bounds(root + X * side * 345, Vector3(760, 56, 96)))
					for slot in 7:
						if row == 0 and slot == (5 if side > 0 else 2):
							continue
						var drop := 65.0 + 34.0 * ((slot + row) % 3)
						result.append(_bounds(root + Vector3(side * (157 + slot * 82), -drop - 80, 0), Vector3(58, 174, 58)))
			result.append(_bounds(Vector3(0, 368, 167), Vector3(140, 108, 341)))
			for bay in 3:
				var radius := 240.0 if bay == 1 else 208.0
				for i in 16:
					var angle := TAU * i / 16
					var p := Vector3(cos(angle) * radius, sin(angle) * radius, (bay - 1) * 405)
					result.append(_bounds(p, Vector3(69, 69, 74)))
	return result


# The working frame lets each assembly use simple coordinates, including its details.
func _part(p: Vector3, size: Vector3, paint: Color, shape := BLOCK, rot := Basis.IDENTITY) -> void:
	if ashfall:
		paint = ASHFALL.get(paint, paint)
	batches[shape].append([mount * Transform3D(rot.scaled_local(size), p), paint])


func _beam(a: Vector3, b: Vector3, width: float, paint: Color, shape := BLOCK) -> void:
	_part((a + b) * 0.5, Vector3(width, a.distance_to(b), width), paint,
		shape, Basis(Quaternion(Y, a.direction_to(b))))


func _finish(parent: Node3D) -> void:
	var surface := ShaderMaterial.new()
	if worked:
		surface.shader = preload("res://shaders/patrol_works.gdshader")
		SurfaceKit.apply(surface)
		if ashfall:
			surface.set_shader_parameter("dust_color", Color("60585a"))
	else:
		surface.shader = preload("res://shaders/expedition_panel.gdshader")
		surface.set_shader_parameter("panels", load("res://assets/sector/gantry-panel-albedo.png"))
		surface.set_shader_parameter("weather", load("res://assets/sector/freighter-panel-albedo.png"))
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
			# Torn pressure bulkhead, sheared conduits and a surviving airlock.
			var end := -1 if i in [5, 20] else 1
			var breach := Vector3(end*27, 278, 0)
			_part(breach, Vector3(3, 37, 55), STEEL)
			_part(breach + X*end*2, Vector3(2, 31, 47), VOID)
			for k in 5:
				var duct := breach + Vector3(end*3, 5*sin(k*2.7), k*9-18)
				var axis := Basis(Z, -end*PI/2)
				_part(duct, Vector3(8, 6, 8), BRASS if k == 1 else FRAME, BARREL, axis)
				_part(duct+X*end*3, Vector3(6, 1, 6), VOID, BARREL, axis)
				_beam(duct, duct + Vector3(end*(7+k*3), k*3-5, k%3), 2, RUST, BARREL)
			var sign_x := end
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
						_part(p + X*(9*k-18), Vector3(8, 17, 6), Color("253e74"))


func _dish() -> void:
	_part(Y*290, Vector3(102, 139, 113), FRAME, SHOULDER)
	for s: int in [-1, 1]:
		_part(Vector3(46*s, 291, -10), Vector3(24, 154, 87), IVORY, SHOULDER)
		_part(Vector3(47*s, 282, -10), Vector3(27, 21, 94), RUST)
		_beam(Vector3(38*s, 282, -41), Vector3(38*s, 282, -132), 9, STEEL)
		_part(Vector3(38*s, 282, -132), Vector3.ONE*8, signal_color)
	# Backplane cooling drums and service feeds behind the reflector.
	for j in 3:
		var drum := Vector3(j*26-26, 291, -55)
		_part(drum, Vector3(22, 92, 23), STEEL if j == 1 else VOID, BARREL)
		for y in [-32, -25, 25, 32]:
			_part(drum + Y*y, Vector3(24, 3, 25), BRASS if j == 1 else FRAME, BARREL)
		_part(drum-Z*12, Vector3(6, 37, 3), FRAME)
		_part(drum-Z*14, Vector3(2, 28, 1), signal_color)
	var base := mount
	mount *= Transform3D(Basis(X, PI/2), Y*290 + Z*47)
	_part(Vector3.ZERO, Vector3(49, 15, 49), VOID, BARREL)
	_part(Y*9, Vector3(32, 6, 32), STEEL, BARREL)
	_part(Y*13, Vector3(25, 3, 25), VOID, BARREL)
	for i in 24:
		var arm := Basis(Y, i*TAU/24)
		var next := Basis(Y, (i+1)*TAU/24)
		var edge := X*64 + Y*27
		var broken := stage < 2 and (i == 5 or (stage == 0 and i in [6, 15, 16, 17]))
		_beam(arm*(X*10 + Y*4), arm*edge, 2.4, BRASS if i%6 == 0 else FRAME)
		_beam(arm*edge, next*edge, 5, FRAME)
		_beam(arm*(edge+Y*2.6), next*(edge+Y*2.6), 1.4, signal_color if i%6 == 0 else STEEL)
		if not broken:
			# Three annuli follow a parabola. The radial seams converge on the feed.
			var panel := Basis(Y, (i+0.5)*TAU/24)
			for j in 3:
				var r := 19.0 + j*17.0
				var slope := atan(r*0.0105)
				var center := X*r + Y*(6.5 + 0.00525*r*r)
				var finish := Color("778ca4") if j == 0 else IVORY if j == 1 else STEEL
				_part(panel*center, Vector3(16.6/cos(slope), 2.4, r*0.25), finish, BLOCK, panel*Basis(Z, slope))
		if i%6 == 0:
			_beam(arm*edge, Y*75, 2.8, FRAME)
			_beam(arm*(edge-X*6), Y*65, 1.3, BRASS)
			_part(arm*edge, Vector3(7, 8, 9), RUST, BLOCK, arm)
	_part(Y*38, Vector3(7, 62, 7), VOID, BARREL)
	_part(Y*70, Vector3(17, 18, 17), FRAME, SHOULDER)
	for j in 4:
		_part(Y*(65+j*4), Vector3(18-j, 1.7, 18-j), STEEL if j%2 else BRASS, BARREL)
	_part(Y*80, Vector3(12, 4, 12), VOID, BARREL)
	_part(Y*83, Vector3(8, 3, 8), signal_color, BARREL)
	mount = base


# One jaw spans the ore body from the lower collection drum to the ram.
func _clamp(index: int) -> void:
	var hinge := Vector3(0, -100, 125)
	var pad := Vector3(0, -42, 121)
	var axis := Basis(Z, PI/2)
	_beam(Vector3(0, -201, 49), hinge, 23, FRAME)
	_beam(hinge, pad, 27, RUST if index%3 else BRASS)
	_beam(pad, pad - Z*61, 34, VOID, SHOULDER)
	_part(pad-Z*31, Vector3(53, 48, 18), STEEL, BLOCK, Basis(X, -0.16))
	for s: int in [-1, 1]:
		var piston := hinge + X*s*17
		var foot := Vector3(s*10, -184, 60)
		_beam(foot, foot.lerp(piston, 0.63), 10, BRASS, BARREL)
		_beam(foot.lerp(piston, 0.63), piston, 6, STEEL, BARREL)
		_beam(piston, pad + X*s*17, 7, FRAME)
	for joint in [hinge, pad]:
		_part(joint, Vector3(38, 42, 38), VOID, BARREL, axis)
		_part(joint, Vector3(29, 46, 29), STEEL, BARREL, axis)
		_part(joint, Vector3(16, 48, 16), BRASS, BARREL, axis)
	for k in 5:
		_part(Vector3(0, -54-k*9, 139), Vector3(24, 4, 5), STEEL if k%2 else BRASS)


func _mine(parent: Node3D) -> void:
	# Two ore bodies held by a common processing trestle.
	for s: int in [-1, 1]:
		mount = Transform3D.IDENTITY
		_truss(Vector3(-286, -201, s*26), Vector3(286, -201, s*26), Y*22, 24, BRASS)
		_beam(Vector3(-286, -201, s*16), Vector3(286, -201, s*16), 19, FRAME, BARREL)
		for j in 17:
			var rail := Vector3(j*26-208, -185, s*30)
			_part(rail, Vector3(24, 8, 7), FRAME)
			_part(rail+Z*s*4, Vector3(15, 2, 1), signal_color if stage else RUST)
			if j%4 == 0:
				# Open runs between covered track switches expose moving skips.
				_part(rail+Y*43-Z*s*13, Vector3(39, 5, 37), STEEL)
				for edge in [-16, 16]:
					_beam(rail+X*edge+Z*s*4, rail+X*edge+Y*43+Z*s*4, 4, BRASS)
				_part(rail+Y*43+Z*s*6, Vector3(30, 2, 1), LAMP)
			_part(rail-Y*37, Vector3(25, 9, 8), VOID if j%4 else STEEL)
		var rock := OuterPatrol.physical_rock(1+s, 1.0)
		rock.position = Vector3(s*289, -65, 0)
		rock.scale = Vector3(148, 138, 138)
		rock.rotation = Vector3(0.12, s*1.1, 0.1)
		parent.add_child(rock)
		var base := Transform3D(Basis.IDENTITY, X*s*289)
		mount = base
		# Paired cutting heads line up with the work lights at the ore face.
		for face in [-1, 1]:
			var tool_head := Vector3(-s*66, -16, face*109)
			var elbow := Vector3(-s*59, 23, face*99)
			_beam(Vector3(-s*48, 61, face*85), elbow, 15, FRAME)
			_beam(elbow, tool_head, 10, STEEL, BARREL)
			_beam(elbow+X*6, tool_head+X*6, 4, BRASS, BARREL)
			_part(elbow, Vector3(22, 16, 22), BRASS, SHOULDER)
			_beam(tool_head, tool_head-Z*face*50, 11, RUST, SHOULDER)
			_part(tool_head+Y*6, Vector3(16, 9, 16), VOID, BARREL)
			_part(tool_head, Vector3(9, 6, 9), FIRE, BARREL)
		_part(-Y*209, Vector3(121, 106, 121), FRAME, SHOULDER)
		_part(-Y*235, Vector3(124, 19, 124), BRASS, BARREL)
		for i in 12:
			mount = base * Transform3D(Basis(Y, i*TAU/12), Vector3.ZERO)
			_part(Vector3(0, -202, 56), Vector3(22, 38, 16), STEEL, SHOULDER)
			_part(Vector3(0, -195, 65), Vector3(14, 8, 3), VOID)
			if i%2 == 0:
				_clamp(i)
		mount = base
		for step in 5:
			var width := 210 - step*26
			_part(Y*(50+step*17), Vector3(width, 20, width), FRAME if step%2 else STEEL, BARREL)
			_part(Y*(57+step*17), Vector3(width+1, 2, width+1), FIRE if stage < 2 else signal_color, BARREL)
		for i in 12:
			mount = base * Transform3D(Basis(Y, i*TAU/12), Vector3.ZERO)
			_part(Vector3(0, 52, 97), Vector3(42, 42, 23), BRASS if i%3 else IVORY, SHOULDER)
			if i%2 == 0:
				_beam(Vector3(0, 48, 96), Vector3(0, -38, 135), 19, FRAME)
				_part(Vector3(0, -34, 127), Vector3(29, 47, 31), RUST, SHOULDER)
				_part(Vector3(0, 52, 110), Vector3(34, 12, 4), VOID)
				_part(Vector3(0, 52, 113), Vector3(26, 3, 2), LAMP)
				# Stepped condensers drain from the extraction head.
				for side in [-1, 1]:
					var vent := Vector3(15*side, 77, 95)
					_beam(vent-Y*11, vent-Z*51+Y*48, 9, FRAME, BARREL)
					_beam(vent-Y*11+Z*6, vent-Z*45+Y*48, 4, BRASS, BARREL)
				for k in 5:
					_part(Vector3(0, 75+k*7, 94-k*6), Vector3(23, 3, 14), STEEL)
			else:
				_part(Vector3(0, 49, 109), Vector3(31, 31, 7), FRAME)
				for k in 6:
					_part(Vector3(0, 39+k*4, 113), Vector3(27, 2, 5), STEEL, BLOCK, Basis(X, 0.45))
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
				_part(Z*33+Y*248, Vector3(35, 23, 24), FRAME)
				_part(Z*45+Y*248, Vector3(31, 10, 4), VOID)
				for port in 5:
					_part(Vector3(port*6-12, 248, 48), Vector3(4, 4, 1), LAMP if port%3 else STEEL)
				_part(Z*33+Y*260, Vector3(35, 4, 27), IVORY)
				_part(Z*35+Y*263, Vector3(17, 2, 12), signal_color)
				_beam(Z*58+Y*111, Z*32+Y*240, 14, VOID, BARREL)
				for j in 3:
					var belt := Vector3(0, 136+j*34, 55-j*7)
					_part(belt, Vector3(32, 6, 20), RUST if j == 1 else STEEL)
				if s < 0:
					_part(Vector3(0, 185, 49), Vector3(33, 65, 12), FRAME)
					for j in 8:
						_part(Vector3(0, 158+j*8, 56), Vector3(36, 4, 11), STEEL, BLOCK, Basis(X,-0.36))
		mount = base
		_part(Y*179, Vector3(28, 131, 28), VOID, BARREL)
		for j in 8:
			var y := 126+j*11
			_part(Y*y, Vector3(33, 4, 33), LILAC if stage == 0 else signal_color, BARREL)
		if stage > 0 and s > 0:
			_part(Y*265, Vector3(50, 23, 50), FRAME, SHOULDER)
			for j in 3:
				var flue := Vector3(j*15-15, 278, 0)
				_part(flue, Vector3(11, 48-j*9, 11), STEEL, BARREL)
				_part(flue+Y*(23-j*4.5), Vector3(13, 4, 13), RUST, BARREL)
				_part(flue+Y*(25-j*4.5), Vector3(8, 2, 8), VOID, BARREL)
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
			_part(foot + Z*s*31, Vector3(46, 13, 6), VOID)
			for k in 5:
				_part(foot + Vector3(k*9-18, 0, s*35), Vector3(6, 6, 3), signal_color if stage and k == 1 else STEEL)
		for x: int in [-315, -130, 120, 305]:
			var p := Vector3(x, -326, 119*s)
			_truss(p, p+Y*249, X*16, 13, BRASS)
			_part(p+Y*67, Vector3(44, 149, 45), FRAME, SHOULDER)
			for k in 6:
				_part(p+Y*(26+k*19)+Z*s*22, Vector3(33, 12, 5), STEEL)
			_part(p+Y*191-Z*s*8, Vector3(12, 118, 15), RUST)
			var boom := p+Y*250-Z*s*29
			_part(boom, Vector3(43, 26, 93), BRASS if x < 0 else STEEL)
			for edge in [-1, 1]:
				_part(boom+X*edge*21, Vector3(3, 17, 81), FRAME)
				for k in 7:
					_part(boom + Vector3(edge*23, 0, 10*k-30), Vector3(3, 13, 6), BRASS if k%4 else STEEL, BLOCK, Basis(X, -0.3))
			_part(boom+Y*14, Vector3(38, 4, 74), VOID)
			for k in 6:
				_part(boom+Vector3(0, 17, k*11-29), Vector3(33, 3, 8), STEEL)
			_part(p+Y*250-Z*s*75, Vector3(34, 22, 13), IVORY)
			_part(p+Y*264, Vector3(13, 5, 13), signal_color)
			for j in 5:
				_part(p+Y*250-Z*s*(j*12+4), Vector3(45, 16, 8), FRAME)
				_part(p+Y*250-Z*s*(j*12+4), Vector3(46, 9, 4), STEEL)
			_part(p+Y*249+Z*s*18, Vector3(32, 18, 5), VOID)
			_part(p+Y*249+Z*s*21, Vector3(24, 3, 3), signal_color)
			var trolley := p+Y*244-Z*s*61
			var loaded := x == 120 and s == 1 and stage > 0
			if loaded:
				# Extend the cross rail to swing the salvaged panel into the light.
				var end := trolley - X*75 - Y*39 + Z*26
				var joint := trolley.lerp(end, 0.6)
				_truss(trolley, joint, Y*6, 4, BRASS)
				_truss(joint, end, Y*6, 2, BRASS)
				_part(joint, Vector3(7, 17, 7), FRAME)
				_beam(p+Y*206, end, 5, STEEL)
				trolley = end
				_part(trolley, Vector3(28, 16, 27), FRAME)
				_part(trolley+Z*14, Vector3(22, 5, 2), LAMP)
			var hook := trolley - Y*(24.0 if loaded else 52.0-(x%71)*0.46)
			_beam(p+Y*205, p+Y*239-Z*s*46, 6, STEEL)
			for offset in [-9, 9]:
				_beam(trolley+X*offset, hook+X*offset, 1.7, STEEL)
			_part(hook, Vector3(28, 12, 14), BRASS, SHOULDER)
			_part(hook-Y*6, Vector3(22, 4, 12), VOID)
			for j in [-1, 1]:
				_beam(hook+X*j*10, hook+Vector3(j*13,-14,-s*6), 4, STEEL)
			if loaded:
				_suspended_hull(hook)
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
				if k in [5, 7, 8]:
					# Recessed service deck. The overhead lip and floor frame the open bay.
					_part(p-Z*s*4, Vector3(58, 38, 16), VOID)
					for side in [-1, 1]:
						_part(p+X*side*24, Vector3(9, 38, 43), STEEL)
						_part(p+X*side*19+Z*s*14, Vector3(2, 34, 3), LAMP if stage else BRASS)
					for j in 3:
						var crate := p+Vector3(11, j*11-11, s*9)
						_part(crate, Vector3(13, 10, 13), RUST if j == 2 else BRASS)
						_part(crate+Z*s*7, Vector3(9, 7, 1), FRAME)
				else:
					_part(p, Vector3(72*radius, 36, 36*radius), IVORY if k in [2,3,4,9] else STEEL, SHOULDER)
					_part(p+Z*s*17*radius, Vector3(19*radius, 32, 4), VOID)
					for j in 6:
						_part(p+Z*s*20*radius+Y*(j*5-12), Vector3(4, 2, 2), LAMP if stage == 2 and j%4 else FRAME)
					for side in [-1,1]:
						var chine := p+Vector3(side*25*radius, -3, s*12*radius)
						_part(chine, Vector3(13*radius, 42, 10), RUST if k < 2 else FRAME, BLOCK, Basis(X,s*0.14))
			else:
				_beam(p-X*25*radius, p+X*25*radius+Y*38, 5, RUST)
			if plated:
				_part(Vector3(s*47*radius, y, 0), Vector3(16, 37, 91*radius), STEEL if k%3 else FRAME)
				for j in 3:
					_part(Vector3(s*55*radius, y+j*10-10, 0), Vector3(5, 6, 67*radius), VOID)
			else:
				_beam(Vector3(s*48*radius,y,0), Vector3(s*47*radius,y+36,0), 6, FRAME)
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
			_part(p-Y*46, Vector3(43, 4, 43), VOID, BARREL)
			_part(p-Y*49, Vector3(35, 3, 35), signal_color if stage >= 2 else RUST, BARREL)
			_part(p-Y*51, Vector3(29, 4, 29), VOID, BARREL)
			_part(p-Y*54, Vector3(12, 7, 12), STEEL, SHOULDER)
	# In this frame -X is dorsal, toward the overhead cranes.
	mount = mount * Transform3D(Basis(Y, PI), Vector3.ZERO)
	for i in 4:
		var p := Vector3(50+i*15, -204-i*6, 0)
		_part(p, Vector3(17, 132-i*23, 89-i*9), IVORY if i%2 else FRAME)
		_part(p-X*4, Vector3(8, 134-i*23, 91-i*9), VOID)
		for s in [-1, 1]:
			for j in 12-i*2:
				_part(p+Vector3(-4, 10*j-55+i*10, s*(46-i*4.5)), Vector3(4, 6, 2), LAMP if stage and j%5 else FRAME)
	for z in [-22, 22]:
		_beam(Vector3(97, -231, z), Vector3(140, -244, z), 4, STEEL)
		_part(Vector3(140,-244,z),Vector3(5,5,5), FIRE)


# A cutaway hull panel suspended from the forward hoist. The uneven
# inner rib ends and open window sockets show where it was torn loose.
func _suspended_hull(hook: Vector3) -> void:
	var base := mount
	mount = Transform3D(Basis(Z, -0.22), hook-Y*31)
	for s in [-1, 1]:
		_beam(mount.affine_inverse()*(hook-Y*9), X*s*37+Y*11, 1.3, STEEL, BARREL)
	for i in 7:
		var p := X*(i-3)*14
		_part(p, Vector3(13.5, 23, 12), RUST if i in [0,6] else IVORY, SHOULDER)
		_part(p+Z*6, Vector3(14, 8, 3), VOID)
		_part(p+Z*8, Vector3(9, 4, 1), LAMP if i in [3,4] else FRAME)
		_part(p+Y*10, Vector3(13, 4, 15), RUST if i<3 else FRAME)
		_beam(p-Y*10, p+Vector3(3,-14-i*i%9,-4), 4, FRAME)
	mount = base


func _choir() -> void:
	# Descending organ pipes, each suspended inside a split, pointed mandorla.
	for s: int in [-1, 1]:
		for i in 4:
			var center := Vector3(s*(157+76*i), 18+35*i, -59*i)
			var h := 342-i*63
			var base := Transform3D(Basis.IDENTITY, center)
			mount = base
			var energy := LILAC if stage == 0 else signal_color
			if i > 0:
				energy = Color(energy * 0.56, energy.a)
			var scale := 1.0-i*0.14
			# Narrow satellite reeds leave daylight between the two lead voices.
			# Heights and socket centres stay aligned with the pulse animation.
			var shell := JADE if i == 0 else Color("24243f")
			for end: int in [-1, 1]:
				var root := Y*end*0.22*h
				var tip := Y*end*h
				_beam(root, tip, 63*scale, GLASS if i == 0 else shell, SPIRE)
				_beam(root, Y*end*0.07*h, 59*scale, shell, SPIRE)
				for j in 6:
					mount = base * Transform3D(Basis(Y, j*TAU/6), Vector3.ZERO)
					var joint := root + Z*(42*scale)
					_beam(joint, tip, 16*scale, shell if j%2 or i > 0 else JADE, SPIRE)
					_beam(joint, Z*(31*scale)+Y*end*14, 11*scale, GLASS if i == 0 else shell, SHOULDER)
					_beam(joint+Z*6, tip, 4*scale, energy if i == 0 or j%3 == 0 else shell, SPIRE)
					if j%2 == 0:
						_beam(joint, joint+Z*20+Y*end*h*0.42, 11, GLASS, SPIRE)
				mount = base
				for j in 6:
					var d := (68-j*5)*scale
					_part(root+Y*end*j*10, Vector3(d, 3, d), energy if j == 0 else shell, BARREL)
				_beam(Vector3.ZERO, Y*end*0.15*h, 40*scale, energy, SPIRE)
			for j in 3:
				_part(Y*(j-1)*15, Vector3(89*scale, 3, 89*scale), shell, BARREL)
			# Thin, nested waveguides frame the suspended crystal without filling the bore.
			for band in (2 if i == 0 else 1):
				var r := Basis(Y, (0.54+band*0.85)*s)
				var last := Y*(h*0.36)
				for k in range(1, 33):
					var a := k*TAU/32
					var point := r*Z*(sin(a)*(56-band*9)*scale) + Y*cos(a)*h*0.36
					_beam(last, point, 2.4 if band else 3.8, energy if band else shell)
					last = point
			if stage > 0:
				for end: int in [-1, 1]:
					if stage == 1 and end == 1:
						continue
					var collar := Y*end*(h*0.49)
					_part(collar, Vector3(83*scale, 19, 83*scale), FRAME, BARREL)
					_part(collar, Vector3(86*scale, 3, 86*scale), energy, BARREL)
					for j in 8:
						var r := Basis(Y, j*TAU/8)
						var pad := collar+r*Z*(41*scale)
						var armor := IVORY if i == 0 and j%2 == 0 else STEEL if i == 1 else FRAME
						_part(pad, Vector3(19*scale, 31-i*4, 9), BRASS if stage == 1 else armor, SHOULDER, r)
						_part(pad+r*Z*4, Vector3(10*scale, 17-i*2, 3), VOID, BLOCK, r)
						if j%2 == 0:
							_part(pad+r*Z*6, Vector3(3, 11, 2), energy, BLOCK, r)
			if i < 3:
				for j: int in [-1, 0, 1]:
					var p := Y*j*h*0.39
					_beam(p, Vector3(s*76, 35, -59)+p*0.8, 2 if j == 0 else 5, energy if j == 0 else GLASS)
			if i == 0:
				_iris(energy, s)


# A suspended violet core, visible from both sides of the lead resonators.
func _iris(energy: Color, side: int) -> void:
	for end in [-1, 1]:
		var base := mount
		mount *= Transform3D(Basis(X, end*PI/2), Z*end*39)
		_part(Y*5, Vector3(79, 24, 79), GLASS, SHOULDER)
		_part(Y*17, Vector3(54, 6, 54), VOID, BARREL)
		_part(Y*21, Vector3(43, 3, 43), energy, BARREL)
		_part(Y*23, Vector3(36, 4, 36), GLASS, BARREL)
		_part(Y*32, Vector3(28, 18, 28), LILAC, SPIRE)
		for j in 12:
			var r := Basis(Y, j*TAU/12)
			var root := r*X*35
			var tip := r*Vector3(48, 31, side*19)
			_beam(root, tip, 12, JADE, SPIRE)
			_beam(root+Y*8, tip+Y*3, 3, energy, SPIRE)
			_part(r*X*29+Y*18, Vector3(6, 6, 9), STEEL, BLOCK, r)
		mount = base
