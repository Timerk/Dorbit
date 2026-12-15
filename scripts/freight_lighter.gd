extends MeshInstance3D
## A port-side cargo lighter. One opaque surface includes the suspended load,
## its open lifting frame, twin drive pods and the raised wheelhouse.

const STEEL := Color("778ca7")
const IRON := Color("263447")
const PEARL := Color("edf2ec")
const BLUE := Color("335ea2")
const ORANGE := Color("ff791b")
const ION := Color("65ddff")
const WORK := Color("ffda9d")
enum Finish { PAINT, BOX, WINDOW, LAMP }

var spill: OmniLight3D


func _ready() -> void:
	name = "FreightLighter"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_smooth_group(-1)
	lifting_frame(builder)
	wheelhouse(builder)
	drives(builder)
	builder.generate_normals()
	builder.index()
	mesh = builder.commit()
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/freight_lighter.gdshader")
	paint.set_shader_parameter("plating", load("res://assets/sector/gantry-panel-albedo.png"))
	material_override = paint
	spill = OmniLight3D.new()
	spill.light_color = WORK
	# Keep the distant hull and lamps visible without lighting the station
	# outside the pier's draw range. The extra light stalls GL on withdrawal.
	spill.distance_fade_enabled = true
	spill.distance_fade_begin = 355.0
	spill.distance_fade_length = 45.0
	spill.light_specular = 0.3
	spill.light_volumetric_fog_energy = 0.0
	spill.omni_range = 13.0
	spill.omni_attenuation = 1.0
	add_child(spill)


func travel(cycle: float) -> void:
	# Swing out towards the pilot between the port wing and the underside
	# of the maintenance pier. Ease the laden frame level at each stop.
	var angle := TAU * (cycle - 0.1)
	var rise := 0.5 + 0.5 * cos(angle)
	var swing := sin(angle)
	var arc := swing * swing
	position = Vector3(-70, -13.6, 0).lerp(Vector3(-50, 33.8, -1.6), rise)
	position += Vector3(-7, 0, 13) * arc
	rotation = Vector3(0, -0.26 * arc, -0.09 * swing)
	# The keel and roof lamps reach different surfaces. Switch the single
	# bounce between them while both are out of range of the station.
	var upper := rise > 0.5
	spill.position = Vector3(10, 8.6, 4.7) if upper else Vector3(4, -8.7, 4.4)
	spill.light_energy = 11.0 * smoothstep(0.55, 1.0, absf(2.0 * rise - 1.0))


func lifting_frame(builder: SurfaceTool) -> void:
	# A gap the full height of the truss separates the orange box from
	# the upper spine. Pair the slings with the feet of the diagonals.
	panel(builder, Vector3(-1, 4.55, 0), Vector3(21, 1.65, 4.5), PEARL, 0.52)
	panel(builder, Vector3(-1, -0.5, 0), Vector3(20, 1.2, 6), STEEL, 0.32)
	for side in [-1, 1]:
		for i in 4:
			var lean := -1.0 if i % 2 == 0 else 1.0
			panel(builder, Vector3(-7 + 4 * i, 1.9, side * 1.8),
				Vector3(1.02, 4.2, 0.82), PEARL, 0.0, lean)
	panel(builder, Vector3(-1, -4.58, 0), Vector3(17, 7.1, 7.5), ORANGE, 0.5, 0.0, Finish.BOX)
	for x in [-5, 3]:
		panel(builder, Vector3(x, -4.2, 0), Vector3(0.94, 8.18, 7.94), IRON, 0.22)
		panel(builder, Vector3(x, -0.8, 0), Vector3(2.4, 1.76, 8.24), STEEL, 0.35)
		panel(builder, Vector3(x, -7.94, 0), Vector3(2.62, 0.9, 8.12), PEARL, 0.24)
		panel(builder, Vector3(x, -8.37, 0), Vector3(1.86, 0.28, 7.65), WORK, 0.1, 0.0, Finish.LAMP)
		# Two locks on each side tie the suspended load into the cradle.
		for side in [-1, 1]:
			for y in [-7.3, -1.7]:
				panel(builder, Vector3(x, y, side * 4.12), Vector3(1.52, 1.1, 0.38), IRON, 0.2)
				panel(builder, Vector3(x, y, side * 4.33), Vector3(0.82, 0.24, 0.1), WORK, 0.0, 0.0, Finish.LAMP)


func wheelhouse(builder: SurfaceTool) -> void:
	# Raked bow, wraparound glazing and an overhanging sun visor.
	panel(builder, Vector3(10.5, 2.2, 0), Vector3(8.7, 7.36, 7.8), BLUE, 1.36, -0.22)
	panel(builder, Vector3(11.25, 1.72, 0), Vector3(9.3, 3.32, 8.62), PEARL, 0.95, 0.26)
	panel(builder, Vector3(10.28, 5.1, 0), Vector3(8.7, 3.84, 8.4), IRON, 0.72, -0.44)
	panel(builder, Vector3(11.44, 5.08, 0), Vector3(6.6, 2.1, 8.54), ION, 0.46, -0.44, Finish.WINDOW)
	panel(builder, Vector3(10.35, 5.1, 0), Vector3(0.52, 2.56, 8.65), IRON, 0.0, -0.44)
	panel(builder, Vector3(9.35, 7.1, 0), Vector3(9.44, 1.54, 9.02), STEEL, 0.56, -0.24)
	# A dark ventilation trunk separates the two upward-facing work lamps.
	panel(builder, Vector3(9.6, 7.98, 0), Vector3(6.6, 0.68, 7.44), IRON, 0.3)
	for x in [7.6, 11.6]:
		panel(builder, Vector3(x, 8.36, 0), Vector3(1.82, 0.21, 6.62), WORK, 0.09, 0.0, Finish.LAMP)
	panel(builder, Vector3(14.55, 1.64, 0), Vector3(2.35, 0.66, 8.72), WORK, 0.24, 0.0, Finish.LAMP)
	for side in [-1, 1]:
		var z := float(side) * 4.36
		panel(builder, Vector3(9.4, 1.48, z), Vector3(1.85, 3.06, 0.28), IRON, 0.3)
		panel(builder, Vector3(9.4, 1.4, z * 1.04), Vector3(1.35, 2.34, 0.14), BLUE, 0.18)
		panel(builder, Vector3(9.4, 1.96, z * 1.06), Vector3(0.82, 0.42, 0.12), ION, 0.08, 0.0, Finish.WINDOW)
		panel(builder, Vector3(11.9, 1.5, z), Vector3(2.3, 1.8, 0.24), IRON, 0.12)
		for louver in 3:
			panel(builder, Vector3(11.9, 0.93 + 0.56 * louver, z * 1.04), Vector3(2, 0.2, 0.17), STEEL)


func drives(builder: SurfaceTool) -> void:
	panel(builder, Vector3(-11, 2.2, 0), Vector3(4.4, 6.7, 7.5), IRON, 0.88)
	for side in [-1, 1]:
		var z := float(side) * 3.85
		panel(builder, Vector3(-11.5, 2.9, z), Vector3(6.6, 6.35, 4.6), BLUE, 1.25, -0.24)
		panel(builder, Vector3(-11.78, 3.68, z), Vector3(6.2, 4.4, 4.94), PEARL, 1.0, -0.36)
		panel(builder, Vector3(-11, 3.62, z), Vector3(1.34, 4.46, 5.02), ORANGE, 0.22, -0.36)
		panel(builder, Vector3(-13.08, 3.82, z * 1.65), Vector3(1.6, 2.47, 0.3), IRON, 0.2, -0.36)
		for vane in 3:
			panel(builder, Vector3(-13.3 + vane * 0.23, 4.47 - vane * 0.67, z * 1.7),
				Vector3(1.12, 0.32, 0.22), STEEL, 0.0, -0.36)
		panel(builder, Vector3(-12.4, -0.2, z), Vector3(4.6, 2.6, 4.32), IRON, 0.62)
		panel(builder, Vector3(-12.4, -1.56, z), Vector3(3.6, 0.8, 3.82), ION, 0.23, 0.0, Finish.LAMP)
		panel(builder, Vector3(-15, 2.95, z), Vector3(1.96, 4.4, 4.1), IRON, 0.57)
		panel(builder, Vector3(-16.1, 2.95, z), Vector3(0.88, 3.58, 3.72), ION, 0.27, 0.0, Finish.LAMP)


## Extrude a clipped, raked profile along Z. UV.x selects the finish.
func panel(builder: SurfaceTool, center: Vector3, size: Vector3, color: Color,
		cut := 0.0, rake := 0.0, finish := Finish.PAINT) -> void:
	builder.set_color(color)
	builder.set_uv(Vector2(finish, 0))
	var x := size.x * 0.5
	var y := size.y * 0.5
	var depth := Vector3.BACK * size.z * 0.5
	var rim := PackedVector2Array([
		Vector2(-x + cut, -y), Vector2(x - cut, -y), Vector2(x, -y + cut), Vector2(x, y - cut),
		Vector2(x - cut, y), Vector2(-x + cut, y), Vector2(-x, y - cut), Vector2(-x, -y + cut)])
	var step := 2 if cut == 0.0 else 1
	for i in range(0, rim.size(), step):
		var p := rim[i]
		var q := rim[(i + step) % rim.size()]
		var a := center + Vector3(p.x + rake * p.y, p.y, 0)
		var b := center + Vector3(q.x + rake * q.y, q.y, 0)
		for vertex: Vector3 in [center + depth, b + depth, a + depth,
				center - depth, a - depth, b - depth,
				a - depth, a + depth, b + depth, a - depth, b + depth, b - depth]:
			builder.add_vertex(vertex)
