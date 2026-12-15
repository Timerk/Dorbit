class_name FieldTerrain
extends RefCounted
## Physical fragments in the outer sectors. The server and lazy scenery pass
## walk identical placements, with one shape per rock or severed assembly.

# Local to M2. A break in the vein leaves both ends of the conveyor open.
const VEINS := [
	Vector3(-2920, -180, 680), Vector3(-3030, -410, -120),
	Vector3(-2910, -650, -1000), Vector3(-2670, -685, -1960),
	Vector3(-1440, -330, -2540), Vector3(-690, -80, -2790),
]
const RADII := [119, 68, 51, 38, 29, 21, 14, 9]


static func build(parent: Node3D, map: int, visuals: bool) -> void:
	var field := Node3D.new() if visuals else StaticBody3D.new()
	field.name = "FieldDebris" if visuals else "FieldHull"
	field.position = SectorMaps.origin(map)
	parent.add_child(field)
	if map == 1:
		_veins(field, visuals)
		return

	var yard := Fragments.new() if visuals else null
	var hub: Vector3 = ExpeditionSites.HUBS[map]
	for side: int in [-1, 1]:
		match map:
			0:
				# Broken strings of girders curve away from the Aegis bore.
				for i in 5:
					var p := hub + Vector3(side*(660 + 152*i), 360 - i*i*31 + side*85, 180 + i*82)
					if visuals:
						yard.girder(p, i, side)
					else:
						_box(field, p, Vector3(130, 55, 59))
			2:
				# Detached engine banks, with one nacelle torn out of line.
				for i in 4:
					var p := hub + Vector3(side*(785 + 122*(i%2)), -185 + 129*(i/2), side*275)
					if i == 3:
						p += Vector3(side*196, 134, -368)
					if visuals:
						yard.engine(p, i, side)
					else:
						_box(field, p, Vector3(102, 102, 288))
			3:
				for i in 5:
					var p := hub + Vector3(side*(710 + 102*i), 225*sin(i*1.7), side*(315 - 146*i))
					var height := 320.0 - 51.0*i
					if visuals:
						yard.reed(p, height, side)
					else:
						_box(field, p, Vector3(49, height, 49))
	if visuals:
		yard._finish(field)


static func _box(field: Node3D, p: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.position = p
	collider.shape = shape
	field.add_child(collider)


static func _veins(field: Node3D, visuals: bool) -> void:
	var batches: Array[MultiMesh] = []
	if visuals:
		for variant in 3:
			var source := (load("res://assets/sector/asteroid-%d.glb" % variant) as PackedScene).instantiate()
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
			batch.instance_count = VEINS.size()*RADII.size()/3
			source.free()
			batches.append(batch)
			var node := MultiMeshInstance3D.new()
			node.multimesh = batch
			node.material_override = SectorVisuals.asteroid_surface(1, variant)
			field.add_child(node)
	var rng := RandomNumberGenerator.new()
	rng.seed = 32377
	for k in VEINS.size():
		for i in RADII.size():
			var radius: float = RADII[i] * rng.randf_range(0.82, 1.15)
			var p: Vector3 = VEINS[k]
			if i:
				var angle := k*1.31 + TAU*i/7
				p += Vector3(cos(angle), rng.randf_range(-0.65, 0.65), sin(angle))*rng.randf_range(236, 331)
			if visuals:
				var index := k*RADII.size()+i
				var batch := batches[index%3]
				# Fit the irregular, off-centre GLBs to their spherical hulls.
				var bounds := batch.mesh.get_aabb()
				var rotation := Basis.from_euler(Vector3(i*1.73, k*2.35, index*0.49))
				var axes := rotation.scaled_local(Vector3.ONE*2.0*radius / bounds.size)
				batch.set_instance_transform(index/3, Transform3D(axes, p - axes*bounds.get_center()))
			else:
				var shape := SphereShape3D.new()
				shape.radius = radius
				var collider := CollisionShape3D.new()
				collider.shape = shape
				collider.position = p
				field.add_child(collider)


# Use the same panel shader, profile batches and paint as the nearby hub.
class Fragments extends ExpeditionLandmarks:
	func girder(p: Vector3, index: int, side: int) -> void:
		mount = Transform3D(Basis(X, side*index*0.53), p)
		_part(Vector3.ZERO, Vector3(124, 26, 34), VOID)
		for s: int in [-1, 1]:
			_truss(Vector3(-62, 0, s*19), Vector3(62, 0, s*19), Y*15, 8, STEEL)
			for j in 5:
				if (j + index + s)%4 == 0:
					continue
				var center := Vector3(24*j-48, s*18, 0)
				_part(center, Vector3(22, 7, 42), IVORY if j else RUST)
				_part(center + Y*s*4, Vector3(16, 2, 24), FRAME)
			_part(Vector3(29*s, 0, 0), Vector3(8, 46, 47), BRASS)
			_part(Vector3(29*s, 0, 0), Vector3(4, 48, 49), FRAME)
			for k in 3:
				var duct := Vector3(62*s, k*7-7, 9*sin(k*2.0+index))
				_part(duct, Vector3(8, 4, 8), STEEL, BARREL, Basis(Z, PI/2))
				_beam(duct, duct + Vector3(s*(4+k), k*3, s*6), 2, RUST, BARREL)

	func engine(p: Vector3, index: int, side: int) -> void:
		mount = Transform3D(Basis(X, side*PI/2), p)
		_part(Y*31, Vector3(92, 224, 92), FRAME, BARREL)
		for j in 8:
			var turn := Basis(Y, j*TAU/8)
			if (index+j)%7:
				_part(turn*Vector3(0, 46, 45), Vector3(35, 177, 12), STEEL if j%3 else RUST, BLOCK, turn)
			# Ribs, shorn return pipes and a recessed turbine throat.
			_part(turn*Vector3(0, 12, 51), Vector3(18, 83, 4), VOID, BLOCK, turn)
			for k in 6:
				_part(turn*Vector3(0, k*12-18, 54), Vector3(16, 5, 6), STEEL, BLOCK, turn*Basis(X,0.33))
			var line := turn*Z*53
			_beam(line+Y*90, line+Y*(114+(index+j)%4*8), 5, BRASS if j%3 else STEEL, BARREL)
			_part(turn*Vector3(0, -108, 38), Vector3(30, 66, 12), FRAME, BLOCK, turn*Basis(X, -0.22))
			_part(turn*Vector3(0, 118, 45), Vector3(29, 30, 10), VOID, BLOCK, turn)
		for y in [-71, -52, 73, 92]:
			_part(Y*y, Vector3(106, 9, 106), BRASS if y == -52 else VOID, BARREL)
		_part(-Y*85, Vector3(64, 18, 64), VOID, BARREL)
		_part(-Y*95, Vector3(47, 3, 47), RUST if index else FIRE, BARREL)
		_part(-Y*97, Vector3(37, 3, 37), VOID, BARREL)
		_part(-Y*103, Vector3(16, 14, 16), STEEL, BARREL)
		for j in 16:
			var blade := Basis(Y, j*TAU/16)
			_part(blade*Vector3(0,-102,15), Vector3(2, 6, 14), FRAME, BLOCK, blade*Basis(Y,0.38))
		_part(Y*144, Vector3(77, 5, 77), VOID, BARREL)
		_part(Y*147, Vector3(45, 5, 45), STEEL, BARREL)
		_part(Y*150, Vector3(33, 3, 33), FRAME, BARREL)

	func reed(p: Vector3, height: float, side: int) -> void:
		mount = Transform3D(Basis(X, PI if side < 0 else 0.0), p)
		_part(Vector3.ZERO, Vector3(26, height, 26), GLASS, BARREL)
		for j in 6:
			var turn := Basis(Y, j*TAU/6)
			_part(turn*Z*14, Vector3(2, height*0.86, 2), LILAC if j%2 else JADE, BLOCK, turn)
			_beam(turn*Z*14-Y*height*0.1, turn*Z*26, 6, JADE, SPIRE)
			_beam(turn*Z*14+Y*height*0.1, turn*Z*26, 4, GLASS, SPIRE)
			for s: int in [-1, 1]:
				var length := height*(0.24 + 0.06*((j + s + 3)%3))
				var center := turn*Z*18 + Y*s*(height*0.095 + length*0.5)
				_part(center, Vector3(15, length, 12), JADE if j%3 else GLASS, SPIRE, turn*Basis(X, PI if s < 0 else 0.0))
		for s: int in [-1, 1]:
			_part(Y*s*height*0.1, Vector3(49, 8, 49), VOID, BARREL)
			_part(Y*s*height*0.46, Vector3(30, 3, 30), ICE, BARREL)
			for k in 3:
				var d := 45-k*5
				_part(Y*s*(height*0.1+6+k*4), Vector3(d, 2, d), JADE, BARREL)
