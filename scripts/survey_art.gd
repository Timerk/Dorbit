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
		12: art._spire()
		13: art._chimes()
		14: art._splice()
		15: art._lens(parent)
	art.kit._finish(parent)


# Fragments of a projected recording. The missing sectors of each band
# expose the floating inner assembly from every direction of approach.
static func memory(parent: Node3D) -> void:
	var model := Kit.new()
	for i in 3:
		var frame := Basis(Z, TAU * i / 3.0) * Basis(X, 0.9)
		for j in 28:
			var arc := frame * Basis(Y, TAU * j / 36.0)
			var radius := 10 + i * 2
			model._part(arc * Z * radius, Vector3(radius * 0.14, 0.55, 0.5), AMBER if j % 4 else HOT, Kit.BLOCK, arc)
		model._part(frame * Y * 6.0, Vector3(1.7, 9.0, 1.7), HOT, TIP, frame)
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


func _arch() -> void:
	for i in range(-10, 11):
		var r := Basis(Z, TAU*i/32)
		var foot := absi(i) >= 9
		_part(r*Y*56, Vector3(11.2, 9, 12), DARK, Kit.BLOCK, r)
		_part(r*Y*51, Vector3(9.4, 1.2, 9), CYAN, Kit.BLOCK, r)
		for s in [-1, 1]:
			var p: Vector3 = r*Y*57+Z*s*7
			_part(p, Vector3(10.6, 17 if foot else 10, 5), ORANGE if i%4 == 0 else WHITE, Kit.BLOCK, r)
			_part(p+Z*s*3, Vector3(8, 4, 2), DARK, Kit.BLOCK, r)
			_part(p+Z*s*4.1, Vector3(6, 1, 0.6), CYAN, Kit.BLOCK, r)
		if i%4 == 0 or foot:
			_rod(r*Y*60, r*Y*74, 6, STEEL, TAPER)
			_rod(r*Y*74, r*Y*78, 3, CYAN)


func _boats() -> void:
	for i in BOATS.size():
		kit.mount = Transform3D(Basis(Z, i*1.7-0.45)*Basis(X, i*0.31), ORIGIN+BOATS[i])
		_part(Vector3.ZERO, Vector3(18, 19, 18), WHITE, TAPER)
		for s in [-1, 1]:
			_rod(Y*8*s, Y*11*s, 17-s*3, RED, TAPER)
			_rod(Y*11*s, Y*12*s, 12-s*3, DARK)
			_rod(Y*12*s, Y*12.6*s, 7, HOT if i == 1 else STEEL)
			_part(X*s*8-Y*4, Vector3(4, 13, 6), ORANGE, TAPER)
		for j in 8:
			var r := Basis(Y, j*TAU/8)
			_part(r*Z*7+Y*3, Vector3(5, 4, 2), DARK, Kit.BLOCK, r)
			_part(r*Z*8+Y*3, Vector3(3.8, 1.5, 0.3), AMBER if i%2 else JADE, Kit.BLOCK, r)
		_rod(Y*12, Y*18, 0.5, STEEL)
		_rod(Y*18, Y*19, 1, HOT)


func _tooth() -> void:
	_part(-Y*24, Vector3(65, 22, 36), DARK)
	for i in 7:
		var p: Vector3 = X*(i-3)*9-Y*24
		_part(p+Z*17, Vector3(8, 18, 5), WHITE if i%3 else RED)
		_part(p+Z*20-Y*4, Vector3(6, 4, 1), DARK)
		_part(p+Z*21-Y*4, Vector3(4, 1, 1), HOT if i == 2 else STEEL)
		var cut := p-Y*(18+i*i%9)+Z*15
		_rod(p-Y*9+Z*14, cut, 5, STEEL, TAPER)
		for j in 3:
			var elbow := cut+Vector3(j*2-2, -4-j, j)
			_rod(cut, elbow, 1, RED)
			_rod(elbow, elbow+Vector3(4-j*3, -4-i%3, j*3), 0.8, HOT if i+j == 3 else ORANGE)
	_part(Y*7, Vector3(42, 44, 34), STEEL, TAPER)
	for s in [-1, 1]:
		_part(X*11*s+Y*12, Vector3(13, 50, 27), WHITE, TAPER)
		_rod(X*11*s+Y*35, X*11*s+Y*(47 if s == -1 else 37), 8, DARK, TIP)
	for j in 10:
		_part(Y*(j*3-8)+Z*16, Vector3(10, 2, 3), HOT if j%4 == 1 else DARK)


func _dish() -> void:
	_part(-Y*48-Z*19, Vector3(34, 13, 27), STEEL, TAPER)
	kit._truss(-Y*45-Z*19, -Z*19, X*7, 6, ORANGE)
	_rod(-Z*25, -Z*6, 19, DARK)
	# Concentric sloping petals leave fine seams between the reflector panels.
	for i in 32:
		var r := Basis(Z, TAU*i/32)
		for j in 4:
			var d := 9+j*8
			var offset := d*d*0.012-12
			_part(r*Y*d+Z*offset, Vector3(d*0.192, 9.5, 1.3), WHITE if i%8 else ORANGE,
				Kit.BLOCK, r*Basis(X, atan(d*0.024)))
		_rod(-Z*14, r*Y*36+Z*2, 1.4, STEEL)
		if i%8 == 0:
			_rod(r*Y*36+Z*4, Z*27, 1, DARK)
	_ring(Z*5, 37, 2, 3, STEEL, Basis.IDENTITY, 32)
	_rod(Z*22, Z*31, 11, RED, TAPER)
	_rod(Z*31, Z*33, 6, CYAN)


func _garden() -> void:
	_part(-Y*15, Vector3(88, 12, 39), DARK)
	for i in 11:
		var p: Vector3 = X*(i-5)*8
		_part(p-Y*15+Z*19, Vector3(7, 9, 3), WHITE)
		_part(p-Y*14+Z*21, Vector3(4, 1, 1), AMBER)
		for s in [-1, 1]:
			_rod(p-Y*10+Z*s*18, p+Y*4+Z*s*18, 1.4, STEEL)
			if i != 7:
				_rod(p+Y*4+Z*s*18, p+Y*19, 1.5, WHITE)
		_part(p-Y*8, Vector3(7, 3, 29), Kit.FRAME)
		_part(p-Y*6, Vector3(5, 1, 26), DARK)
		_part(p-Y*4+Z*13, Vector3(1, 6, 1), STEEL)
		_part(p-Y*2+Z*13, Vector3(6, 3, 1), ORANGE)
		_part(p-Y*2+Z*14, Vector3(4, 0.5, 1), DARK)
		if i not in [6, 7]:
			for side in [-1, 1]:
				_part(p+Y*11+Z*side*9, Vector3(7.5, 0.6, 23), Color("284656"),
					Kit.BLOCK, Basis(X, side*0.69))
	for p in [Y*19, Y*4+Z*18, Y*4-Z*18]:
		_rod(p-X*41, p+X*41, 2, ORANGE)


func _drill() -> void:
	_part(Y*16, Vector3(39, 43, 39), DARK, TUBE)
	for i in 12:
		var r := Basis(Y, TAU*i/12)
		_part(r*Z*20+Y*17, Vector3(9, 31, 5), ORANGE if i%3 else STEEL, Kit.BLOCK, r)
		_part(r*Z*23+Y*22, Vector3(6, 10, 2), DARK, Kit.BLOCK, r)
		for j in 3:
			_part(r*Z*24+Y*(19+3*j), Vector3(5, 1, 1), HOT if j == 2 else STEEL, Kit.BLOCK, r)
	for y in [-5, 0, 35, 40]:
		_part(Y*y, Vector3(46, 3, 46), STEEL if y%2 else RED, TUBE)
	_rod(-Y*5, -Y*60, 21, DARK, TIP)
	for j in 62:
		var a := Basis(Y, j*0.41)*Z*(14-j*0.18)-Y*(6+j*0.8)
		var b := Basis(Y, (j+1)*0.41)*Z*(14-(j+1)*0.18)-Y*(6+(j+1)*0.8)
		_rod(a, b, 4.7, STEEL if j%4 else ORANGE, Kit.BLOCK)


func _sieve() -> void:
	for i in 5:
		var p: Vector3 = Z*(i-2)*10
		_ring(p, 40-i*4, 3, 3, INDIGO)
		_ring(p, 38-i*4, 1, 1, VIOLET if i%2 else CYAN)
	for i in 16:
		var r := Basis(Z, TAU*i/16)
		_rod(r*Y*40-Z*20, r*Y*24+Z*20, 3, JADE)
		if i%4 == 0:
			_rod(r*Y*35, r*Y*59, 18, INDIGO, TIP)
			_rod(r*Y*35, r*Y*17, 15, JADE, TIP)
			_rod(r*Y*36+Z*10, r*Y*49+Z*13, 3, CYAN, TIP)


func _habitat() -> void:
	_part(-Z*14, Vector3(88, 13, 12), STEEL)
	for i in 3:
		var p: Vector3 = X*(i-1)*26
		_part(p, Vector3(21, 48, 21), WHITE, TUBE)
		for s in [-1, 1]:
			_rod(p+Y*23*s, p+Y*30*s, 21, RED, TAPER)
			_rod(p+Y*30*s, p+Y*31*s, 12, DARK)
		for j in 5:
			var h := p+Y*(j-2)*9
			_part(h, Vector3(22, 4, 22), DARK, TUBE)
			for k in 12:
				var r := Basis(Y, TAU*k/12)
				_part(h+r*Z*11, Vector3(4, 1.7, 0.5), AMBER if (k+j+i)%4 else JADE, Kit.BLOCK, r)
		_rod(p+Y*31, p+Y*(37+i*3), 1, STEEL)
		_part(p+Y*(37+i*3), Vector3.ONE*2, HOT)


func _geode(parent: Node3D) -> void:
	var surface := SectorVisuals.asteroid_surface(1, 0)
	for i in ROCKS.size():
		var rock := (load("res://assets/sector/asteroid-%d.glb" % (i%3)) as PackedScene).instantiate() as Node3D
		rock.position = ORIGIN+ROCKS[i]
		rock.rotation = Vector3(i, i*1.2, i*2.7)
		rock.scale = Vector3.ONE*34
		SectorVisuals.apply_surface(rock, surface)
		parent.add_child(rock)
		if i == 4:
			continue
		for j in 13:
			var inward: Vector3 = -ROCKS[i].normalized()
			var p: Vector3 = ROCKS[i]+inward*5+inward.cross(Z)*(j-6)*3
			var tip := p+inward*(6+j%3*3)+Z*(17+j*j%15)+inward.cross(Z)*sin(j*3.6)*6
			_rod(p, tip, 6, JADE if j%2 else INDIGO, TAPER)
			_rod(tip, tip+(tip-p)*0.46, 4, CYAN if j%3 else VIOLET, TIP)


func _bridge() -> void:
	_part(-Y*14, Vector3(47, 33, 37), DARK, TAPER)
	_part(Y*8, Vector3(95, 23, 40), STEEL, TAPER)
	for i in range(-6, 7):
		var p: Vector3 = X*i*7+Y*9
		_part(p+Z*17, Vector3(6.7, 13, 3), DARK)
		if i < 4:
			_part(p+Z*19, Vector3(5.5, 7, 1), JADE if i%3 else HOT)
			_part(p+Y*11, Vector3(6.8, 6, 38), WHITE)
		else:
			_part(p+Y*11, Vector3(6.8, 6, 38), RED, Kit.BLOCK, Basis(X, (i-3)*0.28))
			_rod(p+Z*17, p+Z*29-Y*i, 4, STEEL, TIP)
		_rod(p*0.37-Y*32+Z*11, p*0.5-Y*(43+i*i%15)+Z*(15+i), 4, STEEL, TIP)
	for i in 4:
		_part(-Y*(6+i*5)+Z*18, Vector3(28+i*2, 2, 3), STEEL)
	for i in 4:
		var p: Vector3 = -X*(11+i*5)+Y*22
		_rod(p, p+Y*(11+i*4), 2, WHITE)
		_rod(p+Y*(11+i*4), p+Y*(12+i*4), 2, HOT)
	_part(Y*25-X*20, Vector3(26, 6, 15), DARK)


func _crane() -> void:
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


func _drone() -> void:
	_rod(-Z*16, Z*16, 32, STEEL, TAPER)
	_part(-X*9-Z*6, Vector3(81, 8, 19), DARK)
	for i in range(-6, 4):
		var p: Vector3 = X*i*8
		_part(p-Z*6, Vector3(7, 10, 16), WHITE if i%3 else RED)
		_rod(p-Z*13, p-Z*(17+i*i%13), 5, STEEL, TIP)
	for i in 4:
		_rod(X*30+Z*(i*4-12), X*(34+i*3)+Y*(3-i*4), 2, RED)
	_part(Z*17, Vector3(21, 16, 6), ORANGE)
	_part(Z*21, Vector3(17, 12, 6), Color("101520"))
	for s in [-1, 1]:
		_part(Z*23+X*s*7, Vector3(1, 13, 4), STEEL)
		_part(Z*24+Y*s*4, Vector3(10, 0.7, 1), HOT)
	for i in 3:
		_part(Z*24+X*(i-1)*2, Vector3(1, 2, 1), AMBER)


func _tug() -> void:
	_part(Vector3.ZERO, Vector3(68, 13, 28), STEEL)
	_part(Z*5, Vector3(34, 28, 51), RED)
	_part(Z*29, Vector3(32, 24, 13), WHITE, TAPER)
	_part(Z*36+Y*4, Vector3(24, 7, 2), DARK)
	for i in 5:
		_part(Z*37+Y*4+X*(i-2)*4.5, Vector3(4, 4, 1), CYAN if i < 2 else JADE)
	for s in [-1, 1]:
		var p: Vector3 = X*s*30
		_rod(p-Z*32, p+Z*31, 20, WHITE)
		for j in 5:
			_rod(p+Z*(j*12-29), p+Z*(j*12-25), 22, RED if j%2 else DARK)
		_rod(p+Z*31, p+Z*35, 18, DARK, TAPER)
		_rod(p+Z*35, p+Z*36, 10, AMBER)
		_rod(p-Z*31, p-Z*42, 24, DARK, TAPER)
		_rod(p-Z*42, p-Z*43, 14, CYAN)
		_part(X*17*s, Vector3(3, 16, 16), WHITE)
		_part(X*19*s+Z*3, Vector3(2, 12, 3), ORANGE)
		_part(X*19*s-Z*3, Vector3(2, 12, 3), ORANGE)


func _spire() -> void:
	for s in [-1, 1]:
		_rod(Y*8*s, Y*71*s, 30, INDIGO, TIP)
		_rod(Y*8*s, Vector3.ZERO, 28, VIOLET, TAPER)
		for j in 8:
			var r := Basis(Y, j*TAU/8)
			_rod(r*Z*14+Y*8*s, r*Z*5+Y*57*s, 6, JADE, TIP)
			_rod(r*Z*17+Y*8*s, r*Z*6+Y*49*s, 2, CYAN, TIP)
		var p: Vector3 = X*21*s
		_rod(p-Y*8, p+Y*52, 14, JADE, TIP)
		_rod(p-Y*8, -Y*30, 13, INDIGO, TAPER)
		_rod(p-Y*8+Z*6, p+Y*46, 3, VIOLET, TIP)
	for j in 4:
		_ring(Y*22, 12+j*4, 1, 1, VIOLET if j%2 else STEEL, Basis(X, 0.6+j*0.1))


func _chime_pos(i: int) -> Vector3:
	return X*(i-1.5)*24+Y*(i*6-9)+Z*sin(i*2.0)*8


func _chimes() -> void:
	for i in 4:
		var p: Vector3 = _chime_pos(i)
		var h := 32-i*3
		_rod(p+Y*h, p-Y*h, 13, INDIGO, TAPER)
		for j in 6:
			var dir := Basis(Y, j*TAU/6)*Z
			_rod(p+Y*h+dir*6, p-Y*h+dir*5, 2, JADE)
			_rod(p+Y*h+dir*8, p+dir*6, 1, VIOLET, TIP)
		for j in 3:
			_part(p+Y*(h-j*4), Vector3(18, 2, 18), JADE if j == 1 else CYAN, TUBE)
		_rod(p-Y*h, p-Y*(h+9), 8, VIOLET, TIP)
		_ring(p-Y*(h+6), 10, 0.6, 0.6, CYAN, Basis(X, PI/2))


func _splice() -> void:
	_rod(-X*59, -X*28, 35, DARK)
	_rod(X*31, X*61, 43, INDIGO, TAPER)
	for j in 4:
		_rod(-X*(32+j*7), -X*(35+j*7), 37, ORANGE if j%2 else STEEL)
		_rod(X*(33+j*7), X*(34+j*7), 44-j*3, VIOLET)
	for j in 10:
		var d := Basis(X, TAU*j/10)*Z
		_rod(X*40+d*18, X*13+d*6, 7, JADE, TIP)
		var p: Vector3 = -X*28+d*13
		for i in range(1, 19):
			var t := i/18.0
			var q := X*(59*t-28)+Basis(X, t*5)*d*(12-5*sin(t*PI))+Y*sin(t*TAU)*4
			_rod(p, q, 3, [RED, ORANGE, WHITE, DARK][j%4] if i < 12 else CYAN)
			p = q


func _lens(parent: Node3D) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 24
	sphere.height = 48
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/survey_lens.gdshader")
	SectorVisuals.mesh(parent, sphere, ORIGIN, material)
	for i in 3:
		var plane := Basis(Z, -0.32)*Basis(X, 1.24+i*0.06)
		_ring(Vector3.ZERO, 33+i*6, 0.55, 0.36, VIOLET if i else CYAN, plane, 64)
		for j in 23:
			var r := plane*Basis(Z, j*2.4+i)
			_part(r*Y*(32+i*6+j%5), Vector3(1+j%6, 0.8, 0.7), AMBER if j%3 else CYAN, Kit.BLOCK, r)
