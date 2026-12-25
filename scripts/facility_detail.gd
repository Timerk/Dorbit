extends RefCounted
## Small fittings on the approach faces. All dimensions are metres in hub space.

const Hull := preload("res://scripts/expedition_landmarks.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const INK := Color("0d1421")
const PAINT := Color("ffaf32")
const PORCELAIN := Color("f5f1d8")
const RED := Color("ff293b80")

var yard := Hull.new()


static func decorate(parent: Node3D, map: int, stage: int) -> void:
	var detail := new()
	detail._layout(map, stage)
	var fittings := Node3D.new()
	fittings.name = "FacilityDetail"
	parent.add_child(fittings)
	detail.yard._finish(fittings)
	# Visibility uses the batch centre. Allow for the width of the whole yard.
	for batch: MultiMeshInstance3D in fittings.get_children():
		batch.visibility_range_end = 950
		batch.visibility_range_end_margin = 65
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _layout(map: int, stage: int) -> void:
	yard.stage = stage
	yard.worked = map == 1
	yard.signal_color = [Hull.FIRE, Hull.LAMP, Hull.ICE, RED][stage]
	match map:
		0: _observatories()
		1: _transfer()
		2: _cranes()
		3: _resonators()


# Painted bay numbers with a clipped stencil zero and two approach chevrons.
func _sign(p: Vector3, number: int, trim: Color) -> void:
	yard._part(p, Vector3(17, 9, 1), INK)
	yard._part(p + X*5.1 + Z*0.52, Vector3(6, 8.6, 0.1), trim)
	var face := p + Z*0.62
	for side: int in [-1, 1]:
		yard._part(face - X*4.8 + Y*2.7*side, Vector3(3, 1, 0.12), PORCELAIN)
		yard._part(face - X*4.8 + X*1.6*side, Vector3(1, 5, 0.12), PORCELAIN)
		for j in 2:
			var tip := face + X*(3.25 + j*2.2)
			yard._beam(tip, tip + X*2 + Y*2.8*side, 0.76, INK)
	var digit := face - X*0.15
	if number == 1:
		yard._part(digit, Vector3(1.2, 6.4, 0.12), PORCELAIN)
		yard._beam(digit + Y*2.7, digit - X*1.6 + Y*1.7, 0.78, PORCELAIN)
	else:
		for j in range(-1, 2):
			if number != 4 or j == 0:
				yard._part(digit + Y*j*2.7, Vector3(3.9, 1, 0.12), PORCELAIN)
		for side: int in [-1, 1]:
			var left := (number == 2 and side < 0) or (number == 4 and side > 0)
			var pos := digit + Y*1.5*side + X*(-1.5 if left else 1.5)
			yard._part(pos, Vector3(1, 2.8, 0.12), PORCELAIN)
		if number == 4:
			yard._part(digit + X*1.5 + Y*1.5, Vector3(1, 3, 0.12), PORCELAIN)
	yard._part(p + Y*4.65, Vector3(17.6, 0.4, 1.8), Hull.STEEL)
	yard._part(p + Y*4.4 + Z*0.85, Vector3(7, 0.18, 0.2), yard.signal_color)


func _walkway(p: Vector3, spans: int) -> void:
	var length := spans*3.0
	yard._part(p, Vector3(length, 0.42, 3.2), Hull.FRAME)
	var edge := p + Z*1.53
	for height in [0.48, 1.2]:
		yard._part(edge + Y*height, Vector3(length, 0.1, 0.1), PAINT)
	for i in spans+1:
		var post := edge + X*(i*3 - length*0.5)
		yard._part(post + Y*0.6, Vector3(0.13, 1.32, 0.13), Hull.STEEL)
		if i%3 == 0:
			yard._beam(post - Z*0.3, post - Z*3 - Y*1.7, 0.32, Hull.STEEL)
			yard._part(post + Y*1.35, Vector3(0.25, 0.24, 0.25), yard.signal_color)


func _vent(p: Vector3) -> void:
	yard._part(p, Vector3(7, 5, 0.9), INK)
	for i in 7:
		yard._part(p + Y*(i*0.63-1.9) + Z*0.6, Vector3(6.6, 0.18, 0.8),
			Hull.STEEL, Hull.BLOCK, Basis(X, 0.46))


# Projecting control room with wraparound glazing, a pressure door and card reader.
func _booth(p: Vector3, trim: Color) -> void:
	yard._part(p, Vector3(12, 4.8, 4.2), trim)
	yard._part(p + Y*0.45, Vector3(12.4, 2, 4.5), INK)
	yard._part(p + Y*2.25, Vector3(13, 0.55, 5.2), Hull.STEEL)
	for i in 6:
		var lit := yard.stage != 0 and i != 4
		yard._part(p + Vector3(i*1.5-2.55, 0.45, 2.28), Vector3(1.27, 1.44, 0.15),
			Hull.LAMP if lit else Hull.JADE)
	var door := p + Vector3(-4.65, -0.75, 2.35)
	yard._part(door, Vector3(2, 3.3, 0.4), INK)
	yard._part(door + Z*0.22, Vector3(1.6, 2.9, 0.2), Hull.STEEL)
	yard._part(door + Z*0.35 + Y*0.5, Vector3(1.2, 0.35, 0.1), INK)
	yard._part(door + X*1.18, Vector3(0.24, 0.41, 0.22), yard.signal_color)
	_walkway(p + Vector3(0, -2.55, 3.55), 5)


func _observatories() -> void:
	for i in 4:
		yard.mount = Transform3D(Basis(Z, (6+i*8)*TAU/32), Vector3.ZERO)
		_sign(Vector3(-8, 288, 39.9), i+1, Hull.RUST)
		_vent(Vector3(11, 288, 39.8))
		_booth(Vector3(-7, 268, 41), Hull.RUST)
		for j in 2:
			var line := Vector3(1+j, 269, 40)
			yard._beam(line, line + Y*5, 0.62, Hull.FRAME, Hull.BARREL)
			yard._beam(line, line - X*4, 0.62, Hull.FRAME, Hull.BARREL)
		for j in 3:
			var p := Vector3(5+j*4, 267, 40)
			yard._part(p, Vector3(3.6, 8, 3.6), Hull.STEEL, Hull.BARREL)
			for side: int in [-1, 1]:
				yard._part(p + Y*side*2.65, Vector3(3.8, 0.6, 3.8), Hull.RUST, Hull.BARREL)


func _transfer() -> void:
	for side: int in [-1, 1]:
		yard.mount = Transform3D(Basis.IDENTITY, Vector3(side*85, -201, 28))
		yard._part(Vector3.ZERO, Vector3(52, 18, 6), Hull.FRAME)
		_sign(Vector3(-16, 3, 3.4), 1 if side < 0 else 2, PAINT)
		_booth(Vector3(15, 4, 4.7), PAINT)
		_vent(Vector3(0, 4, 3.3))
		_walkway(Vector3(0, -9, 4.5), 18)
		for j in 6:
			var crate := Vector3(j*8-20, -5.7, 4)
			yard._part(crate, Vector3(7.5, 5.2, 3), Hull.RUST if j%3 else PAINT)
			for rib in 6:
				yard._part(crate + Vector3(rib*1.2-3, 0, 1.5), Vector3(0.3, 5.3, 0.5), Hull.FRAME)
		yard.mount = Transform3D(Basis.IDENTITY, X*289*side)
		for j in 4:
			yard._part(Vector3(0, -89+j*36, 134), Vector3(12, 2, 10), Hull.FRAME)
		for i in 3:
			var line := Vector3(i*3-3, -12, 137)
			yard._beam(line - Y*81, line + Y*46 - Z*2, 2.6, PAINT, Hull.BARREL)
			yard._beam(line + Y*46 - Z*2, line + Y*46 - Z*34, 2.6, PAINT, Hull.BARREL)


func _cranes() -> void:
	for i in 4:
		yard.mount = Transform3D(Basis.IDENTITY, Vector3([-315, -130, 120, 305][i], -76, 136))
		yard._part(Vector3(0, -0.5, 1.6), Vector3(37, 21, 3.8), INK)
		_sign(Vector3(-8, 6, 3.9), i+1, PAINT)
		_vent(Vector3(12, 6, 3.8))
		_booth(Vector3(8, -7, 5.5), PORCELAIN)
		for j in 9:
			yard._part(Vector3(-17+j*1.86, -8, 3.6), Vector3(0.96, 5, 0.35),
				PAINT, Hull.BLOCK, Basis(Z, -0.37))
		# Elevator cage running down the existing crane rails.
		yard._part(Vector3(0, -43, -13), Vector3(13, 14, 11), Hull.FRAME)
		_vent(Vector3(0, -43, -7.3))
		for s: int in [-1, 1]:
			yard._part(Vector3(s*5, -63, -9), Vector3(1, 99, 2), Hull.STEEL)
			yard._part(Vector3(s*5, -43, -7), Vector3(1.4, 12, 1), yard.signal_color)
		_walkway(Vector3(0, -50, -6.4), 5)


func _resonators() -> void:
	for side: int in [-1, 1]:
		for i in 4:
			var center := Vector3(side*(157+76*i), 18+35*i, -59*i)
			var height := 342-i*63
			for end: int in [-1, 1]:
				var p := center + Y*end*height*0.22 + Z*51*(1.0-i*0.14)
				var energy := Hull.LILAC if yard.stage == 0 else yard.signal_color
				# Three bent, tapering arms wind around a raised lens.
				yard.mount = Transform3D(Basis(Z, side*end*0.35), p)
				yard._part(-Z*3, Vector3(25, 7, 25), Hull.JADE, Hull.SHOULDER, Basis(X, PI/2))
				yard._part(Vector3.ZERO, Vector3(22, 6, 22), Hull.GLASS, Hull.SHOULDER, Basis(X, PI/2))
				yard._part(Z*3, Vector3(4, 2, 4), energy, Hull.BARREL, Basis(X, PI/2))
				for j in 3:
					var r := Basis(Z, TAU*j/3)
					var a := r*Y*3 + Z*3
					var b := r*(Y*6 + X*side*3) + Z*4
					var c := r*(Y*5 + X*side*9) + Z*2
					yard._beam(a, b, 0.7, energy)
					yard._beam(b, c, 0.7, energy)
					yard._beam(c, r*(Y*13 + X*side*5) + Z*7, 2.5, Hull.JADE, Hull.SPIRE)
				if yard.stage >= 2 and i < 2:
					var facet := Basis(Y, side*PI/4)
					yard.mount = Transform3D(facet, center + Y*end*height*0.49 + facet*Z*49*(1.0-i*0.14))
					_booth(Vector3.ZERO, Hull.FRAME)
