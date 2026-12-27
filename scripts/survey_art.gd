class_name SurveyArt
extends RefCounted
## Site coordinates are relative to the principal object, behind the sampling point.
## Reuse the sector landmarks' instancing, panel shader and palette.

const Kit := preload("res://scripts/expedition_landmarks.gd")
const ORIGIN := ExpeditionSites.ART_OFFSET
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const DARK := Kit.VOID
const FRAME := Kit.FRAME
const ALLOY := Color("a6b0b4")
const COPPER := Color("ad663d")
const STEEL := Kit.STEEL
const WHITE := Kit.IVORY
const ORANGE := Kit.BRASS
const RED := Kit.RUST
const CYAN := Kit.ICE
const AMBER := Kit.LAMP
const HOT := Kit.FIRE
const VIOLET := Kit.LILAC
const JADE := Kit.JADE
const INDIGO := Kit.GLASS
const TUBE := Kit.BARREL
const TAPER := Kit.SHOULDER
const TIP := Kit.SPIRE

var kit := Kit.new()


static func build(parent: Node3D, map_id: int, slot: int, visuals: bool) -> void:
	SurveyArt.new()._hull(parent, map_id * 4 + slot)
	if visuals:
		decorate(parent, map_id, slot)


static func decorate(parent: Node3D, map_id: int, slot: int) -> void:
	var art := SurveyArt.new()
	var id := map_id * 4 + slot
	art.kit.mount.origin = ORIGIN
	art.kit.worked = map_id in [1, 2]
	art.kit.ashfall = map_id == 2
	match id:
		0: art._boats()
		1: art._tooth()
		2: art._dish()
		3: art._garden()
		4: art._drill()
		5: art._sieve()
		6: art._habitat()
		7: art._geode(parent)
		8: art._bridge()
		9: art._crane()
		10: art._drone()
		11: art._tug()
		12:
			Frontier.spindles(parent, [AABB(ORIGIN - Vector3(15, 71, 15), Vector3(30, 142, 30))])
			art._spire()
		13:
			var chimes: Array[AABB] = []
			for i in 4:
				var half := Vector3(7, 32 - i * 3, 7)
				chimes.append(AABB(ORIGIN + art._chime_pos(i) - half, 2 * half))
			Frontier.spindles(parent, chimes)
			art._chimes()
		14: art._splice()
		15: art._lens(parent)
		28: art._sick_bay()
		29: art._condenser()
		30: art._mail_boat()
		31: art._bell()
	art.kit._finish(parent)


# Fragments of a projected recording. The missing sectors of each band
# expose the floating inner assembly from every direction of approach.
static func memory(parent: Node3D) -> void:
	var model := Kit.new()
	for i in 3:
		var frame := Basis(Z, TAU * i / 3.0) * Basis(X, 0.9)
		for j in 28:
			var arc := frame * Basis(Y, TAU * (j + i*7) / 36.0)
			var radius := 10 + i * 2
			model._part(arc * Z * radius, Vector3(radius * 0.14, 0.55, 0.5), AMBER if j % 4 else HOT, Kit.BLOCK, arc)
			if j%3 == 0:
				model._part(arc * Z * (radius-1), Vector3(0.5, 0.6, 1.5+j%4), HOT, Kit.BLOCK, arc)
		for s: int in [-1, 1]:
			var p := frame * Z * 4 * s
			model._beam(p, frame * Y * 8 * s, 2.7, COPPER, TIP)
			model._beam(p, -frame.y * 6 * s, 1.4, HOT, TIP)
	model._part(Vector3.ZERO, Vector3(5, 7, 5), AMBER, TAPER)
	model._finish(parent)


static func relay(parent: Node3D) -> void:
	var art := SurveyArt.new()
	art._arch()
	art.kit._finish(parent)


const BOATS := [Vector3(-36, 16, -12), Vector3(-9, -9, 20), Vector3(29, 6, 1), Vector3(44, -20, -32)]
const ROCKS := [
	Vector3(-32, 0, 0), Vector3(32, 0, 0), Vector3(0, 32, -4), Vector3(0, -32, 3),
	Vector3(0, 0, -31), # Back of the cavity.
]


func _hull(parent: Node3D, id: int) -> void:
	var body := StaticBody3D.new()
	body.position = ORIGIN
	parent.add_child(body)
	match id:
		0:
			for p in BOATS:
				_sphere(body, p, 11)
		1:
			_box(body, -Y*24, Vector3(63, 24, 35))
			_box(body, Y*9, Vector3(32, 47, 25))
		2:
			_box(body, -Z*5, Vector3(61, 61, 12))
			_box(body, -Y*31-Z*19, Vector3(19, 51, 17))
			_sphere(body, Z*27, 6)
		3:
			_box(body, -Y*15, Vector3(87, 12, 39))
			_box(body, Y*3, Vector3(81, 26, 30))
		4:
			_box(body, Y*16, Vector3(38, 42, 37))
			_box(body, -Y*26, Vector3(21, 44, 21))
		5:
			for s in [-1, 1]:
				_box(body, X*32*s, Vector3(15, 44, 35))
				_box(body, Y*32*s, Vector3(44, 15, 35))
		7:
			for p in ROCKS:
				_sphere(body, p, 25)
		6:
			for i in 3:
				_box(body, X*(i-1)*26, Vector3(20, 51, 21))
			_box(body, -Z*14, Vector3(86, 13, 11))
		8:
			_box(body, Y*9, Vector3(85, 24, 33))
			_box(body, -Y*15, Vector3(36, 29, 31))
		9:
			_box(body, -X*36-Y*5, Vector3(18, 83, 17))
			_box(body, Y*32, Vector3(121, 13, 14))
			_box(body, X*39-Y*11, Vector3(17, 15, 11))
		10:
			_box(body, Z*5, Vector3(34, 24, 37))
			_box(body, -X*9-Z*6, Vector3(80, 8, 19))
		11:
			_box(body, Z*7, Vector3(34, 29, 56))
			for side in [-1, 1]:
				_box(body, X*side*30, Vector3(20, 20, 65))
		12:
			_box(body, Vector3.ZERO, Vector3(22, 111, 21))
			for side in [-1, 1]:
				_box(body, X*side*21+Y*12, Vector3(10, 52, 10))
		13:
			for i in 4:
				_box(body, _chime_pos(i), Vector3(11, 64-i*6, 11))
		14:
			for side in [-1, 1]:
				_box(body, X*side*42, Vector3(29, 33, 33))
			_box(body, Vector3.ZERO, Vector3(57, 14, 14))
		15:
			_sphere(body, Vector3.ZERO, 23)
		28:
			_box(body, Vector3.ZERO, Vector3(90, 29, 34))
		29:
			for i in 3:
				_box(body, X * (i - 1) * 28, Vector3(21, 60 - i * 8, 22))
		30:
			_box(body, Vector3.ZERO, Vector3(65, 24, 50))
		31:
			_box(body, Y * 6, Vector3(53, 56, 16))


func _box(body: StaticBody3D, p: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_attach(body, p, shape)


func _sphere(body: StaticBody3D, p: Vector3, radius: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	_attach(body, p, shape)


func _attach(body: StaticBody3D, p: Vector3, shape: Shape3D) -> void:
	var collider := CollisionShape3D.new()
	collider.position = p
	collider.shape = shape
	body.add_child(collider)


func _part(p: Vector3, size: Vector3, color: Color, profile := Kit.BLOCK, rot := Basis.IDENTITY) -> void:
	kit._part(p, size, color, profile, rot)


func _rod(a: Vector3, b: Vector3, width: float, color: Color, profile := TUBE) -> void:
	kit._beam(a, b, width, color, profile)


func _ring(p: Vector3, radius: float, width: float, depth: float, color: Color,
		rot := Basis.IDENTITY, count := 24) -> void:
	for i in count:
		var r := rot * Basis(Z, TAU*i/count)
		_part(p+r*Y*radius, Vector3(2*radius*tan(PI/count), width, depth), color, Kit.BLOCK, r)


# Keep small fittings in the same four instanced meshes as the large silhouettes.
func _vent(p: Vector3, width: float, count: int, r := Basis.IDENTITY) -> void:
	_part(p, Vector3(width + 1.2, count * 1.5 + 0.6, 1.6), DARK, Kit.BLOCK, r)
	for i in count:
		var step := (i - (count - 1) * 0.5) * 1.5
		_part(p + r * (Y*step + Z), Vector3(width, 0.6, 1.1), STEEL, Kit.BLOCK, r * Basis(X, -0.5))


func _port(p: Vector3, normal: Vector3, diameter: float, center: Color) -> void:
	_rod(p - normal, p + normal, diameter, FRAME)
	_rod(p + normal, p + normal*2, diameter*0.9, ALLOY, TAPER)
	_rod(p + normal*2, p + normal*2.4, diameter*0.61, DARK)
	_rod(p + normal*2.4, p + normal*2.7, diameter*0.38, center)


func _mast(p: Vector3, height: float) -> void:
	_rod(p, p+Y*4, 3.8, FRAME, TAPER)
	_rod(p+Y*4, p+Y*height, 0.8, STEEL)
	_part(p+Y*(height*0.75), Vector3(3.5, 0.8, 1), ALLOY)
	_part(p+Y*height, Vector3.ONE*1.35, HOT)


# Curved conduits on human equipment, tapering veins on Sylith structures.
func _curve(a: Vector3, control: Vector3, b: Vector3, width: float, paint: Color,
		taper := false, steps := 6) -> void:
	var p := a
	for i in range(1, steps+1):
		var t := float(i)/steps
		var q := a.lerp(control, t).lerp(control.lerp(b, t), t)
		var thickness := width * (1.1 - t*0.85 if taper else 1.0)
		var joint := p.direction_to(q)*thickness*0.12
		_rod(p-joint, q+joint, thickness, paint, TAPER if taper else TUBE)
		p = q


func _arch() -> void:
	# Two exposed flux rails and a continuous lattice behind spaced shield plates.
	for i in range(-10, 11):
		var r := Basis(Z, TAU*i/32)
		var foot := absi(i) >= 9
		var node := i%4 == 0 or foot
		kit.mount = Transform3D(r, r*Y*57)
		_part(Vector3.ZERO, Vector3(11.25, 8, 13), FRAME)
		_part(-Y*5, Vector3(10.3, 3, 16), DARK)
		_part(-Y*6.6, Vector3(9.4, 0.7, 9), CYAN)
		for s: int in [-1, 1]:
			var p := Z*s*7
			_part(p-Y*5, Vector3(9.8, 1.4, 3.5), CYAN)
			_part(p, Vector3(10.5, 6, 4), DARK)
			_part(p+Y*3, Vector3(10.2, 1, 5), STEEL)
			_rod(p+Z*s*2-X*5-Y*3, p+Z*s*2+X*5+Y*3, 1.6, STEEL, Kit.BLOCK)
			_rod(p+Y*5-X*6, p+Y*5+X*6, 1.9, COPPER)
			if node:
				_part(p+Y*3, Vector3(9.8, 15, 9), ALLOY)
				_part(p+Y*7+Z*s*4, Vector3(9.8, 2, 2), ORANGE)
				_port(p+Z*s*4, Z*s, 8.5, CYAN)
			elif i%2:
				_part(p+Z*s*3, Vector3(7, 7, 3), WHITE)
				_part(p+Z*s*4.6, Vector3(5, 1.4, 0.5), FRAME)
			else:
				_part(p+Y*3+Z*s*2, Vector3(5, 0.8, 1.3), AMBER)
		if node:
			_part(Y*10, Vector3(10, 16, 15), FRAME, TAPER)
			_part(Y*16, Vector3(7, 5, 11), ORANGE)
			_part(Y*19, Vector3(6, 2, 9), DARK)
			_part(Y*20, Vector3(3, 1, 6), CYAN)
		if absi(i) == 10:
			# Weighted ends mark the open side of the arch.
			var end := X*signi(i)
			_part(Y*5+end*6, Vector3(9, 21, 21), STEEL, TAPER)
			for s: int in [-1, 1]:
				_part(Y*6+end*6+Z*s*10, Vector3(6, 16, 4), FRAME)
				_part(Y*3+end*6+Z*s*12, Vector3(1.5, 9, 1), AMBER)


func _boats() -> void:
	for i in BOATS.size():
		kit.mount = Transform3D(Basis(Z, i*1.7-0.45)*Basis(X, i*0.31), ORIGIN+BOATS[i])
		_part(Vector3.ZERO, Vector3(17, 19, 17), FRAME, TAPER)
		for s: int in [-1, 1]:
			_rod(Y*8*s, Y*11*s, 17-s*3, RED, TAPER)
			_rod(Y*11*s, Y*12*s, 12-s*3, DARK)
			_port(Y*12*s, Y*s, 8-s*2, HOT if i == 1 else STEEL)
			_rod(X*s*8-Y*9, X*s*8+Y, 4, ALLOY, TAPER)
			_rod(X*s*8-Y*6, X*s*8-Y*4, 4.3, ORANGE)
		for j in 8:
			var r := Basis(Y, j*TAU/8)
			var p := r*Z*7
			_part(p+Y*3, Vector3(5.5, 4, 2), DARK, Kit.BLOCK, r)
			_part(p+r*Z+Y*3, Vector3(4, 1.6, 0.3), AMBER if (i+j)%5 == 0 else JADE, Kit.BLOCK, r)
			_part(p+Y*6, Vector3(5.3, 2, 1.2), ALLOY, Kit.BLOCK, r)
			if j%4 == 2:
				continue
			if i == 2 and j in [0, 1]:
				_curve(p-Y*8, p+r*Z*5, p+X*6-Y*2, 0.75, COPPER)
				continue
			_part(p-Y*4+r*Z, Vector3(5.6, 8, 1.7), WHITE if j%3 else STEEL, Kit.BLOCK, r*Basis(X, -0.14))
			_part(p-Y*6+r*Z*2, Vector3(5.5, 1.5, 0.5), ORANGE, Kit.BLOCK, r)
		_port(-Y*2+Z*8.6, Z, 5, DARK)
		_mast(Y*10+X*4, 10)


# Part of the interrupted load path survives at the broken end of a
# fitting. Webs tear back to different lengths between the two deck skins.
func _fracture(p: Vector3, r: Basis) -> void:
	var base := kit.mount
	kit.mount *= Transform3D(r, p)
	for i in 6:
		var root := X*(i*6-15)
		var length := 5+i*i%7
		_part(root, Vector3(5.9, 6, 25), ALLOY if i<4 else FRAME)
		_rod(root-Y*2, root+Vector3(i-3, -length-5, i%3-2), 3, FRAME, Kit.BLOCK)
		for s: int in [-1, 1]:
			var edge := root+Z*s*12
			_part(edge-Y*3, Vector3(5.8, 8, 2), STEEL if i%3 else RED)
			_rod(edge-Y*6, edge+Vector3(0,-length-4,s*(i*i%5)), 2, STEEL, Kit.BLOCK)
		if i in [1, 3, 4]:
			_curve(root-Y*5, root+Vector3(-6,-18,7), root+Vector3(i,-11,14), 0.9, COPPER, false, 5)
	kit.mount = base


func _tooth() -> void:
	_fracture(-X*31-Y*24, Basis(Z, -PI/2))
	_part(-Y*24, Vector3(65, 22, 36), FRAME)
	for i in 7:
		var p := X*(i-3)*9-Y*24
		_part(p+Z*18, Vector3(8, 18, 5), STEEL if i%3 else RED)
		_vent(p+Z*21+Y*4, 5, 3)
		_part(p+Z*21-Y*4, Vector3(6, 4, 1), DARK)
		_part(p+Z*22-Y*4, Vector3(4, 1, 1), HOT if i == 2 else ALLOY)
		_part(p-Z*18, Vector3(8, 13, 4), ALLOY if i%3 else FRAME)
		# Cut at different lengths, with the stripped wires bent clear of the housing.
		var cut := p-Y*(13+i*i%9)+Z*15
		_rod(p-Y*9+Z*14, cut, 6, DARK)
		_rod(cut+Y*2, cut-Y, 6.4, ALLOY)
		for j in 3:
			var end := cut+Vector3(10*sin(i*3+j), -9-j*3, 5+j*3)
			_curve(cut+X*(2*j-2), cut+Vector3(6-j*4, -5, 3*j), end, 1, COPPER, false, 4)
			_rod(end, end-Y*3, 0.8, HOT if i == 2 and j == 1 else ORANGE)
	_part(Y*7, Vector3(42, 44, 34), FRAME, TAPER)
	_part(Z*16+Y*4, Vector3(12, 31, 5), DARK)
	for j in 10:
		_part(Y*(j*3-8)+Z*19, Vector3(9, 1.5, 2), HOT if j in [1, 2, 8] else STEEL)
	for s: int in [-1, 1]:
		var p := X*12*s
		_part(p+Y*9, Vector3(14, 43, 26), STEEL, TAPER)
		for j in 4:
			var h := p+Y*(j*11-6)
			if s == 1 and j >= 2:
				_rod(h-Y*6+Z*11, h+Y*9+Z*(j*5), 3, COPPER, TAPER)
				continue
			_part(h+Z*13, Vector3(11, 10, 5), ALLOY if j != 1 else RED)
			_part(h+X*s*3+Z*16, Vector3(1, 8, 1), DARK)
		_rod(p+Y*15+X*s*6, p-Y*9+X*s*8, 3, COPPER)
		_rod(p-Y*9+X*s*8, p-Y*9+X*s*20, 3, COPPER)
		kit._truss(X*s*31-Y*23-Z*16, X*s*31-Y*23+Z*16, Y*9, 4, DARK)
	_mast(Y*29-X*11, 18)
	_port(Y*29+X*11, Y, 10, DARK)


func _dish() -> void:
	_part(-Y*48-Z*19, Vector3(34, 13, 27), FRAME, TAPER)
	_rod(-Y*54-Z*19, -Y*56-Z*19, 34, ALLOY)
	_rod(-Y*41-Z*19, -Y*38-Z*19, 24, COPPER)
	_vent(-Y*48-Z*7, 11, 4)
	for s: int in [-1, 1]:
		_rod(X*s*11-Y*43-Z*17, X*s*11-Y*8-Z*17, 3, STEEL)
		_port(X*s*10-Y*47-Z*10, Z, 7, AMBER)
	kit._truss(-Y*45-Z*19, -Z*19, X*7, 6, ORANGE)
	_rod(-Z*25, -Z*6, 19, DARK)
	# Concentric sloping petals leave fine seams between the reflector panels.
	for i in 32:
		var r := Basis(Z, TAU*i/32)
		for j in 4:
			var d := 9+j*8
			var offset := d*d*0.012-12
			if i in [24, 25, 26] and j >= 2:
				continue
			var enamel := ALLOY if (i+j*3)%7 else STEEL
			_part(r*Y*d+Z*offset, Vector3(d*0.192, 9.5, 1.3), enamel if i%8 else COPPER,
				Kit.BLOCK, r*Basis(X, atan(d*0.024)))
		if i%2 == 0:
			_part(r*Y*37+Z*4, Vector3(4, 4, 6), RED if i%8 == 0 else FRAME, Kit.BLOCK, r)
			_rod(r*Y*36+Z*2, r*Y*18-Z*17, 1.3, ALLOY)
		_rod(-Z*14, r*Y*36+Z*2, 1.4, STEEL)
		if i%8 == 0:
			_rod(r*Y*36+Z*4, Z*27, 1, DARK)
	_ring(Z*5, 37, 2, 3, STEEL, Basis.IDENTITY, 32)
	_ring(-Z*17, 18, 2.4, 3, COPPER)
	_rod(-Z*12, -Z*5, 16, STEEL, TAPER)
	_port(-Z*5, Z, 10, DARK)
	_rod(Z*19, Z*30, 11, RED, TAPER)
	_rod(Z*22, Z*24, 12, FRAME)
	_port(Z*30, Z, 8, CYAN)


func _garden() -> void:
	_part(-Y*15, Vector3(88, 12, 39), DARK)
	for i in 11:
		var p: Vector3 = X*(i-5)*8
		if i not in [2, 6, 7, 10]:
			_part(p-Y*15+Z*19, Vector3(7, 9, 3), ALLOY)
			_vent(p-Y*15+Z*21, 4, 3)
		else:
			_port(p-Y*14+Z*19, Z, 7, AMBER if i == 2 else COPPER)
		_rod(p-Y*19-Z*19, p-Y*19+Z*19, 3, STEEL)
		for s in [-1, 1]:
			_rod(p-Y*10+Z*s*18, p+Y*4+Z*s*18, 1.4, STEEL)
			if i != 7:
				_rod(p+Y*4+Z*s*18, p+Y*19, 1.5, ALLOY)
			else:
				_rod(p+Y*4+Z*s*18, p+Y*9+Z*s*16+X*4, 1.2, STEEL)
			_rod(p-Y*8+Z*s*16, p-Y*5+Z*s*16, 2.4, COPPER)
		_part(p-Y*8, Vector3(7, 3, 29), Kit.FRAME)
		_part(p-Y*6, Vector3(5, 1, 26), DARK)
		_part(p-Y*4+Z*13, Vector3(1, 6, 1), STEEL)
		for side: int in [-1, 1]:
			_part(p-Y*4+X*side*3, Vector3(1, 2, 27), STEEL)
		_part(p-Y*2+Z*13, Vector3(6, 3, 1), ORANGE)
		_part(p-Y*2+Z*14, Vector3(4, 0.5, 1), DARK)
		if i not in [6, 7]:
			for side in [-1, 1]:
				var roof := Basis(X, side*0.69)
				for k in range(-1, 2):
					var panel: Vector3 = p+Y*11+Z*side*9+roof*Z*k*7.7
					_part(panel, Vector3(7.4, 0.6, 7.3), Color("24404e") if (k+i)%4 else JADE,
						Kit.BLOCK, roof)
		else:
			_part(p+Y*8+Z*14, Vector3(7, 0.6, 8), JADE, Kit.BLOCK, Basis(X, 1.4-i*0.23))
	for p in [Y*19, Y*4+Z*18, Y*4-Z*18]:
		_rod(p-X*41, p+X*41, 2, COPPER)
	for s: int in [-1, 1]:
		var p := X*s*41
		_rod(p+Z*19-Y*6, p+Z*19+Y*6, 4, FRAME)
		_curve(p+Z*19, p+Z*26-Y*12, X*s*32-Y*15+Z*20, 2, COPPER)
		_rod(p-Y*18-Z*19, p-Y*18+Z*19, 6, RED)
		_rod(X*40*s+Y*4-Z*18, X*40*s-Y*9+Z*18, 1.5, STEEL)
		_rod(X*40*s+Y*4+Z*18, X*40*s-Y*9-Z*18, 1.5, STEEL)
	for i in range(-4, 6, 2):
		_part(X*8*i+Y*3+Z*19, Vector3(4, 1, 1.3), AMBER)


func _drill() -> void:
	_part(Y*16, Vector3(39, 43, 39), DARK, TUBE)
	for i in 12:
		var r := Basis(Y, TAU*i/12)
		var p := r*Z*21
		if i%3 == 1:
			_rod(p, p+Y*35, 5, STEEL)
			_rod(p+r*X*3, p+Y*35+r*X*3, 2, COPPER)
			for j in 3:
				_rod(p+Y*(4+j*11), p+Y*(7+j*11), 7, FRAME)
			_curve(p+Y*29, p+r*Z*11+Y*25, p+r*Z*2+Y*6, 2, RED)
			continue
		_part(p+Y*17, Vector3(9, 31, 5), ORANGE if i%2 else STEEL, Kit.BLOCK, r)
		_vent(p+r*Z*3+Y*22, 6, 7, r)
		_part(p+r*Z*3+Y*6, Vector3(8, 4, 1), FRAME, Kit.BLOCK, r)
		_part(p+r*Z*4+Y*6, Vector3(5, 1, 1), HOT if i%2 else AMBER, Kit.BLOCK, r)
		_rod(p+Y*40, p*0.55+Y*46, 3, FRAME)
	_rod(Y*35, Y*42, 33, DARK)
	_rod(Y*42, Y*46, 24, ALLOY, TAPER)
	_port(Y*46, Y, 15, AMBER)
	_rod(-Y*2, -Y*9, 36, FRAME, TAPER)
	for y in [-5, 0, 35, 40]:
		_part(Y*y, Vector3(46, 3, 46), STEEL if y%2 else RED, TUBE)
	_rod(-Y*5, -Y*60, 21, DARK, TIP)
	for j in 62:
		var a := Basis(Y, j*0.41)*Z*(14-j*0.18)-Y*(6+j*0.8)
		var b := Basis(Y, (j+1)*0.41)*Z*(14-(j+1)*0.18)-Y*(6+(j+1)*0.8)
		_rod(a, b, 4.7, STEEL if j%4 else COPPER, Kit.BLOCK)
		if j%2 == 0:
			_rod(a, a*Vector3(1.3,1,1.3)-Y*3, 4, ALLOY, TIP)


func _sieve() -> void:
	for i in 5:
		var p: Vector3 = Z*(i-2)*10
		_ring(p, 40-i*4, 3, 3, INDIGO)
		if i%2 == 0:
			_ring(p, 38-i*4, 1, 1, VIOLET if i else CYAN)
	for i in 16:
		var r := Basis(Z, TAU*i/16)
		# Swept, interlocking vanes expose the dust stream in the throat.
		var a := r*Y*40-Z*20
		var b := r*Y*24+Z*20
		_curve(a, r*(Y*34+X*11), b, 4, JADE, true)
		_curve(b, r*(Y*23-X*11)+Z*26, r*Y*12+Z*14, 3, INDIGO, true)
		for j in 4:
			var p := r*Y*(6+j*3)+Z*sin(j*4+i)*12
			_part(p, Vector3(0.7, 1+j*0.6, 0.9), CYAN if (i+j)%7 == 0 else ALLOY,
				TAPER, r*Basis(X, i+j))
		if i%4 == 0:
			_rod(r*Y*35, r*Y*59, 18, INDIGO, TIP)
			_rod(r*Y*35, r*Y*17, 15, JADE, TIP)
			_rod(r*Y*36+Z*10, r*Y*49+Z*13, 3, CYAN, TIP)
			for s: int in [-1, 1]:
				_curve(r*Y*53, r*(Y*41+X*s*16)+Z*6, b, 5, JADE, true)
				_curve(r*Y*49, r*(Y*41+X*s*15)+Z*10, b, 1, VIOLET)


func _habitat() -> void:
	_part(-Z*14, Vector3(88, 13, 12), FRAME)
	kit._truss(-X*43-Z*20, X*43-Z*20, Y*6, 12, STEEL)
	for i in 3:
		var p := X*(i-1)*26
		_part(p, Vector3(21, 48, 21), ALLOY if i != 2 else STEEL, TUBE)
		for s: int in [-1, 1]:
			_rod(p+Y*23*s, p+Y*30*s, 21, RED if i != 1 else FRAME, TAPER)
			_rod(p+Y*30*s, p+Y*31*s, 12, DARK)
			_port(p+Y*31*s, Y*s, 10, STEEL)
			var line := p+X*s*10-Z*5
			_rod(line-Y*24, line+Y*24, 3, COPPER)
			for j in [-1, 0, 1]:
				_part(line+Y*j*19, Vector3(5, 2, 6), FRAME)
		for j in 5:
			var h := p+Y*(j-2)*9
			_part(h, Vector3(22, 4, 22), DARK, TUBE)
			for k in 12:
				var r := Basis(Y, TAU*k/12)
				var lit := (k*3+j+i*2)%7 < 2 and i != 2
				_part(h+r*Z*11, Vector3(3.6, 1.5, 0.5), AMBER if lit else JADE, Kit.BLOCK, r)
			if (i+j)%2:
				_part(h+Y*2.7, Vector3(22.7, 1, 22.7), FRAME, TUBE)
		_part(p+Z*11, Vector3(9, 9, 3), RED)
		_port(p+Z*12, Z, 8, DARK)
		if i < 2:
			_mast(p+Y*30+X*4, 9+i*6)
			for j in [-1, 1]:
				_rod(p+Y*j*12, p+X*26+Y*j*12, 6, FRAME)
				_part(p+Y*j*12+X*13, Vector3(5, 6, 7), ORANGE)
		else:
			_curve(p+Y*30, p+Y*34+X*21, p+X*12-Y*5, 2, COPPER)
			_part(p+X*12-Y*5, Vector3(4, 19, 7), FRAME)
			_vent(p+X*12-Y*5+Z*4, 3, 9)


func _geode(parent: Node3D) -> void:
	for i in ROCKS.size():
		var rock := OuterPatrol.physical_rock(i, 27.0)
		rock.position = ORIGIN+ROCKS[i]
		rock.rotation = Vector3(i, i*1.2, i*2.7)
		parent.add_child(rock)
		if i == 4:
			continue
		for j in 13:
			var inward: Vector3 = -ROCKS[i].normalized()
			var p: Vector3 = ROCKS[i]+inward*5+inward.cross(Z)*(j-6)*3
			var tip := p+inward*(6+j%3*3)+Z*(17+j*j%15)+inward.cross(Z)*sin(j*3.6)*6
			var axis := (tip-p)*(0.93+0.23*sin(j*12.1+i))
			tip = p+axis
			var flank := inward.cross(Z)
			_rod(p, tip, 9, INDIGO, TAPER)
			_rod(p+axis*0.55, tip+axis*0.32, 6, JADE if j%3 else INDIGO, TIP)
			_rod(p+axis*0.62+flank*3, tip+axis*0.28, 1.8, CYAN if j%3 else VIOLET, TIP)
			for s: int in [-1, 1]:
				var bud := p+axis*0.56+flank*s*4
				_rod(bud, bud+axis*0.41+flank*s*5, 3.8, JADE if j%2 else INDIGO, TIP)
			if j%3 == 0:
				_rod(tip+axis*0.12, tip+axis*0.44, 3, VIOLET, TIP)


func _bridge() -> void:
	_fracture(-Y*29, Basis.IDENTITY)
	_part(-Y*14, Vector3(47, 33, 37), DARK, TAPER)
	_part(Y*8, Vector3(95, 23, 40), FRAME, TAPER)
	for i in range(-6, 7):
		var p := X*i*7+Y*9
		_part(p+Z*17, Vector3(6.7, 13, 3), DARK)
		if i < 4:
			_part(p+Z*19, Vector3(5.5, 7, 1), JADE if i not in [-5,-4,2] else AMBER)
			_part(p+Y*11, Vector3(6.8, 6, 38), ALLOY if i%4 else STEEL)
			_part(p+Y*7+Z*19, Vector3(6.8, 2, 5), STEEL)
			_part(p-Y*6+Z*19, Vector3(6, 2, 4), ALLOY)
			_part(p+Y*10+Z*20, Vector3(4, 1.5, 3), FRAME)
		else:
			# The canopy is peeled back, exposing its frame and loose power leads.
			_part(p+Y*11, Vector3(6.8, 6, 38), RED, Kit.BLOCK, Basis(X, (i-3)*0.28))
			_rod(p+Z*17, p+Z*29-Y*i, 3, STEEL, TIP)
			for j in i%3+1:
				var end := p+Z*(j*6+26)-Y*(i+j*5)+X*sin(i*3+j)*8
				_curve(p+Z*18, p+Z*26+X*j*5, end, 1.3, COPPER if j == 0 else STEEL)
		_part(p-Y*10, Vector3(7, 5, 34), STEEL if i%4 else RED)
		_part(p-Y*10+Z*17, Vector3(6, 3, 2), DARK)
		var tear := p*0.37-Y*32+Z*11
		_rod(tear, tear+Vector3(i*1.6,-7-i*i%15, i), 4, ALLOY if i%2 else FRAME, TIP)
		if i in [-6,-5,-3,1,2,6]:
			var end := tear+Vector3(7*sin(i*2.7), -14-8*cos(i*4), 8)
			_curve(tear, tear-Y*11+Z*4, end, 1.2, COPPER if i%2 else STEEL)
	for s: int in [-1, 1]:
		var p := X*s*14
		_part(p-Y*16+Z*15, Vector3(7, 23, 6), STEEL)
		_part(p-Y*14+Z*19, Vector3(7, 4, 2), RED)
		_rod(p-Y*28-Z*11, p*2.7-Y*2-Z*11, 5, FRAME)
		kit._truss(X*s*17-Y*16-Z*14, X*s*17-Y*16+Z*14, Y*9, 5, ALLOY)
	_vent(-Y*15+Z*19, 17, 10)
	_part(Y*25-X*20, Vector3(26, 6, 15), DARK)
	_part(Y*28-X*20, Vector3(20, 2, 12), STEEL)
	for j in 5:
		_part(Y*25-X*(10+j*5)+Z*8, Vector3(3.5, 1.4, 1), AMBER if j%2 else JADE)
	_mast(Y*28-X*25, 21)
	_mast(Y*28-X*13, 12)
	_rod(Y*23+X*8, Y*29+X*8, 10, FRAME)
	_rod(Y*29+X*8, Y*31+X*8, 13, ALLOY)


func _crane() -> void:
	_fracture(-X*36-Y*50, Basis.IDENTITY)
	for s in [-1, 1]:
		var p: Vector3 = Z*s*7
		kit._truss(p-X*36-Y*47, p-X*36+Y*35, X*8, 9, ORANGE)
		kit._truss(p-X*60+Y*32, p+X*61+Y*32, Y*6, 14, ORANGE)
		_rod(p-X*36+Y*56, p+X*53+Y*38, 1, STEEL)
		_rod(p-X*36+Y*56, p-X*56+Y*38, 1, STEEL)
		_rod(p-X*36+Y*56, p-X*36+Y*32, 3, RED)
		_rod(X*(39+s*5)+Y*32, X*(39+s*5)-Y*8, 1, STEEL)
		_rod(X*39-Y*11, X*(39+s*11)-Y*15, 5, ORANGE)
		_rod(X*(39+s*11)-Y*15, X*(39+s*7)-Y*26, 5, DARK, TIP)
	_part(-X*36-Y*44, Vector3(31, 10, 27), DARK)
	_part(-X*53+Y*31, Vector3(17, 21, 19), STEEL)
	_part(X*39+Y*31, Vector3(18, 17, 19), RED)
	_part(X*39-Y*10, Vector3(15, 10, 12), DARK)
	_part(X*39-Y*9+Z*6, Vector3(12, 2, 1), AMBER)
	# Service lift and lattice cross ties.
	_part(-X*40-Y*5, Vector3(6, 76, 8), FRAME)
	for j in 8:
		var step := -X*36+Y*(j*10-39)
		_rod(step-X*8-Z*8, step-X*8+Z*8, 2, STEEL, Kit.BLOCK)
		_rod(step+X*8-Z*8, step+X*8+Z*8, 2, STEEL, Kit.BLOCK)
	_rod(-X*55+Y*39, X*60+Y*39, 3, FRAME, Kit.BLOCK)
	_rod(-X*53+Y*24, X*60+Y*24, 2, STEEL, Kit.BLOCK)
	for i in 12:
		var p := X*(i*10-55)+Y*38
		_rod(p-Z*7, p+Z*7, 1.6, STEEL)
		if i%3 == 2:
			_part(p+Z*8, Vector3(4, 1.3, 1), AMBER)
	for s: int in [-1, 1]:
		var p := -X*36+Y*32+Z*s*9
		_port(p, Z*s, 15, RED)
		_vent(-X*54+Y*31+Z*s*10, 11, 8, Basis(Y, PI if s < 0 else 0.0))
		_port(X*39+Y*32+Z*s*10, Z*s, 13, FRAME)
		_part(-X*36-Y*44+Z*s*13, Vector3(28, 6, 3), STEEL)
		_part(-X*36-Y*44+Z*s*15, Vector3(21, 2, 1), RED)
		var axle := X*(39+s*10)-Y*15
		_rod(axle-Z*5, axle+Z*5, 7, STEEL)
		_port(axle+Z*5, Z, 6, COPPER)
		_rod(axle-X*s*4-Y*9, axle-X*s*8-Y*11, 3, STEEL, Kit.BLOCK)
		_rod(X*(39+s*5)+Y*26+Z*3, X*(39+s*5)-Y*8+Z*3, 0.8, COPPER)
	_part(-X*22+Y*16, Vector3(15, 13, 15), ALLOY)
	_part(-X*22+Y*17, Vector3(16, 5, 16), DARK)
	for j in 4:
		_part(-X*(16+j*4)+Y*17+Z*8, Vector3(3.4, 3, 1), JADE if j else AMBER)
	_mast(-X*53+Y*41, 12)
	_curve(-X*24+Y*24, Y*13+X*9, X*35+Y*24, 1.3, DARK, false, 10)


func _drone() -> void:
	_rod(-Z*16, Z*16, 32, STEEL, TAPER)
	_part(-X*9-Z*6, Vector3(81, 8, 19), DARK)
	for i in range(-6, 4):
		var p: Vector3 = X*i*8
		_part(p-Z*6, Vector3(7, 10, 16), ALLOY if i%3 else RED)
		_rod(p-Z*13, p-Z*(17+i*i%13), 5, STEEL, TIP)
		if absi(i) >= 2:
			_part(p+Z*3, Vector3(7, 6, 3), FRAME)
			_vent(p+Z*5, 5, 3)
			_part(p-Z*5+Y*5, Vector3(5, 1, 10), DARK)
			_part(p-Z*5+Y*6, Vector3(3, 1, 8), JADE)
	# Surviving transponder blisters on the port wing.
	for x: int in [-42, -26]:
		var p := X*x
		_rod(p-Z*18, p+Z*9, 8, FRAME, TAPER)
		_port(p+Z*9, Z, 6, AMBER)
	_mast(-X*40+Y*5-Z*9, 11)
	for j in 8:
		var r := Basis(Z, TAU*j/8)
		_rod(r*Y*14-Z*12, r*Y*12+Z*12, 4, ALLOY if j%2 else STEEL, TAPER)
		_part(r*Y*14+Z*5, Vector3(5, 3, 4), RED, Kit.BLOCK, r)
	_rod(-Z*20, -Z*14, 33, DARK)
	_port(-Z*20, -Z, 22, STEEL)
	for i in 4:
		var root := X*30+Z*(i*4-12)
		_rod(root, X*(34+i*3)+Y*(3-i*4), 2, RED)
		_curve(root, root+X*14+Y*i*4, root+X*18-Y*(i*6-7)+Z*5, 1, COPPER)
	_part(Z*17, Vector3(21, 16, 6), ORANGE)
	_part(Z*21, Vector3(17, 12, 6), Color("101520"))
	for s in [-1, 1]:
		_part(Z*23+X*s*7, Vector3(1, 13, 4), STEEL)
		_part(Z*24+Y*s*4, Vector3(10, 0.7, 1), HOT)
	_port(Z*24, Z, 7, AMBER)
	_part(-Y*10+Z*16, Vector3(14, 5, 8), STEEL)
	_vent(-Y*10+Z*20, 9, 2)


func _tug() -> void:
	_part(Vector3.ZERO, Vector3(68, 13, 28), STEEL)
	_part(Z*5, Vector3(34, 28, 51), RED)
	_part(Z*29, Vector3(32, 24, 13), ALLOY, TAPER)
	_vent(Z*36-Y*5, 13, 4)
	_part(Z*7+Y*14, Vector3(29, 4, 36), FRAME)
	for j in 5:
		_part(Y*16+Z*(j*7-7), Vector3(18, 2, 6), STEEL if j%3 else ALLOY)
	_mast(-X*12+Y*14, 13)
	# A braked capstan between the drives still holds a severed towing cable.
	_rod(-X*13-Z*27, X*13-Z*27, 15, FRAME)
	for x in range(-9, 10, 2):
		_rod(X*x-Z*27, X*(x+1.6)-Z*27, 16, COPPER)
	_curve(Y*8-Z*27, Y*13-Z*49, X*19-Y*9-Z*56, 1.6, COPPER, false, 9)
	_part(Z*36+Y*4, Vector3(24, 7, 2), DARK)
	for i in 5:
		_part(Z*37+Y*4+X*(i-2)*4.5, Vector3(4, 4, 1), CYAN if i < 2 else JADE)
	for s in [-1, 1]:
		var p: Vector3 = X*s*30
		_rod(p-Z*32, p+Z*31, 20, WHITE)
		for j in 5:
			_rod(p+Z*(j*12-29), p+Z*(j*12-25), 22, RED if j%2 else DARK)
		_rod(p+Z*31, p+Z*35, 18, DARK, TAPER)
		_port(p+Z*35, Z, 13, AMBER if s == -1 else DARK)
		for j in 6:
			var dir := Basis(Z, j*TAU/6)*Y
			_rod(p+dir*10-Z*31, p+dir*10+Z*30, 2, STEEL)
			_rod(p+dir*7+Z*27, p+dir*7+Z*34, 2, COPPER)
		_rod(Z*18+X*s*15+Y*9, p+Z*28, 6, FRAME)
		_rod(Z*17+X*s*15-Y*9, p+Z*28, 6, FRAME)
		_part(X*s*12-Y*5+Z*35, Vector3(5, 11, 5), FRAME)
		_part(X*s*12-Y*5+Z*38, Vector3(2, 7, 2), ORANGE)
		_part(X*s*12-Z*24, Vector3(7, 20, 16), STEEL)
		_curve(X*s*10+Y*14-Z*8, X*s*14+Y*22-Z*21, p-Z*23, 2.5, COPPER)
		_rod(X*s*12+Y*15+Z*22, X*s*12+Y*15-Z*14, 4, ALLOY)
		_rod(p-Z*31, p-Z*42, 24, DARK, TAPER)
		_rod(p-Z*42, p-Z*43, 14, CYAN)
		_part(X*17*s, Vector3(3, 16, 16), WHITE)
		_part(X*19*s+Z*3, Vector3(2, 12, 3), ORANGE)
		_part(X*19*s-Z*3, Vector3(2, 12, 3), ORANGE)


func _spire() -> void:
	for s: int in [-1, 1]:
		_rod(Y*8*s, Vector3.ZERO, 28, Frontier.BARK, TAPER)
		_rod(Y*2*s, Vector3.ZERO, 24, Frontier.SAP, TAPER)
		for j in 8:
			var r := Basis(Y, j*TAU/8)
			_rod(r*Z*14+Y*8*s, r*Z*5+Y*57*s, 6, Frontier.PLATE, TIP)
			_curve(r*Z*15+Y*6*s, r*(Z*19+X*11)+Y*23*s, r*Z*5+Y*52*s, 3.5, Frontier.PLATE, true)
			_curve(r*Z*16+Y*5*s, r*(Z*21+X*11)+Y*23*s, r*Z*5+Y*52*s, 1.3, Frontier.NODE, true)
			_rod(r*Z*15, r*Z*15+Y*6*s, 3, Frontier.PLATE, TAPER)
		var p: Vector3 = X*21*s
		_rod(p-Y*8, p+Y*52, 14, Frontier.PLATE, TIP)
		_rod(p-Y*8, -Y*30, 13, Frontier.BARK, TAPER)
		_rod(p-Y*8+Z*6, p+Y*46, 3, Frontier.SAP, TIP)
		for j in 4:
			var root: Vector3 = p-Y*8+Z*(j*3-5)
			var bend := root+X*s*(24-j*4)+Y*18
			_curve(root, bend, p+Y*(49-j*6), 5, Frontier.BARK, true)
			_curve(root, bend+X*s*3, p+Y*(49-j*6), 1.3, Frontier.SAP, true)
	for j in 4:
		_ring(Y*22, 12+j*4, 1, 1, Frontier.SAP if j%2 else STEEL, Basis(X, 0.6+j*0.1))


func _chime_pos(i: int) -> Vector3:
	return X*(i-1.5)*24+Y*(i*6-9)+Z*sin(i*2.0)*8


func _chimes() -> void:
	for i in 4:
		var p: Vector3 = _chime_pos(i)
		var h := 32-i*3
		for j in 6:
			var dir := Basis(Y, j*TAU/6)*Z
			var root := p+Y*h+dir*6
			var tip := p-Y*h+dir*5
			var bend := p+dir*(14-i*1.3)+dir.cross(Y)*6
			_curve(root, bend, tip, 3, Frontier.PLATE, true)
			_curve(root, bend+dir*3, tip, 1.3, Frontier.SAP if j%2 else Frontier.NODE, true)
			_rod(root-Y*5, root+dir*5+Y*(j%3+4), 4, Frontier.PLATE, TIP)
		for j in 3:
			_part(p+Y*(h-j*4), Vector3(18, 2, 18), Frontier.PLATE if j != 1 else Frontier.NODE, TAPER)
		for j in i+1:
			_ring(p-Y*(h-5-j*4), 7+j, 1, 1, Frontier.SAP, Basis(X, PI/2), 16)
		_rod(p-Y*h, p-Y*(h+9), 8, Frontier.SAP, TIP)
		_ring(p-Y*(h+6), 10, 0.6, 0.6, Frontier.NODE, Basis(X, PI/2))


func _splice() -> void:
	_fracture(-X*60, Basis(Z, -PI/2))
	_rod(-X*59, -X*28, 35, DARK)
	_rod(X*31, X*61, 43, Frontier.BARK, TAPER)
	for j in 4:
		_rod(-X*(32+j*7), -X*(35+j*7), 37, ORANGE if j%2 else STEEL)
		_rod(X*(33+j*7), X*(34+j*7), 44-j*3, Frontier.SAP)
	for j in 10:
		var d := Basis(X, TAU*j/10)*Z
		_curve(X*48+d*18, X*29+d*33, X*13+d*6, 6, Frontier.PLATE, true)
		_curve(X*53+d*16, X*29+d*35, X*13+d*6, 1.2, Frontier.SAP, true)
		var rot := Basis(X, TAU*j/10)
		_part(-X*43+d*18, Vector3(24, 9, 4), ALLOY if j%3 else RED, Kit.BLOCK, rot)
		_part(-X*43+d*20, Vector3(18, 6, 2), FRAME, Kit.BLOCK, rot)
		for k in 5:
			_part(X*(k*3-49)+d*21, Vector3(1.5, 4, 1.4), STEEL if k != 4 else AMBER, Kit.BLOCK, rot)
		_rod(-X*28+d*13, -X*24+d*13, 6, COPPER, TAPER)
		var p: Vector3 = -X*28+d*13
		for i in range(1, 19):
			var t := i/18.0
			var q := X*(59*t-28)+Basis(X, t*5)*d*(12-5*sin(t*PI))+Y*sin(t*TAU)*4
			var wire: Color = [RED, COPPER, ALLOY, DARK][j%4]
			var enamel := Frontier.NODE if j%3 == 0 else Frontier.PLATE
			_rod(p, q, 3, wire if i < 11+j%4 else enamel)
			p = q
	_port(-X*59, -X, 29, DARK)
	_rod(X*61, X*64, 28, Frontier.PLATE, TAPER)
	_rod(X*64, X*65, 14, Frontier.SAP)


func _lens(parent: Node3D) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 24
	sphere.height = 48
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/survey_lens.gdshader")
	SectorVisuals.mesh(parent, sphere, ORIGIN, material)
	for i in 3:
		var plane := Basis(Z, -0.32)*Basis(X, 1.24+i*0.06)
		_ring(Vector3.ZERO, 33+i*6, 0.55, 0.36, Frontier.SAP if i else Frontier.NODE, plane, 64)
		for j in 23:
			var r := plane*Basis(Z, j*2.4+i)
			var p := r*Y*(32+i*6+j%5)
			_part(p, Vector3(1+j%6, 0.8, 0.7), AMBER if j%3 else Frontier.NODE, Kit.BLOCK, r)
			if j%5 == 0:
				_rod(p+r*Z*3, p-r*Z*3, 3, Frontier.PLATE, TAPER)
	# Opposing arcs frame the dark lens without covering its refracted edge.
	for s: int in [-1, 1]:
		var tilt := Basis(Z, -0.5)
		for j in 4:
			var a := tilt*Vector3(26*s, 5*s, j*3-6)
			var b := tilt*Vector3(5*s, -28*s, j*3-6)
			var bend := tilt*Vector3((33+j*3)*s, -29*s, j*5-9)
			_curve(a, bend, b, 4, Frontier.BARK if j%2 else Frontier.PLATE, true, 10)
			_curve(a, bend+X*s*3, b, 1, Frontier.NODE if j == 1 else Frontier.SAP, true, 10)


func _sick_bay() -> void:
	_garden()
	for side: int in [-1, 1]:
		var sign := X * side * 32 + Y * 6 + Z * 17
		_part(sign, Vector3(19, 18, 3), WHITE)
		_part(sign + Z * 2, Vector3(13, 4, 2), RED)
		_part(sign + Z * 2, Vector3(4, 13, 2), RED)
		for i in 5:
			var start := X * side * (i * 6 + 4) + Y * 11
			_curve(start, start + Y * 16 + Z * 12, start + X * side * 8 + Y * 15, 2.8, JADE, true)


func _condenser() -> void:
	_part(-Z * 10, Vector3(79, 10, 10), DARK)
	for i in 3:
		var p := X * (i - 1) * 28
		var h := 30 - i * 4
		_rod(p - Y * h, p + Y * h, 17, STEEL)
		for j in 17:
			_rod(p + Y * (j - 8) * 2, p + Y * ((j - 8) * 2 + 0.6), 22, COPPER)
		for side: int in [-1, 1]:
			var cap := p + side * Y * h
			_port(cap, side * Y, 17, CYAN)
			_curve(cap, cap + Z * 18, p + Z * 14, 3, ALLOY)
		_port(p + Z * 14, Z, 7, AMBER)


func _mail_boat() -> void:
	_part(Vector3.ZERO, Vector3(26, 22, 50), FRAME)
	_part(Z * 20 + Y * 6, Vector3(22, 10, 16), WHITE)
	_part(Z * 28 + Y * 6, Vector3(19, 5, 2), INDIGO)
	for side: int in [-1, 1]:
		_port(X * side * 6 - Z * 25, -Z, 12, CYAN)
		for i in 4:
			var p := X * side * 24 + Z * (i * 11 - 16)
			_part(p, Vector3(22, 18, 10), WHITE if i % 2 else ORANGE)
			_part(p + X * side * 11, Vector3(2, 8, 8), DARK)
			_part(p + X * side * 12, Vector3(1, 2, 5), AMBER)
		_rod(X * side * 23 - Z * 26, X * side * 23 + Z * 25, 4, STEEL)


func _bell() -> void:
	var a := Y * 24
	var b := -X * 24 - Y * 18
	var c := X * 24 - Y * 18
	_rod(a, b, 5, COPPER)
	_rod(b, c, 5, COPPER)
	_rod(c, a.lerp(c, 0.18), 5, COPPER)
	_rod(a, a + Y * 16, 1.5, AMBER)
	_part(a + Y * 18, Vector3(36, 7, 12), STEEL)
	_port(a + Y * 18 + Z * 6, Z, 9, JADE)
	_rod(-X * 4 + Z * 6, X * 31 + Y * 8 + Z * 7, 3, WHITE)
	_curve(X * 31 + Y * 8 + Z * 7, X * 44 + Y * 37, a + Y * 18, 1, AMBER)
