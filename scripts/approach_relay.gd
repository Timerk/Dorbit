extends "res://scripts/expedition_landmarks.gd"
## Outpost 01 navigation transponder. The antenna points back toward the
## station. Keep the centre of the installation field clear for autopilot.

const AXLE := Basis(X, PI / 2)
const DISH := Transform3D(Basis(X, -0.46) * Basis(Y, -0.29), Vector3(0, 1.65, 1.55))
const GOLD := Color("eba640")
const PORCELAIN := Color("f6f2df")
const CELLS := Color("3268b8")
const STATUS := Color("50ffe680")


func install(parent: Node3D, spill: OmniLight3D) -> ShaderMaterial:
	var radio := Node3D.new()
	radio.name = "ApproachRelay"
	radio.position.y = -11.8
	radio.rotation.y = -PI - 0.39
	parent.add_child(radio)
	var lamps := preload("res://scripts/expedition_landmarks.gd").new()
	_bus(lamps)
	_wings(lamps)
	mount = DISH
	lamps.mount = DISH
	_reflector(radio, lamps)
	_finish(radio)
	var circuit := Node3D.new()
	circuit.name = "NavigationLights"
	radio.add_child(circuit)
	lamps._finish(circuit)
	var lights := ShaderMaterial.new()
	lights.shader = preload("res://shaders/relay_lights.gdshader")
	for batch: MultiMeshInstance3D in circuit.get_children():
		batch.material_override = lights
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spill.name = "FeedLight"
	spill.position = DISH * (Z * 3.8)
	spill.omni_range = 10.0
	spill.light_color = Color("38ffcf")
	spill.light_energy = 1.65
	spill.distance_fade_enabled = true
	spill.distance_fade_begin = 125
	circuit.add_child(spill)
	return lights


func _bus(lamps: ExpeditionLandmarks) -> void:
	_part(-Y * 2.4, Vector3(3.6, 8.6, 3.6), VOID, BARREL)
	for y: float in [-6.4, -5.85, -2.8, -1.6, 0.7]:
		_part(Y * y, Vector3(4.12, 0.32, 4.12), STEEL, BARREL)
	_part(-Y * 7.3, Vector3(2.15, 1.65, 2.15), STEEL, SHOULDER)
	_part(-Y * 8.3, Vector3(2.5, 0.55, 2.5), VOID, BARREL)
	lamps._part(-Y * 8.45, Vector3(2.55, 0.16, 2.55), STATUS, BARREL)
	for i in 12:
		var rot := Basis(Y, i * TAU / 12)
		var spine := rot.z * 1.83
		_part(spine - Y * 4.32, Vector3(0.88, 2.58, 0.33), PORCELAIN if i % 3 else RUST, BLOCK, rot)
		_part(spine * 1.1 - Y * 4.9, Vector3(0.58, 0.64, 0.12), VOID, BLOCK, rot)
		for row in 3:
			_part(spine * 1.14 - Y * (4.72 + row * 0.18), Vector3(0.51, 0.05, 0.07), STEEL, BLOCK, rot)
		_part(spine + Y * 0.12, Vector3(0.93, 1.24, 0.36), GOLD, BLOCK, rot)
		lamps._part(spine * 1.06 - Y * 2.2, Vector3(0.87, 0.43, 0.14), STATUS, BLOCK, rot)
		if i % 3 == 0:
			var tip := rot.z * 3.35 - Y * (9.6 if i == 6 else 7.4)
			_beam(spine - Y * 5.75, tip, 0.16, STEEL, BARREL)
			_part(tip, Vector3(0.28, 0.72, 0.28), GOLD, BARREL)
			lamps._part(tip - Y * 0.41, Vector3(0.18, 0.13, 0.18), STATUS, BARREL)
	# Back stays support the dish mount above the equipment drum.
	for side in [-1, 1]:
		var base := Vector3(side * 1.5, 0.5, -0.6)
		_beam(base, Vector3(side * 1.8, 3.9, -1.2), 0.5, IVORY)
		_beam(base, Vector3(side * 1.8, 3.9, -1.2) + Z, 0.22, GOLD, BARREL)
		_beam(Vector3(side * 1.8, 3.9, -1.2), DISH * Vector3(side * 2.1, 1.8, 0.03), 0.51, FRAME)


func _wings(lamps: ExpeditionLandmarks) -> void:
	for side: int in [-1, 1]:
		var axis := X * side
		var hub := Vector3(0, -3.1, -0.3)
		_beam(hub, hub + axis * 6.7, 0.68, FRAME, BARREL)
		for x: float in [2.35, 3.9, 5.85]:
			_beam(hub + axis * x, hub + axis * (x + 0.48), 1.12, GOLD, BARREL)
		for sign_y: int in [-1, 1]:
			var elbow := hub + axis * 3.4
			var corner := hub + axis * 6.6 + Y * sign_y * 2.5
			_beam(elbow, corner, 0.19, STEEL)
			_beam(elbow, elbow.lerp(corner, 0.52), 0.31, RUST)
			_beam(elbow.lerp(corner, 0.44), elbow.lerp(corner, 0.49), 0.34, PORCELAIN)
			_beam(hub + axis * 4.2 + Y * sign_y * 0.37, hub + axis * 6.55 + Y * sign_y * 0.37, 0.12, BRASS, BARREL)
		mount = Transform3D(Basis(X, -0.32), hub)
		for col in 4:
			var pos := axis * (7.72 + col * 2.88)
			_part(pos, Vector3(2.79, 6.25, 0.21), STEEL)
			for edge: int in [-1, 1]:
				var cap := pos + Y * 3.08 * edge
				_part(cap, Vector3(2.64, 0.16, 0.33), IVORY)
				_part(cap + axis * 1.15, Vector3(0.26, 0.2, 0.41), GOLD)
			for face: int in [-1, 1]:
				var front := pos + Z * 0.122 * face
				_part(front, Vector3(2.6, 6.02, 0.06), CELLS if face > 0 else FRAME)
				for strip in 7:
					_part(front + Z * 0.04 * face + Y * (strip - 3) * 0.75, Vector3(2.61, 0.037, 0.024), BRASS)
				for rail in 3:
					_part(front + Z * 0.05 * face + X * (rail - 1) * 0.65, Vector3(0.028, 6.0, 0.04), STEEL)
			_part(pos - Z * 0.25, Vector3(2.94, 0.33, 0.25), VOID)
		_part(axis * 17.96, Vector3(0.41, 6.52, 0.53), RUST)
		for end: int in [-1, 1]:
			var p := axis * 17.96 + Y * end * 3.1
			_part(p, Vector3(0.58, 0.68, 0.62), PORCELAIN)
			lamps._part(hub + mount.basis * (p + Y * end * 0.4), Vector3(0.39, 0.17, 0.42), STATUS)
		mount = Transform3D.IDENTITY


func _reflector(parent: Node3D, lamps: ExpeditionLandmarks) -> void:
	# The radial panels follow a paraboloid. Recess each joint to leave
	# the bronze frame visible between the ceramic petals.
	var skin := SurfaceTool.new()
	skin.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 32:
		var rot := Basis(Z, TAU * i / 32.0)
		var axis := rot.x
		var rim := axis * 6.45 + Z * 2.1
		_part(rim, Vector3(0.28, 1.29, 0.46), RUST if i % 8 in [0, 1] else STEEL, BLOCK, rot)
		lamps._part(rim + Z * 0.235, Vector3(0.12, 1.16, 0.055), STATUS, BLOCK, rot)
		for ring in 4:
			var r := 0.86 + ring * 1.39
			var edge := r + 1.39
			_beam(axis * r + Z * (r*r*0.05 - 0.1), axis * edge + Z * (edge*edge*0.05 - 0.1), 0.16, FRAME)
			var paint := PORCELAIN if (i + ring) % 4 else IVORY
			if ring == 3 and i % 8 in [0, 1]:
				paint = GOLD
			for corner in [Vector2(0,0), Vector2(0,1), Vector2(1,1), Vector2(0,0), Vector2(1,1), Vector2(1,0)]:
				var radius := lerpf(r + 0.02, edge - 0.02, corner.x)
				var spoke := Basis(Z, TAU * (i + lerpf(0.018, 0.982, corner.y)) / 32.0).x
				skin.set_color(paint.srgb_to_linear())
				skin.set_uv(Vector2(spoke.x, spoke.y) * radius * 0.26)
				skin.set_normal((Z - spoke * 0.1 * radius).normalized())
				skin.add_vertex(spoke * radius + Z * 0.05 * radius * radius)
		if i % 4 == 0:
			_beam(Z * -1.35 + axis * 0.7, rim - Z * 0.25, 0.15, BRASS, BARREL)
			_part(rim + Z * 0.07, Vector3(0.63, 0.35, 0.66), PORCELAIN, BLOCK, rot)
			_part(rim + axis * 0.24, Vector3(0.42, 0.98, 0.51), FRAME, BLOCK, rot)
			for side: int in [-1, 1]:
				_part(rim + axis * 0.28 + rot.y * side * 0.32 + Z * 0.28, Vector3(0.29, 0.17, 0.12), GOLD, BLOCK, rot)
		if i % 8 == 4:
			_beam(rim, Z * 5.0 + axis * 0.4, 0.115, FRAME, BARREL)
			_beam(rim, rim.lerp(Z * 5.0 + axis * 0.4, 0.17), 0.21, GOLD, BARREL)
	var reflector := MeshInstance3D.new()
	reflector.name = "Reflector"
	reflector.transform = DISH
	skin.generate_tangents()
	reflector.mesh = skin.commit()
	var enamel := StandardMaterial3D.new()
	enamel.vertex_color_use_as_albedo = true
	enamel.normal_enabled = true
	enamel.normal_texture = load("res://assets/sector/outpost-01_normal.png")
	enamel.normal_scale = 0.23
	enamel.cull_mode = BaseMaterial3D.CULL_DISABLED
	enamel.metallic = 0.37
	enamel.roughness = 0.45
	reflector.material_override = enamel
	parent.add_child(reflector)
	_part(-Z * 0.56, Vector3(2.28, 1.66, 2.28), FRAME, BARREL, AXLE)
	_part(Z * 0.35, Vector3(1.69, 0.24, 1.69), GOLD, BARREL, AXLE)
	lamps._part(Z * 0.49, Vector3(1.36, 0.08, 1.36), STATUS, BARREL, AXLE)
	_part(Z * 4.87, Vector3(1.27, 1.08, 1.27), VOID, BARREL, AXLE)
	_part(Z * 4.34, Vector3(1.68, 0.48, 1.68), GOLD, SHOULDER, AXLE)
	for tooth in 12:
		var rot := Basis(Z, tooth * TAU / 12)
		_part(Z * 4.8 + rot.x * 0.64, Vector3(0.13, 0.14, 0.42), STEEL, BLOCK, rot)
	lamps._part(Z * 5.13, Vector3(1.37, 0.29, 1.37), STATUS, BARREL, AXLE)
	_part(Z * 5.53, Vector3(0.93, 0.33, 0.93), IVORY, BARREL, AXLE)
	lamps._part(Z * 5.72, Vector3(0.57, 0.12, 0.57), STATUS, BARREL, AXLE)
