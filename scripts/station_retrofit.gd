class_name StationRetrofit
extends RefCounted
## Outpost 01 additions in the same local metres as outpost-01-collision.json.
## Batch every unlocked sector into one hull surface and one lamp surface.

const RECESS := Color("121a28")
const COBALT := Color("2354ad")
const FRAME := Color("394762")
const STEEL := Color("8299b1")
const CERAMIC := Color("e1e9ed")
const OCHRE := Color("ef912d")
const BUILDING := 1
const DISRUPTED := 3

var hull := SurfaceTool.new()
var lamps := SurfaceTool.new()
var mount: Transform3D
var building: bool
var light_color: Color
var core_color: Color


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
		core_color = light_color.lerp(Color.WHITE, .24)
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
		finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if surface == lamps:
			finish.emission_enabled = true
			finish.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			finish.emission = Color.WHITE
			finish.emission_energy_multiplier = 2.2
		else:
			finish.albedo_texture = load("res://assets/sector/outpost-01_pearl.png")
			finish.normal_enabled = true
			finish.normal_texture = load("res://assets/sector/outpost-01_normal.png")
			finish.roughness_texture = load("res://assets/sector/outpost-01_finish.png")
			finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			finish.metallic = 1.0
			finish.metallic_texture = finish.roughness_texture
			finish.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		surface.set_material(finish)
		surface.index()
		surface.commit(mesh)
	return mesh


# The habitat belt leaves only 25 cm of trim depth. Stepped annular
# faces form a flush optical receiver between the windows and the stencil.
func sensor_wing() -> void:
	for side: int in [-1, 1]:
		var aim := Basis(Vector3.UP, PI if side < 0 else 0.0)
		for edge: int in [-1, 1]:
			mount = Transform3D(aim, Vector3(11.5 * edge, 146.8, -4 + 31 * side))
			box(Vector3.ZERO, Vector3(8.35, 8.05, .09), RECESS)
			for i in 4:
				var turn := Basis(Vector3.BACK, i * PI / 2)
				box(turn * Vector3(3.21, 3.2, .08), Vector3(1.48, 1.44, .1), FRAME, turn)
				plate(turn * Vector3(3.45, 3.42, .14), .48, .48, STEEL, turn)
				plate(turn * Vector3(3.45, 3.42, .15), .22, .22, RECESS, turn)
			for i in 32:
				ring(i, 32, 3.65, .18, 3.99, .06, STEEL if i % 8 else OCHRE)
				ring(i, 32, 3.38, .11, 3.64, .18, FRAME)
				if building and i % 8 >= 2:
					continue
				ring(i, 32, 2.92, .15, 3.33, .1, light_color, .06, true)
				ring(i, 32, 2.15, .16, 2.86, .22, CERAMIC if i % 8 > 1 else COBALT, .045)
				ring(i, 32, 1.94, .08, 2.15, .16, STEEL)
				if not building:
					ring(i, 32, 1.44, .13, 1.86, .08, FRAME)
					ring(i, 32, 1.22, .2, 1.44, .13, STEEL)
					ring(i, 32, .88, .18, 1.22, .2, RECESS)
					ring(i, 32, .21, .24, .88, .18, light_color, 0, true)
			if not building:
				plate(Vector3(0, 0, .23), .5, .5, core_color)


# Fit a short rack on either side of the moving inspection track. Leave
# both pump rotors exposed on the starboard column.
func supply_racks() -> void:
	for x: int in [-1, 1]:
		for side: int in [-1, 1]:
			var aim := Basis(Vector3.UP, PI if side < 0 else 0.0)
			for i in 6:
				if side > 0 and (i == 1 or (x > 0 and i in [0, 2])):
					continue
				var y := -3 + i * 14.8
				mount = Transform3D(aim, Vector3(23.5 * x, y, 1 + side * 9))
				box(Vector3(0, -6.56, -1.32), Vector3(6.32, 1.53, 2.82), FRAME)
				lens(Vector3(0, -6.56, .11), 3.32, .69)
				for end: float in [-1.0, 1.0]:
					box(Vector3(end * 2.76, 0, -1.2), Vector3(.66, 14.8, 2.49), STEEL)
					plate(Vector3(end * 2.76, -6.56, .115), .47, .83, OCHRE)
				if building:
					box(Vector3(0, .2, -.55), Vector3(.58, 12.52, .78), OCHRE,
						Basis(Vector3.BACK, .42 * x))
					continue
				var load_type := (i + x + side + 4) % 3
				var paint: Color = [CERAMIC, OCHRE, COBALT][load_type]
				box(Vector3(0, 0, -1.13), Vector3(5.3, 11.46, 2.42), paint)
				plate(Vector3(0, 0, .1), 4.49, 8.04, RECESS)
				var count := 3 if load_type == 0 else 5
				for rib in count:
					var width := 4.16 / count
					var dx := (rib - (count - 1) * .5) * width
					box(Vector3(dx, 0, .13), Vector3(width - .18, 7.72, .1), paint)
					plate(Vector3(dx - width * .27, 0, .19), width * .15, 7.61, STEEL)
				plate(Vector3(0, -4.85, .11), 4.65, .71, FRAME)
				for label in 6:
					plate(Vector3(-1.91 + .48 * label, -4.85, .12), .28, .5, CERAMIC)
				for end: float in [-1.0, 1.0]:
					box(Vector3(0, end * 3.03, .17), Vector3(4.85, .58, .12), FRAME)
					for dx in [-1.98, 1.98]:
						plate(Vector3(dx, end * 3.03, .24), .54, .32, OCHRE)
				plate(Vector3(0, 0, .2), 1.54, 1.51, RECESS)
				plate(Vector3(0, 0, .21), .78, .78, CERAMIC, Basis(Vector3.BACK, PI / 4))
				plate(Vector3(0, 0, .22), .18, 1.35, RECESS)
				for tag in load_type + 1:
					plate(Vector3(-1.85 + tag * .46, 4.71, .1), .26, .8, FRAME)


# A recessed coolant strip between staggered cladding and an exhaust grille.
func engineering() -> void:
	for arm in 4:
		var turn := Basis(Vector3.UP, arm * PI / 2)
		for segment: Vector3 in [Vector3(33, -29.5, 7), Vector3(61, -28, 5), Vector3(79, -27.2, 3.5)]:
			var count := 4 if segment.x < 40 else 2
			var pitch := 8.0 if count == 4 else (10.0 if segment.x < 70 else 6.0)
			var height := segment.z * 1.56
			for side: int in [-1, 1]:
				for i in count:
					var x := segment.x + (i - (count - 1) * .5) * pitch
					var origin := turn * Vector3(x, segment.y, side * segment.z)
					var face := turn * Basis(Vector3.UP, PI if side < 0 else 0.0)
					mount = Transform3D(face, origin)
					jacket(pitch, height, i)


func jacket(width: float, height: float, index: int) -> void:
	box(Vector3(0, 0, -.62), Vector3(width - .15, 1.94, 1.46), RECESS)
	lens(Vector3(0, 0, .12), width - 2.1, 1.12)
	for end: float in [-1.0, 1.0]:
		var dx := end * (width * .5 - .61)
		box(Vector3(dx, 0, -.37), Vector3(.62, height, .96), FRAME)
		plate(Vector3(dx, 0, .14), .43, 1.05, OCHRE)
	if building:
		return
	var offset := 1.0 if index % 2 else -1.0
	var depth := (height - 2) * .5
	var mid := (1 + depth * .5) * offset
	box(Vector3(0, mid, -.5), Vector3(width - .67, depth - .16, 1.28), CERAMIC)
	plate(Vector3(0, mid, .15), width - 2.2, depth * .43, STEEL)
	plate(Vector3(0, mid, .16), width - 2.6, depth * .29, FRAME)
	for slot in 7:
		var x := (slot - 3) * (width - 3.2) / 7
		plate(Vector3(x, mid, .18), (width - 3.2) * .082, depth * .29, RECESS,
			Basis(Vector3.BACK, -.29))
	box(Vector3(0, -mid, -.63), Vector3(width - .67, depth - .16, 1.46), RECESS)
	for louver in 4:
		var y := -mid + (louver - 1.5) * depth * .21
		var point := Vector3(0, y, .17)
		plate(point, width - 1.3, depth * .115, STEEL, Basis(Vector3.RIGHT, .23))
		plate(point + Vector3(0, depth * .052, .06), width - 1.3, depth * .022, CERAMIC)
	for end: float in [-1.0, 1.0]:
		plate(Vector3(end * (width * .5 - .64), -mid, .19), .42, depth * .87, FRAME)


# The starboard roof carries the occupied watch floor. Fit the decoder to
# the port dish instead, matching the original reflector's axis and deck.
func decoder() -> void:
	mount = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-26)), Vector3(-4.2, 170, 6.4))
	for i in 40:
		ring(i, 40, 8.63, 1.69, 8.92, .5, FRAME)
		ring(i, 40, 7.97, 1.87, 8.63, 1.69, STEEL if i % 5 else OCHRE, .012)
		ring(i, 40, 7.74, 1.73, 7.97, 1.87, RECESS)
		ring(i, 40, 7.38, 1.71, 7.74, 1.73, light_color, .09, true)
		if building and i % 5:
			continue
		var panel := STEEL if i % 5 == 0 else CERAMIC
		ring(i, 40, 4.68, 1.17, 7.36, 1.71, panel, .032)
		ring(i, 40, 2.05, 1.03, 4.61, 1.16, STEEL, .032)
		ring(i, 40, 1.58, 1.22, 2.05, 1.03, FRAME)
		ring(i, 40, 1.17, 1.32, 1.58, 1.22, OCHRE, .022)
	if not building:
		for i in 3:
			var turn := Basis(Vector3.BACK, PI + TAU * i / 3)
			var base := turn * Vector3(0, 6.28, 1.52)
			box(base, Vector3(.81, 1.14, .49), FRAME, turn)
			var joint := turn * Vector3(0, .67, 5.34)
			var beam := joint - base
			var tilt := turn * Basis(Vector3.RIGHT, atan2(beam.z, beam.dot(turn.y)))
			box((base + joint) * .5, Vector3(.27, beam.length(), .28), STEEL, tilt)
		for i in 20:
			ring(i, 20, 1.16, 1.61, 1.16, .42, STEEL)
			ring(i, 20, .8, 1.82, 1.16, 1.61, FRAME)
			ring(i, 20, .8, 4.79, .8, 1.82, COBALT)
			ring(i, 20, 1.04, 4.93, .8, 4.79, STEEL)
			ring(i, 20, 1.04, 5.56, 1.04, 4.93, FRAME)
			ring(i, 20, .97, 5.94, 1.04, 5.56, light_color)
			ring(i, 20, .73, 6.08, .97, 5.94, STEEL)
			ring(i, 20, .51, 6.06, .73, 6.08, RECESS)
			ring(i, 20, .18, 6.21, .51, 6.06, light_color, 0, true)
		plate(Vector3(0, 0, 6.19), .39, .39, core_color)
	mount = Transform3D.IDENTITY
	for y in [190, 196, 203]:
		box(Vector3(4, y, -10), Vector3(1.89, 2.23, 1.89), FRAME)
		box(Vector3(4, y, -10), Vector3(2, 1.04, 2), light_color)


# Housing, luminous diffuser and a narrow hot filament.
func lens(center: Vector3, width: float, height: float) -> void:
	plate(center, width + .51, height * 1.46, STEEL)
	plate(center + Vector3.BACK * .02, width + .31, height * 1.23, RECESS)
	for side: int in [-1, 1]:
		var edge := Vector3.RIGHT * (width * .5 * side)
		var core := center + Vector3.BACK * .08
		var rim := center + Vector3.BACK * .04 + Vector3.UP * (height * .5 * side)
		quad(core - edge, rim - edge, rim + edge, core + edge, light_color, true)


func ring(i: int, count: int, inner: float, z0: float, outer: float, z1: float,
		color: Color, gap := 0.0, gradient := false) -> void:
	var a := TAU * (i + gap) / count
	var b := TAU * (i + 1 - gap) / count
	var left := Vector3(sin(a), cos(a), 0)
	var right := Vector3(sin(b), cos(b), 0)
	quad(left * inner + Vector3.BACK * z0, left * outer + Vector3.BACK * z1,
		right * outer + Vector3.BACK * z1, right * inner + Vector3.BACK * z0, color, gradient)


func plate(center: Vector3, width: float, height: float, color: Color, basis := Basis.IDENTITY) -> void:
	var u := basis.x * (width * .5)
	var v := basis.y * (height * .5)
	quad(center - u + v, center + u + v, center + u - v, center - u - v, color)


func box(center: Vector3, size: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var half := basis.scaled_local(size * .5)
	for axis in 3:
		var u := half[(axis + 1) % 3]
		var v := half[(axis + 2) % 3]
		for direction: int in [-1, 1]:
			var face := center + half[axis] * direction
			var right := u * direction
			quad(face - right + v, face + right + v, face + right - v, face - right - v, color)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, gradient := false) -> void:
	var surface := lamps if color == light_color or color == core_color else hull
	surface.set_color(color)
	var tangent := (b - a).normalized()
	var normal := (c - b).cross(tangent).normalized()
	var bitangent := normal.cross(tangent)
	surface.set_normal(mount.basis * normal)
	surface.set_tangent(Plane(mount.basis * tangent, 1.0))
	for p: Vector3 in [a, b, c, c, d, a]:
		if gradient:
			surface.set_color(core_color if p == a or p == d else color.darkened(.7))
		surface.set_uv(Vector2(p.dot(tangent), p.dot(bitangent)) / 13.0)
		surface.add_vertex(mount * p)
