class_name GateCover
extends ColorRect
## First visits may show only one frame. Draw the whole tunnel at once and
## keep it still until FlightSession fades this single canvas item on arrival.

const ICE := Color("a6e5ff")
const RADIUS := 190.0
const TITLE_WIDTH := 318.0

var departure: String
var arrival: String
var title: String
var accent: Color


func _init(source: int, destination: int) -> void:
	color = Color("03060e")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	departure = SectorMaps.code(source)
	arrival = SectorMaps.code(destination)
	title = SectorMaps.MAPS[destination]["name"].get_slice(" / ", 1).to_upper()
	accent = SectorMaps.MAPS[destination]["color"]


func _draw() -> void:
	var unit := minf(size.x / 960.0, size.y / 600.0)
	if unit <= 0.0:
		return
	draw_set_transform(size * 0.5, 0.0, Vector2.ONE * unit)
	draw_field()
	draw_streaks()
	draw_gate()
	draw_route(unit)


func draw_field() -> void:
	# Interpolated radial bands put the brightest light at the gate lip.
	# Leave the center dark enough to read even on a bright destination.
	var rim := Color("337ba3").lerp(accent, 0.24)
	var radii := [0.0, 100.0, 166.0, RADIUS, 202.0, 260.0, 410.0, 600.0]
	var tones := [Color("142f46"), Color("091626"), Color("102b43"), rim,
			Color("163957"), Color("10213c"), Color("090e20"), color]
	var uvs := PackedVector2Array()
	var a := Vector2.RIGHT
	for step in range(1, 65):
		var b := Vector2.from_angle(step * TAU / 64.0)
		for i in range(1, radii.size()):
			var inner: float = radii[i - 1]
			var outer: float = radii[i]
			draw_primitive(PackedVector2Array([a * inner, a * outer, b * outer, b * inner]),
					PackedColorArray([tones[i - 1], tones[i], tones[i], tones[i - 1]]), uvs)
		a = b


func draw_streaks() -> void:
	# A private seed keeps resizes stable and leaves the simulation RNG alone.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9021
	var uvs := PackedVector2Array()
	for i in range(176):
		var ray := Vector2.from_angle(TAU * (i + rng.randf()) / 176.0)
		var start := rng.randf_range(198.0, 430.0)
		var length := rng.randf_range(20.0, 194.0)
		var wing := ray.orthogonal() * rng.randf_range(0.45, 1.8)
		var head := ray * (start + length * 0.78)
		var tint := ICE.lerp(accent if i % 3 == 0 else Color("818aff"), rng.randf())
		var bright := Color(tint, rng.randf_range(0.12, 0.76))
		var clear := Color(tint, 0.0)
		draw_primitive(PackedVector2Array([head + wing, ray * (start + length), head - wing, ray * start]),
				PackedColorArray([bright, clear, bright, clear]), uvs)


func draw_gate() -> void:
	draw_arc(Vector2.ZERO, RADIUS - 9, 0, TAU, 160, Color(ICE, 0.26), 1.0, true)
	draw_arc(Vector2.ZERO, RADIUS + 22, 0, TAU, 160, Color(ICE, 0.18), 1.0, true)
	for i in range(12):
		var angle := i * TAU / 12.0
		var tint := accent if i % 3 == 0 else ICE
		draw_arc(Vector2.ZERO, RADIUS, angle - 0.23, angle + 0.23, 16, Color(tint, 0.22), 6.0, true)
		draw_arc(Vector2.ZERO, RADIUS, angle - 0.23, angle + 0.23, 16, tint, 1.6, true)
		for tick in range(-3, 4):
			var ray := Vector2.from_angle(angle + tick * TAU / 96.0)
			var major := tick == 0
			draw_line(ray * 199, ray * (209 if major else 203), Color(tint, 0.92 if major else 0.45), 1.0, true)
		if i % 3 == 0:
			var axis := Vector2.from_angle(angle)
			var wing := axis.orthogonal() * 5
			draw_colored_polygon(PackedVector2Array([axis * 168, axis * 175 + wing, axis * 175 - wing]), StationUi.AMBER)


func title_size(unit: float) -> int:
	var pixels := maxi(1, roundi(48 * unit))
	var width := StationUi.BOLD.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	return maxi(1, floori(pixels * minf(1.0, TITLE_WIDTH * unit / width)))


func draw_route(unit: float) -> void:
	for side in [-1, 1]:
		draw_line(Vector2(side * 57, -49), Vector2(side * 88, -49), Color(StationUi.AMBER, 0.64))
	draw_line(Vector2(-31, 54), Vector2(30, 54), Color(ICE, 0.55), 1.0, true)
	draw_polyline(PackedVector2Array([Vector2(23, 49), Vector2(30, 54), Vector2(23, 59)]), accent, 2.0, true)
	# Rasterize at the actual viewport size so the ring never magnifies small glyphs.
	draw_set_transform((size * 0.5).round())
	var pixels := title_size(unit)
	draw_string(StationUi.FONT, (Vector2(-100, -43) * unit).round(), "GATE TRANSIT",
			HORIZONTAL_ALIGNMENT_CENTER, 200 * unit, roundi(17 * unit), StationUi.AMBER)
	draw_string(StationUi.BOLD, Vector2(-170 * unit, pixels * 0.33).round(), title,
			HORIZONTAL_ALIGNMENT_CENTER, 340 * unit, pixels, Color("f1faff"))
	draw_string(StationUi.FONT, (Vector2(-82, 61) * unit).round(), departure,
			HORIZONTAL_ALIGNMENT_CENTER, 48 * unit, roundi(21 * unit), Color("a6bbc9"))
	draw_string(StationUi.BOLD, (Vector2(34, 63) * unit).round(), arrival,
			HORIZONTAL_ALIGNMENT_CENTER, 48 * unit, roundi(27 * unit), accent)
