class_name FieldActivity
extends RefCounted
## One shadowless batch per active hub. All motion is local to the landmark,
## so hiding the sector also stops the work without a process callback.

const Kit := preload("res://scripts/expedition_landmarks.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK

var parts: Array[Transform3D] = []
var colors := PackedColorArray()
var motion := PackedColorArray()
var lamp: Color


static func decorate(parent: Node3D, map: int, stage: int) -> void:
	if stage == 0:
		return
	var work := FieldActivity.new()
	work.lamp = [Kit.FIRE, Kit.LAMP, Kit.ICE, Color("ff263e80")][stage]
	match map:
		0: work._transmit(stage)
		1: work._haul(stage)
		2: work._weld(stage)
		3: work._resonate(stage)
		_: return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = BoxMesh.new()
	batch.instance_count = work.parts.size()
	for i in work.parts.size():
		batch.set_instance_transform(i, work.parts[i])
		batch.set_instance_color(i, work.colors[i])
		batch.set_instance_custom_data(i, work.motion[i])
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/field_activity.gdshader")
	surface.set_shader_parameter("sector", map)
	surface.set_shader_parameter("stage", stage)
	if map == 1 or map == 2:
		surface.set_shader_parameter("weather", load("res://assets/sector/freighter-panel-albedo.png"))
		surface.set_shader_parameter("plating", load("res://assets/sector/outpost-01_pearl.png"))
	var node := MultiMeshInstance3D.new()
	node.name = "FieldActivity"
	node.multimesh = batch
	node.material_override = surface
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -460, Vector3.ONE * 920)
	parent.add_child(node)


func _part(p: Vector3, size: Vector3, tint: Color, travel: Vector3, phase: float,
		rotation := Basis.IDENTITY) -> void:
	var basis := rotation.scaled_local(size)
	parts.append(Transform3D(basis, p))
	colors.append(tint)
	# Undo instance rotation and scale so shader travel is specified in metres.
	var offset := basis.inverse() * travel
	motion.append(Color(offset.x, offset.y, offset.z, phase))


func _transmit(stage: int) -> void:
	# Broken wavefronts expand from the four feed horns. Only one tests during refit.
	for i in (1 if stage == 1 else 4):
		var feed := Basis(Z, i*PI/2) * Y*290 + Z*130
		for j in 12:
			var r := Basis(Z, j*TAU/12)
			var radial := r*Y
			var path := radial*58 + Z*258
			var phase := i*0.25
			_part(feed+radial*9, Vector3(8, 1, 2), lamp, path, phase, r)
			if j%3 == 0:
				_part(feed+radial*9, Vector3(1, 1, 23), lamp, path, phase-0.085,
					Basis(Quaternion(Z, path.normalized())))


func _haul(stage: int) -> void:
	# Opposing strings of skips on the upper chords. Empty test runs before extraction.
	for side: int in [-1, 1]:
		var start := Vector3(-234*side, -168, side*19)
		var path := X*468*side
		var count := 3 if stage == 1 else 7
		for j in count:
			var phase := j/float(count) + side*0.035
			_part(start, Vector3(38, 9, 20), Kit.FRAME, path, phase)
			for s: int in [-1, 1]:
				var lip := start + Z*s*10
				_part(lip, Vector3(37, 13, 3), Kit.BRASS, path, phase)
				_part(lip+Z*s*2, Vector3(26, 3, 2), lamp, path, phase)
			if stage != 1:
				for k in 3:
					var ore := start + Y*8 + X*(k-1)*11
					_part(ore, Vector3(12, 12+j%3, 12), Color("c87234") if (k+j)%3 else Color("79452b"),
						path, phase, Basis(Vector3(1, 2, 1).normalized(), j+k*1.7))


func _weld(stage: int) -> void:
	for s: int in [-1, 1]:
		for i in (2 if stage == 1 else 4):
			var base := Vector3([-315, -130, 120, 305][i], -279, s*149)
			var path := Y*154
			var phase := i*0.37 + s*0.18
			_part(base, Vector3(49, 17, 15), Kit.STEEL, path, phase)
			_part(base+Z*s*8, Vector3(35, 12, 4), Kit.VOID, path, phase)
			_part(base+Z*s*11, Vector3(23, 2, 2), lamp, path, phase)
			for edge: int in [-1, 1]:
				var guide := base+X*edge*22-Z*s*11
				_part(guide, Vector3(8, 24, 21), Kit.BRASS, path, phase)
				_part(guide+X*edge*4, Vector3(2, 17, 15), Kit.FRAME, path, phase)
				_part(guide+Z*s*11, Vector3(9, 17, 2), Kit.VOID, path, phase)
				_part(guide+Z*s*12, Vector3(5, 11, 2), Kit.STEEL, path, phase)
			if stage == 3:
				continue
			var tip := base + Y*15 + X*(19 if i >= 2 else -19) + Z*s*5
			_part(tip-Y*4, Vector3(10, 13, 9), Kit.FRAME, path, phase)
			_part(tip+Y*3, Vector3(8, 3, 8), Kit.ICE, path, phase)
			for edge: int in [-1, 1]:
				_part(base+Y*edge*7+Z*s*9, Vector3(34, 3, 5), Kit.IVORY, path, phase)
			# Whole units in the phase identify sparks sharing the carriage's stroke.
			for k in 10:
				_part(tip, Vector3(2.5, 6, 2.5), Kit.LAMP if k%3 else Kit.FIRE,
					path, phase+2+k)


func _resonate(stage: int) -> void:
	# Each pair answers the previous one, from the inner collars to the outer tips.
	for s: int in [-1, 1]:
		for i in 4:
			var center := Vector3(s*(157+76*i), 18+35*i, -59*i)
			var h := 342-i*63
			for end: int in [-1, 1]:
				if stage == 1 and end == 1:
					continue
				for j in 12:
					var r := Basis(Y, j*TAU/12)
					var radius := 50*(1.0-i*0.14)
					var start := center + Y*end*h*0.49 + r*Z*radius
					var path := Y*end*h*0.51 - r*Z*(radius-5)
					_part(start, Vector3(12-i*2, 3, 3), lamp, path, -i*0.17, r)
