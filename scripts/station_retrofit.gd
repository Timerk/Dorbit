class_name StationRetrofit
extends RefCounted
## Outpost 01 additions in the same local metres as outpost-01-collision.json.
## Batch every unlocked sector into one hull surface and one lamp surface.

const FRAME := Color("394762")
const STEEL := Color("8299b1")
const CERAMIC := Color("e1e9ed")
const OCHRE := Color("ef912d")
const BUILDING := 1
const DISRUPTED := 3

var hull := SurfaceTool.new()
var lamps := SurfaceTool.new()
var building: bool
var light_color: Color


static func decorate(parent: Node3D, stages: PackedByteArray) -> void:
	if stages.count(0) == stages.size():
		return
	var builder := StationRetrofit.new()
	var part := MeshInstance3D.new()
	part.name = "StationRetrofit"
	part.mesh = builder.build(stages)
	parent.add_child(part)


func build(stages: PackedByteArray) -> ArrayMesh:
	hull.begin(Mesh.PRIMITIVE_TRIANGLES)
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sector in stages.size():
		if stages[sector] == 0:
			continue
		building = stages[sector] == BUILDING
		light_color = Color("ffac32") if building else Color("38e7ff")
		if stages[sector] == DISRUPTED:
			light_color = Color("bd3827")
		match sector:
			0: sensor_wing()
			1: supply_racks()
			2: engineering()
			3: decoder()
	var mesh := ArrayMesh.new()
	for surface: SurfaceTool in [hull, lamps]:
		var finish := StandardMaterial3D.new()
		finish.vertex_color_use_as_albedo = true
		finish.vertex_color_is_srgb = true
		finish.metallic = 0.32
		finish.roughness = 0.46
		if surface == lamps:
			finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		else:
			finish.albedo_texture = load("res://assets/sector/outpost-01_pearl.png")
		surface.set_material(finish)
		surface.index()
		surface.commit(mesh)
	return mesh


# The upper maintenance decks have short floors. Extend the trusses into
# the unoccupied front of the existing floor, brow and jamb boxes only.
func sensor_wing() -> void:
	for y in [106.0, 132.0]:
		for edge: int in [-1, 1]:
			var rail := Vector3(0, y + edge * 9, 13)
			box(rail, Vector3(28, 1.8, 2.8), STEEL)
			box(rail + Vector3(0, 0, 1.42), Vector3(15, 1, .2), light_color)
			var x := 13.0 * edge
			box(Vector3(x, y, 13), Vector3(1.7, 17, 1.7), OCHRE if building else FRAME)
			for post in [-13, 13]:
				box(Vector3(post, y + edge * 9, 2), Vector3(1.8, 1.7, 20), FRAME)
			if building:
				box(Vector3(x, y, 6), Vector3(1, 17, 1), STEEL)
				box(Vector3(x, y, 9.5), Vector3(.9, 17, .9), OCHRE, Basis(Vector3.RIGHT, .4))
				continue
			box(Vector3(x, y, 8), Vector3(1.95, 16.4, 11.8), CERAMIC)
			box(Vector3(x, y, 14), Vector3(2, 11, .8), light_color)
			var face := Vector3(edge * 14.04, y, 7.9)
			box(face, Vector3(.18, 12, 10.6), FRAME)
			for i in 16:
				var radial := Basis(Vector3.RIGHT, TAU * i / 16)
				box(face + radial * Vector3(edge * .13, 4.3, 0), Vector3(.14, 1.2, 1.51),
					STEEL if i % 4 == 0 else light_color, radial)
			box(face + Vector3(edge * .13, 0, 0), Vector3(.14, 3.5, 3.5),
				light_color, Basis(Vector3.RIGHT, PI / 4))
		if not building:
			box(Vector3(0, y - 9, 2), Vector3(24.4, 1.6, 20), CERAMIC)


func supply_racks() -> void:
	# Two cargo spines wrap the forward and aft faces of the pressure tanks.
	for x in [-23.5, 23.5]:
		for side: int in [-1, 1]:
			var z := 1.0 + side * 8.75
			for dx in [-2.7, 2.7]:
				box(Vector3(x + dx, 27, z - side * .7), Vector3(.82, 88, 1.65), STEEL)
			for i in 6:
				var center := Vector3(x, -10 + i * 14.8, z)
				box(center - Vector3(0, 0, 1.3 * side), Vector3(6.4, 2, 2.6), FRAME)
				box(center, Vector3(5.8, 1.3, .66), light_color)
				if building:
					box(center + Vector3(0, 7, 0), Vector3(.9, 13, .6), OCHRE,
						Basis(Vector3.BACK, .36))
				else:
					box(center + Vector3(0, 7.4, -.6 * side), Vector3(6.45, 11.8, 1.75),
						OCHRE if i % 3 == 1 else CERAMIC)
					box(center + Vector3(0, 7.4, .32 * side), Vector3(4.9, 7, .12), FRAME)
					for dx in [-1.25, 1.25]:
						box(center + Vector3(dx, 7.4, .43 * side), Vector3(.7, 6, .1), STEEL)


func engineering() -> void:
	# Segmented heat jackets over the four stepped power arms.
	for arm in 4:
		var turn := Basis(Vector3.UP, arm * PI / 2)
		for segment: Vector3 in [Vector3(33, -29.5, 7), Vector3(61, -28, 5), Vector3(79, -27.2, 3.5)]:
			var count := 4 if segment.x < 40 else 2
			var pitch := 8.0 if count == 4 else (10.0 if segment.x < 70 else 6.0)
			var height := segment.z * 1.6
			for side: int in [-1, 1]:
				for i in count:
					var x := segment.x + (i - (count - 1) * .5) * pitch
					var panel := Vector3(x, segment.y, side * segment.z)
					box(turn * panel, Vector3(.9, height, .33), OCHRE, turn)
					if not building:
						for offset in [-1, 1]:
							box(turn * (panel + Vector3(0, offset * height * .32, 0)),
								Vector3(pitch - .55, height * .29, .45), CERAMIC if i % 2 else STEEL, turn)
					box(turn * (panel + Vector3(0, 0, side * .18)),
						Vector3(pitch - 1.5, height * .18, .13), light_color, turn)


func decoder() -> void:
	# Offset companion reflector beside the original command dish.
	for x in [6, 10, 14]:
		box(Vector3(x, 168, 4), Vector3(1, 16, 1), STEEL)
		box(Vector3(x, 176, 4), Vector3(1.2, 1.5, 1.2), light_color)
	box(Vector3(9, 169, 4), Vector3(11, 2, 2), OCHRE if building else FRAME)
	box(Vector3(9, 170, 5), Vector3(2, 2, 2.5), FRAME)
	var center := Vector3(9, 170, 6)
	var tilt := Basis(Vector3.UP, .32) * Basis(Vector3.RIGHT, -.28)
	for i in 20:
		var radial := tilt * Basis(Vector3.BACK, TAU * i / 20)
		box(center + radial * Vector3(0, 6.1, 2), Vector3(2, .75, .85),
			light_color if i % 5 else FRAME, radial)
		if building and i % 4:
			continue
		box(center + radial * Vector3(0, 3.15, .95), Vector3(.4 if building else 1.93, 6, .55),
			STEEL if i % 4 == 0 else CERAMIC, radial * Basis(Vector3.RIGHT, .31))
	if not building:
		box(center + tilt.z * 2.7, Vector3(1, 1, 6), FRAME, tilt)
		box(center + tilt.z * 5.8, Vector3(1.6, 1.6, 1), light_color, tilt)
		for y in [190, 196, 203]:
			box(Vector3(4, y, -10), Vector3(2, 3, 2), light_color)


func box(center: Vector3, size: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var surface := lamps if color == light_color else hull
	surface.set_color(color)
	var half := basis.scaled_local(size * .5)
	for axis in 3:
		var u := half[(axis + 1) % 3]
		var v := half[(axis + 2) % 3]
		for sign_value: int in [-1, 1]:
			var face := center + half[axis] * sign_value
			var right := u * sign_value
			surface.set_normal(basis[axis] * sign_value)
			for corner: Vector3 in [-right - v, -right + v, right + v, right + v, right - v, -right - v]:
				surface.set_uv(Vector2(corner.dot(right.normalized()), corner.dot(v.normalized())) / 13.0)
				surface.add_vertex(face + corner)
